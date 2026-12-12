package db

import "dsql:dsql"

Archived_Kind :: enum u8 {
	Board,
	List,
	Card,
}

Archived :: struct {
	kind: Archived_Kind,
	id:   i32,
	at:   i64,
}

// What's archived, the latest first.
archived_list :: proc(allocator := context.allocator) -> ([dynamic]Archived, Error) {
	query :: `
		SELECT 0 AS kind, id, archived AS at FROM boards WHERE archived != 0
		UNION ALL
		SELECT 1, id, archived FROM lists WHERE archived != 0
		UNION ALL
		SELECT 2, id, archived FROM cards WHERE archived != 0
		ORDER BY at DESC, kind, id`

	items := make([dynamic]Archived, allocator)
	err := dsql.select(conn, &items, query)
	return items, err
}
