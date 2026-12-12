package db

import "dsql:dsql"

board_get :: proc(id: Board_Id, allocator := context.allocator) -> (board: Board_Row, err: Error) {
	query :: `
		SELECT id, title, pos, archived, pinned
		FROM boards
		WHERE id = ?`

	err = dsql.get(conn, &board, query, id, allocator = allocator)
	return
}

// The boards not archived, in their order.
board_list :: proc(allocator := context.allocator) -> ([dynamic]Board_Row, Error) {
	query :: `
		SELECT id, title, pos, archived, pinned
		FROM boards
		WHERE archived = 0
		ORDER BY pos, id`

	boards := make([dynamic]Board_Row, allocator)
	err := dsql.select(conn, &boards, query)
	return boards, err
}

board_pos_end :: proc() -> (pos: f32, err: Error) {
	query :: `
		SELECT coalesce(max(pos) + 1, 1)
		FROM boards
		WHERE archived = 0`

	err = dsql.get(conn, &pos, query)
	return
}

board_create :: proc(title: string, pos: f32) -> (Board_Id, Error) {
	query :: `
		INSERT INTO boards (title, pos, archived, pinned)
		VALUES (?, ?, 0, 0)`

	id, err := dsql.insert(conn, query, title, pos)
	return Board_Id(id), err
}

board_set_title :: proc(id: Board_Id, title: string) -> Error {
	return dsql.exec(conn, `UPDATE boards SET title = ? WHERE id = ?`, title, id)
}

board_set_pos :: proc(id: Board_Id, pos: f32) -> Error {
	return dsql.exec(conn, `UPDATE boards SET pos = ? WHERE id = ?`, pos, id)
}

board_set_archived :: proc(id: Board_Id, at: i64) -> Error {
	return dsql.exec(conn, `UPDATE boards SET archived = ? WHERE id = ?`, at, id)
}

board_pinned_end :: proc() -> (pinned: i64, err: Error) {
	err = dsql.get(conn, &pinned, `SELECT coalesce(max(pinned), 0) + 1 FROM boards`)
	return
}

board_set_pinned :: proc(id: Board_Id, pinned: i64) -> Error {
	return dsql.exec(conn, `UPDATE boards SET pinned = ? WHERE id = ?`, pinned, id)
}

// Takes the board's lists, cards and labels with it.
board_delete :: proc(id: Board_Id) -> (err: Error) {
	begin() or_return
	defer if err != nil do rollback()

	lists := make([dynamic]List_Id, context.temp_allocator)
	dsql.select(conn, &lists, `SELECT id FROM lists WHERE board = ?`, id) or_return
	for list in lists do list_delete(list) or_return
	dsql.exec(conn, `DELETE FROM labels WHERE board = ?`, id) or_return
	dsql.exec(conn, `DELETE FROM boards WHERE id = ?`, id) or_return
	return commit()
}
