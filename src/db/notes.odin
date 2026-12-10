package db

import "dsql:dsql"

// Reading the notes.db of the notes app this was.

Old_Note :: struct {
	id, kind, parent: i64,
	title, body:      string,
	done:             bool,
	created:          i64, // days since 1970
}

Old_Log :: struct {
	note, day, minute: i64,
	text:              string,
}

notes_read :: proc(
	path: string,
	allocator := context.allocator,
) -> (
	notes: [dynamic]Old_Note,
	logs: [dynamic]Old_Log,
	err: Error,
) {
	notes_query :: `
		SELECT id, kind, coalesce(parent, 0) AS parent, coalesce(title, '') AS title,
			coalesce(body, '') AS body, coalesce(done, 0) AS done, coalesce(created, 0) AS created
		FROM old.notes
		WHERE deleted = 0
		ORDER BY kind, ord`
	logs_query :: `
		SELECT note, coalesce(day, 0) AS day, coalesce(minute, 0) AS minute, coalesce(text, '') AS text
		FROM old.logs
		WHERE deleted = 0 AND note != 0
		ORDER BY id`

	dsql.exec(conn, `ATTACH DATABASE ? AS old`, path) or_return
	defer dsql.exec(conn, `DETACH DATABASE old`)

	notes = make([dynamic]Old_Note, allocator)
	logs = make([dynamic]Old_Log, allocator)
	dsql.select(conn, &notes, notes_query) or_return
	dsql.select(conn, &logs, logs_query) or_return
	return
}
