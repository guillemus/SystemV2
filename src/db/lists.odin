package db

import "core:strings"
import "dsql:dsql"

list_get :: proc(id: List_Id, allocator := context.allocator) -> (list: List_Row, err: Error) {
	query :: `
		SELECT id, board, title, pos, archived
		FROM lists
		WHERE id = ?`

	err = dsql.get(conn, &list, query, id, allocator = allocator)
	return
}

// A board's lists not archived, in their order.
list_list :: proc(board: Board_Id, allocator := context.allocator) -> ([dynamic]List_Row, Error) {
	query :: `
		SELECT id, board, title, pos, archived
		FROM lists
		WHERE board = ? AND archived = 0
		ORDER BY pos, id`

	lists := make([dynamic]List_Row, allocator)
	err := dsql.select(conn, &lists, query, board)
	return lists, err
}

list_pos_end :: proc(board: Board_Id) -> (pos: f32, err: Error) {
	query :: `
		SELECT coalesce(max(pos) + 1, 1)
		FROM lists
		WHERE board = ? AND archived = 0`

	err = dsql.get(conn, &pos, query, board)
	return
}

list_create :: proc(board: Board_Id, title: string, pos: f32) -> (List_Id, Error) {
	query :: `
		INSERT INTO lists (board, title, pos, archived)
		VALUES (?, ?, ?, 0)`

	id, err := dsql.insert(conn, query, board, title, pos)
	return List_Id(id), err
}

list_set_title :: proc(id: List_Id, title: string) -> Error {
	return dsql.exec(conn, `UPDATE lists SET title = ? WHERE id = ?`, title, id)
}

list_set_pos :: proc(id: List_Id, pos: f32) -> Error {
	return dsql.exec(conn, `UPDATE lists SET pos = ? WHERE id = ?`, pos, id)
}

// A zero destination creates a board in the same transaction as the move.
list_move_to_board :: proc(id: List_Id, destination: Board_Id, name := "") -> (board: Board_Id, err: Error) {
	begin() or_return
	defer if err != nil do rollback()

	source := list_get(id, context.temp_allocator) or_return
	if source.archived != 0 || source.board == destination do return 0, .No_Rows
	board = destination
	if board == 0 {
		title := strings.trim_space(name)
		if title == "" do return 0, .No_Rows
		end := board_pos_end() or_return
		board = board_create(title, end) or_return
	} else {
		target := board_get(board, context.temp_allocator) or_return
		if target.archived != 0 do return 0, .No_Rows
	}

	list_remap_labels(id, source.board, board) or_return
	pos := list_pos_end(board) or_return
	dsql.exec(conn, `UPDATE lists SET board = ?, pos = ? WHERE id = ?`, board, pos, id) or_return
	commit() or_return
	return board, nil
}

// Slots belong to boards. Translate the original masks once, including archived
// cards, so a slot swap cannot overwrite a label we still need to read.
@(private = "file")
list_remap_labels :: proc(id: List_Id, from, to: Board_Id) -> Error {
	Mask :: bit_set[0 ..< 64;u64]
	Tagged :: struct {
		id:     Card_Id,
		labels: i64,
	}
	cards := make([dynamic]Tagged, context.temp_allocator)
	dsql.select(conn, &cards, `SELECT id, labels FROM cards WHERE list = ? AND labels != 0`, id) or_return
	if len(cards) == 0 do return nil

	needed, used: Mask
	for c in cards do needed += transmute(Mask)c.labels
	source := label_list(from, context.temp_allocator) or_return
	target := label_list(to, context.temp_allocator) or_return
	for l in target do used += {int(l.slot)}

	slots: [64]Mask
	for l in source {
		if int(l.slot) not_in needed do continue
		slot := -1
		for other in target {
			if other.name == l.name && other.tint == l.tint {
				slot = int(other.slot)
				break
			}
		}
		if slot < 0 {
			slot = 0
			for slot < 64 && (slot in used) do slot += 1
			if slot == 64 do return .Constraint
			label_create(to, u8(slot), l.name, l.tint) or_return
			used += {slot}
		}
		slots[l.slot] = {slot}
	}
	for c in cards {
		mapped: Mask
		for slot in transmute(Mask)c.labels do mapped += slots[slot]
		if transmute(i64)mapped != c.labels do card_set_labels(c.id, transmute(i64)mapped) or_return
	}
	return nil
}

list_set_archived :: proc(id: List_Id, at: i64) -> Error {
	return dsql.exec(conn, `UPDATE lists SET archived = ? WHERE id = ?`, at, id)
}

list_delete :: proc(id: List_Id) -> (err: Error) {
	begin() or_return
	defer if err != nil do rollback()

	cards := make([dynamic]Card_Id, context.temp_allocator)
	dsql.select(conn, &cards, `SELECT id FROM cards WHERE list = ?`, id) or_return
	for card in cards do card_delete(card) or_return
	dsql.exec(conn, `DELETE FROM lists WHERE id = ?`, id) or_return
	return commit()
}
