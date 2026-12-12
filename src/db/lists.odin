package db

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
