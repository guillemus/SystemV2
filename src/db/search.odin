package db

import "dsql:dsql"

// Everything search and CLI refs look through. Matching is the caller's: SQLite folds case for
// ASCII only. archived is set when the row's card, list or board is.

Title :: struct($Id: typeid) {
	id:    Id,
	title: string,
}

Card_Text :: struct {
	id:       Card_Id,
	title:    string,
	body:     string,
	opened:   i64,
	archived: bool,
}

Comment_Text :: struct {
	id:       int,
	card:     Card_Id,
	text:     string,
	at:       i64,
	archived: bool,
}

File_Text :: struct {
	id:       int,
	card:     Card_Id,
	kind:     File_Kind,
	name:     string,
	archived: bool,
}

board_titles :: proc(allocator := context.allocator) -> ([dynamic]Title(Board_Id), Error) {
	titles := make([dynamic]Title(Board_Id), allocator)
	err := dsql.select(conn, &titles, `SELECT id, title FROM boards ORDER BY id`)
	return titles, err
}

list_titles :: proc(allocator := context.allocator) -> ([dynamic]Title(List_Id), Error) {
	titles := make([dynamic]Title(List_Id), allocator)
	err := dsql.select(conn, &titles, `SELECT id, title FROM lists ORDER BY id`)
	return titles, err
}

card_texts :: proc(allocator := context.allocator) -> ([dynamic]Card_Text, Error) {
	query :: `
		SELECT c.id, c.title, c.body, c.opened,
			(c.archived != 0 OR l.archived != 0 OR b.archived != 0) AS archived
		FROM cards c
		JOIN lists l ON l.id = c.list
		JOIN boards b ON b.id = l.board
		ORDER BY c.id`

	cards := make([dynamic]Card_Text, allocator)
	err := dsql.select(conn, &cards, query)
	return cards, err
}

comment_texts :: proc(allocator := context.allocator) -> ([dynamic]Comment_Text, Error) {
	query :: `
		SELECT e.id, e.card, e.text, e.at,
			(c.archived != 0 OR l.archived != 0 OR b.archived != 0) AS archived
		FROM events e
		JOIN cards c ON c.id = e.card
		JOIN lists l ON l.id = c.list
		JOIN boards b ON b.id = l.board
		WHERE e.kind = 0
		ORDER BY e.id`

	comments := make([dynamic]Comment_Text, allocator)
	err := dsql.select(conn, &comments, query)
	return comments, err
}

file_texts :: proc(allocator := context.allocator) -> ([dynamic]File_Text, Error) {
	query :: `
		SELECT f.id, f.card, f.kind, f.name,
			(c.archived != 0 OR l.archived != 0 OR b.archived != 0) AS archived
		FROM files f
		JOIN cards c ON c.id = f.card
		JOIN lists l ON l.id = c.list
		JOIN boards b ON b.id = l.board
		ORDER BY f.id`

	files := make([dynamic]File_Text, allocator)
	err := dsql.select(conn, &files, query)
	return files, err
}
