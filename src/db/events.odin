package db

import "dsql:dsql"

event_get :: proc(id: int, allocator := context.allocator) -> (event: Event_Row, err: Error) {
	query :: `
		SELECT id, card, kind, text, at
		FROM events
		WHERE id = ?`

	err = dsql.get(conn, &event, query, id, allocator = allocator)
	return
}

// A card's comments and what happened to it, newest first.
event_list :: proc(card: Card_Id, allocator := context.allocator) -> ([dynamic]Event_Row, Error) {
	query :: `
		SELECT id, card, kind, text, at
		FROM events
		WHERE card = ?
		ORDER BY at DESC, id DESC`

	events := make([dynamic]Event_Row, allocator)
	err := dsql.select(conn, &events, query, card)
	return events, err
}

event_create :: proc(card: Card_Id, kind: Event_Kind, text: string, at: i64) -> (int, Error) {
	query :: `
		INSERT INTO events (card, kind, text, at)
		VALUES (?, ?, ?, ?)`

	id, err := dsql.insert(conn, query, card, kind, text, at)
	return int(id), err
}

event_set_text :: proc(id: int, text: string) -> Error {
	return dsql.exec(conn, `UPDATE events SET text = ? WHERE id = ?`, text, id)
}

event_set_at :: proc(id: int, at: i64) -> Error {
	return dsql.exec(conn, `UPDATE events SET at = ? WHERE id = ?`, at, id)
}

event_delete :: proc(id: int) -> Error {
	return dsql.exec(conn, `DELETE FROM events WHERE id = ?`, id)
}
