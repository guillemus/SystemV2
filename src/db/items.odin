package db

import "dsql:dsql"

item_get :: proc(id: int, allocator := context.allocator) -> (item: Item_Row, err: Error) {
	query :: `
		SELECT id, card, text, done, pos
		FROM items
		WHERE id = ?`

	err = dsql.get(conn, &item, query, id, allocator = allocator)
	return
}

item_list :: proc(card: Card_Id, allocator := context.allocator) -> ([dynamic]Item_Row, Error) {
	query :: `
		SELECT id, card, text, done, pos
		FROM items
		WHERE card = ?
		ORDER BY pos, id`

	items := make([dynamic]Item_Row, allocator)
	err := dsql.select(conn, &items, query, card)
	return items, err
}

item_pos_end :: proc(card: Card_Id) -> (pos: f32, err: Error) {
	err = dsql.get(conn, &pos, `SELECT coalesce(max(pos) + 1, 1) FROM items WHERE card = ?`, card)
	return
}

item_create :: proc(card: Card_Id, text: string, pos: f32) -> (int, Error) {
	query :: `
		INSERT INTO items (card, text, done, pos)
		VALUES (?, ?, 0, ?)`

	id, err := dsql.insert(conn, query, card, text, pos)
	return int(id), err
}

item_set_text :: proc(id: int, text: string) -> Error {
	return dsql.exec(conn, `UPDATE items SET text = ? WHERE id = ?`, text, id)
}

item_set_done :: proc(id: int, done: bool) -> Error {
	return dsql.exec(conn, `UPDATE items SET done = ? WHERE id = ?`, done, id)
}

item_set_pos :: proc(id: int, pos: f32) -> Error {
	return dsql.exec(conn, `UPDATE items SET pos = ? WHERE id = ?`, pos, id)
}

item_delete :: proc(id: int) -> Error {
	return dsql.exec(conn, `DELETE FROM items WHERE id = ?`, id)
}
