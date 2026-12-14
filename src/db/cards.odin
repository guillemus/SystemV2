package db

import "dsql:dsql"

// A card's row with what its tile shows.
Card :: struct {
	using row:  Card_Row,
	items:      int,
	done:       int,
	comments:   int,
	files:      int,
	cover_path: string, // "" without an image as cover
}

@(private = "file")
CARD_SELECT :: `
	SELECT c.id, c.list, c.title, c.body, c.pos, c.labels, c.cover, c.created, c.opened, c.archived, c.completed,
		(SELECT count(*) FROM items i WHERE i.card = c.id) AS items,
		(SELECT count(*) FROM items i WHERE i.card = c.id AND i.done != 0) AS done,
		(SELECT count(*) FROM events e WHERE e.card = c.id AND e.kind = 0) AS comments,
		(SELECT count(*) FROM files f WHERE f.card = c.id) AS files,
		coalesce((SELECT f.path FROM files f WHERE f.id = c.cover AND f.card = c.id AND f.kind = 2), '') AS cover_path
	FROM cards c`

card_get :: proc(id: Card_Id, allocator := context.allocator) -> (card: Card, err: Error) {
	query :: CARD_SELECT + `
		WHERE c.id = ?`

	err = dsql.get(conn, &card, query, id, allocator = allocator)
	return
}

// A list's cards not archived, in their order.
card_list :: proc(list: List_Id, allocator := context.allocator) -> ([dynamic]Card, Error) {
	query :: CARD_SELECT + `
		WHERE c.list = ? AND c.archived = 0
		ORDER BY c.pos, c.id`

	cards := make([dynamic]Card, allocator)
	err := dsql.select(conn, &cards, query, list)
	return cards, err
}

card_pos_end :: proc(list: List_Id) -> (pos: f32, err: Error) {
	query :: `
		SELECT coalesce(max(pos) + 1, 1)
		FROM cards
		WHERE list = ? AND archived = 0`

	err = dsql.get(conn, &pos, query, list)
	return
}

card_create :: proc(list: List_Id, title: string, pos: f32, created: i64) -> (Card_Id, Error) {
	query :: `
		INSERT INTO cards (list, title, body, pos, labels, cover, created, opened, archived, completed)
		VALUES (?, ?, '', ?, 0, 0, ?, 0, 0, 0)`

	id, err := dsql.insert(conn, query, list, title, pos, created)
	return Card_Id(id), err
}

card_set_title :: proc(id: Card_Id, title: string) -> Error {
	return dsql.exec(conn, `UPDATE cards SET title = ? WHERE id = ?`, title, id)
}

card_set_body :: proc(id: Card_Id, body: string) -> Error {
	return dsql.exec(conn, `UPDATE cards SET body = ? WHERE id = ?`, body, id)
}

card_move :: proc(id: Card_Id, list: List_Id, pos: f32) -> Error {
	return dsql.exec(conn, `UPDATE cards SET list = ?, pos = ? WHERE id = ?`, list, pos, id)
}

card_set_labels :: proc(id: Card_Id, labels: i64) -> Error {
	return dsql.exec(conn, `UPDATE cards SET labels = ? WHERE id = ?`, labels, id)
}

card_set_cover :: proc(id: Card_Id, file: int) -> Error {
	return dsql.exec(conn, `UPDATE cards SET cover = ? WHERE id = ?`, file, id)
}

card_set_created :: proc(id: Card_Id, at: i64) -> Error {
	return dsql.exec(conn, `UPDATE cards SET created = ? WHERE id = ?`, at, id)
}

card_set_opened :: proc(id: Card_Id, at: i64) -> Error {
	return dsql.exec(conn, `UPDATE cards SET opened = ? WHERE id = ?`, at, id)
}

card_set_archived :: proc(id: Card_Id, at: i64) -> Error {
	return dsql.exec(conn, `UPDATE cards SET archived = ? WHERE id = ?`, at, id)
}

card_set_completed :: proc(id: Card_Id, at: i64) -> Error {
	return dsql.exec(conn, `UPDATE cards SET completed = ? WHERE id = ?`, at, id)
}

card_delete :: proc(id: Card_Id) -> (err: Error) {
	begin() or_return
	defer if err != nil do rollback()

	dsql.exec(conn, `DELETE FROM items WHERE card = ?`, id) or_return
	dsql.exec(conn, `DELETE FROM events WHERE card = ?`, id) or_return
	dsql.exec(conn, `DELETE FROM files WHERE card = ?`, id) or_return
	dsql.exec(conn, `DELETE FROM cards WHERE id = ?`, id) or_return
	return commit()
}
