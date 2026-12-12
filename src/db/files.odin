package db

import "dsql:dsql"

file_get :: proc(id: int, allocator := context.allocator) -> (file: File_Row, err: Error) {
	query :: `
		SELECT id, card, kind, path, name, size, w, h, count, added
		FROM files
		WHERE id = ?`

	err = dsql.get(conn, &file, query, id, allocator = allocator)
	return
}

file_list :: proc(card: Card_Id, allocator := context.allocator) -> ([dynamic]File_Row, Error) {
	query :: `
		SELECT id, card, kind, path, name, size, w, h, count, added
		FROM files
		WHERE card = ?
		ORDER BY id`

	files := make([dynamic]File_Row, allocator)
	err := dsql.select(conn, &files, query, card)
	return files, err
}

file_create :: proc(file: File_Row) -> (id: int, err: Error) {
	query :: `
		INSERT INTO files (card, kind, path, name, size, w, h, count, added)
		VALUES (:card, :kind, :path, :name, :size, :w, :h, :count, :added)
		RETURNING id`

	err = dsql.named_get(conn, &id, query, file)
	return
}

file_set_name :: proc(id: int, name: string) -> Error {
	return dsql.exec(conn, `UPDATE files SET name = ? WHERE id = ?`, name, id)
}

file_set_added :: proc(id: int, at: i64) -> Error {
	return dsql.exec(conn, `UPDATE files SET added = ? WHERE id = ?`, at, id)
}

file_set_pixels :: proc(id: int, w, h: i32) -> Error {
	return dsql.exec(conn, `UPDATE files SET w = ?, h = ? WHERE id = ?`, w, h, id)
}

// Only while the file is still the one that was measured.
file_set_count :: proc(id: int, path: string, count: i32) -> Error {
	return dsql.exec(conn, `UPDATE files SET count = ? WHERE id = ? AND path = ?`, count, id, path)
}

// Takes it off as its card's cover too.
file_delete :: proc(id: int) -> (err: Error) {
	begin() or_return
	defer if err != nil do rollback()

	dsql.exec(conn, `UPDATE cards SET cover = 0 WHERE cover = ?`, id) or_return
	dsql.exec(conn, `DELETE FROM files WHERE id = ?`, id) or_return
	return commit()
}
