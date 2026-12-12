package db

import "core:c"
import "core:strings"
import "dsql:dsql"

// `systemv2 sql`: any one read-only statement. dsql reads rows into structs only, so a query
// with unknown columns goes to SQLite itself.

@(private = "file")
SQLITE :: #config(DSQL_SQLITE_LIB, "system:sqlite3")

foreign import sqlite {SQLITE}

@(default_calling_convention = "c")
foreign sqlite {
	sqlite3_prepare_v2 :: proc(db: rawptr, sql: cstring, n: c.int, stmt: ^rawptr, tail: ^cstring) -> c.int ---
	sqlite3_step :: proc(s: rawptr) -> c.int ---
	sqlite3_finalize :: proc(s: rawptr) -> c.int ---
	sqlite3_column_count :: proc(s: rawptr) -> c.int ---
	sqlite3_column_name :: proc(s: rawptr, i: c.int) -> cstring ---
	sqlite3_column_type :: proc(s: rawptr, i: c.int) -> c.int ---
	sqlite3_column_int64 :: proc(s: rawptr, i: c.int) -> i64 ---
	sqlite3_column_double :: proc(s: rawptr, i: c.int) -> f64 ---
	sqlite3_column_text :: proc(s: rawptr, i: c.int) -> cstring ---
}

// nil is NULL.
Value :: union {
	i64,
	f64,
	string,
}

Table :: struct {
	columns: []string,
	rows:    [][]Value,
}

// problem is SQLite's message when it rejects the query, else "".
query_read :: proc(query: string, allocator := context.allocator) -> (table: Table, problem: string) {
	dsql.exec(conn, `PRAGMA query_only = 1`)
	defer dsql.exec(conn, `PRAGMA query_only = 0`)

	st: rawptr
	text := strings.clone_to_cstring(query, context.temp_allocator)
	if sqlite3_prepare_v2(rawptr(conn.handle), text, -1, &st, nil) != 0 || st == nil do return {}, strings.clone(error_message(), allocator)
	defer sqlite3_finalize(st)

	columns := make([]string, sqlite3_column_count(st), allocator)
	for &name, i in columns do name = strings.clone(string(sqlite3_column_name(st, c.int(i))), allocator)

	rows := make([dynamic][]Value, allocator)
	for {
		switch sqlite3_step(st) {
		case 101:
			// SQLITE_DONE
			return Table{columns, rows[:]}, ""
		case 100: // SQLITE_ROW
		case:
			return {}, strings.clone(error_message(), allocator)
		}
		row := make([]Value, len(columns), allocator)
		for &v, i in row {
			col := c.int(i)
			switch sqlite3_column_type(st, col) {
			case 1:
				v = sqlite3_column_int64(st, col)
			case 2:
				v = sqlite3_column_double(st, col)
			case 5:
			case:
				v = strings.clone(string(sqlite3_column_text(st, col)), allocator)
			}
		}
		append(&rows, row)
	}
}
