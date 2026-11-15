package systemv2

import "core:c"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

// Notes live in SQLite. The whole store is small, so it loads at start and
// is written back whole, in one transaction, a moment after it changes.

foreign import sqlite "../build/libsqlite3.a"

Sqlite :: struct {}
Stmt :: struct {}

SQLITE_OK :: 0
SQLITE_ROW :: 100
SQLITE_TRANSIENT := rawptr(~uintptr(0))

@(default_calling_convention = "c")
foreign sqlite {
	sqlite3_open :: proc(filename: cstring, db: ^^Sqlite) -> c.int ---
	sqlite3_close :: proc(db: ^Sqlite) -> c.int ---
	sqlite3_errmsg :: proc(db: ^Sqlite) -> cstring ---
	sqlite3_exec :: proc(db: ^Sqlite, sql: cstring, cb: rawptr, arg: rawptr, err: ^cstring) -> c.int ---
	sqlite3_prepare_v2 :: proc(db: ^Sqlite, sql: cstring, n: c.int, stmt: ^^Stmt, tail: ^cstring) -> c.int ---
	sqlite3_step :: proc(s: ^Stmt) -> c.int ---
	sqlite3_reset :: proc(s: ^Stmt) -> c.int ---
	sqlite3_finalize :: proc(s: ^Stmt) -> c.int ---
	sqlite3_bind_text :: proc(s: ^Stmt, i: c.int, text: [^]u8, n: c.int, destructor: rawptr) -> c.int ---
	sqlite3_bind_int64 :: proc(s: ^Stmt, i: c.int, v: i64) -> c.int ---
	sqlite3_bind_double :: proc(s: ^Stmt, i: c.int, v: f64) -> c.int ---
	sqlite3_column_text :: proc(s: ^Stmt, i: c.int) -> cstring ---
	sqlite3_column_int64 :: proc(s: ^Stmt, i: c.int) -> i64 ---
	sqlite3_column_double :: proc(s: ^Stmt, i: c.int) -> f64 ---
}

sql: ^Sqlite

SCHEMA :: `
CREATE TABLE IF NOT EXISTS notes (
	id INTEGER PRIMARY KEY, kind INTEGER, parent INTEGER, title TEXT, body TEXT,
	done INTEGER, done_on INTEGER, day INTEGER, since INTEGER, created INTEGER, updated INTEGER,
	ord REAL, today_at REAL, tags INTEGER, favorite INTEGER, tint INTEGER, url TEXT,
	media INTEGER, files TEXT, deleted INTEGER
);
CREATE TABLE IF NOT EXISTS logs (
	id INTEGER PRIMARY KEY, note INTEGER, day INTEGER, minute INTEGER, text TEXT, ord REAL, deleted INTEGER
);
CREATE TABLE IF NOT EXISTS tags (id INTEGER PRIMARY KEY, name TEXT, tint INTEGER);
`

// db_path is $SV2_DB, or the app's file in Application Support.
db_path :: proc() -> string {
	if p := os.get_env("SV2_DB", context.temp_allocator); p != "" do return p
	home := os.get_env("HOME", context.temp_allocator)
	dir := fmt.tprintf("%s/Library/Application Support/SystemV2", home)
	os.make_directory(dir)
	return fmt.tprintf("%s/notes.db", dir)
}

exec :: proc(q: string) {
	err: cstring
	if sqlite3_exec(sql, strings.clone_to_cstring(q, context.temp_allocator), nil, nil, &err) != SQLITE_OK {
		fmt.eprintln("systemv2: sql:", err)
	}
}

prepare :: proc(q: string) -> ^Stmt {
	st: ^Stmt
	if sqlite3_prepare_v2(sql, strings.clone_to_cstring(q, context.temp_allocator), -1, &st, nil) != SQLITE_OK {
		fmt.eprintln("systemv2: sql:", sqlite3_errmsg(sql))
	}
	return st
}

@(private = "file")
bind_text :: proc(st: ^Stmt, i: int, s: string) {
	sqlite3_bind_text(st, c.int(i), raw_data(s), c.int(len(s)), SQLITE_TRANSIENT)
}

@(private = "file")
bind_int :: proc(st: ^Stmt, i: int, v: i64) {
	sqlite3_bind_int64(st, c.int(i), v)
}

@(private = "file")
col_text :: proc(st: ^Stmt, i: int) -> string {
	p := sqlite3_column_text(st, c.int(i))
	return p == nil ? "" : strings.clone(string(p))
}

@(private = "file")
col_int :: proc(st: ^Stmt, i: int) -> i64 {
	return sqlite3_column_int64(st, c.int(i))
}

// db_open loads the store, or seeds it on a first run.
db_open :: proc() {
	path := db_path()
	if sqlite3_open(strings.clone_to_cstring(path, context.temp_allocator), &sql) != SQLITE_OK {
		fmt.eprintln("systemv2: can't open", path)
		os.exit(1)
	}
	exec(SCHEMA)

	st := prepare("SELECT name, tint FROM tags ORDER BY id")
	for sqlite3_step(st) == SQLITE_ROW do append(&db.tags, Tag{col_text(st, 0), Tint(col_int(st, 1))})
	sqlite3_finalize(st)

	st = prepare(
		"SELECT id, kind, parent, title, body, done, done_on, day, since, created, updated, ord, today_at, tags, favorite, tint, url, media, files, deleted FROM notes ORDER BY id",
	)
	for sqlite3_step(st) == SQLITE_ROW {
		nid := int(col_int(st, 0))
		for len(db.notes) <= nid do append(&db.notes, Note{deleted = true})
		db.notes[nid] = Note {
			kind     = Kind(col_int(st, 1)),
			parent   = Note_Id(col_int(st, 2)),
			title    = col_text(st, 3),
			body     = col_text(st, 4),
			done     = col_int(st, 5) != 0,
			done_on  = Day(col_int(st, 6)),
			day      = Day(col_int(st, 7)),
			since    = Day(col_int(st, 8)),
			created  = Day(col_int(st, 9)),
			updated  = Day(col_int(st, 10)),
			order    = f32(sqlite3_column_double(st, 11)),
			today_at = f32(sqlite3_column_double(st, 12)),
			tags     = tags_from(col_text(st, 13)),
			favorite = col_int(st, 14) != 0,
			tint     = Tint(col_int(st, 15)),
			url      = col_text(st, 16),
			media    = col_int(st, 17) != 0,
			files    = col_text(st, 18),
			deleted  = col_int(st, 19) != 0,
		}
	}
	sqlite3_finalize(st)

	st = prepare("SELECT note, day, minute, text, ord, deleted FROM logs ORDER BY id")
	for sqlite3_step(st) == SQLITE_ROW {
		append(
			&db.logs,
			Log {
				note = Note_Id(col_int(st, 0)),
				day = Day(col_int(st, 1)),
				minute = i32(col_int(st, 2)),
				text = col_text(st, 3),
				order = f32(sqlite3_column_double(st, 4)),
				deleted = col_int(st, 5) != 0,
			},
		)
	}
	sqlite3_finalize(st)

	if len(db.notes) == 0 do seed()
}

db_save :: proc() {
	if !db.dirty do return
	db.dirty = false
	exec("BEGIN; DELETE FROM notes; DELETE FROM logs; DELETE FROM tags;")

	st := prepare("INSERT INTO tags (id, name, tint) VALUES (?, ?, ?)")
	for t, i in db.tags {
		bind_int(st, 1, i64(i))
		bind_text(st, 2, t.name)
		bind_int(st, 3, i64(t.tint))
		sqlite3_step(st)
		sqlite3_reset(st)
	}
	sqlite3_finalize(st)

	st = prepare(
		"INSERT INTO notes (id, kind, parent, title, body, done, done_on, day, since, created, updated, ord, today_at, tags, favorite, tint, url, media, files, deleted) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
	)
	for n, i in db.notes {
		if i == 0 do continue
		bind_int(st, 1, i64(i))
		bind_int(st, 2, i64(n.kind))
		bind_int(st, 3, i64(n.parent))
		bind_text(st, 4, n.title)
		bind_text(st, 5, n.body)
		bind_int(st, 6, i64(n.done))
		bind_int(st, 7, i64(n.done_on))
		bind_int(st, 8, i64(n.day))
		bind_int(st, 9, i64(n.since))
		bind_int(st, 10, i64(n.created))
		bind_int(st, 11, i64(n.updated))
		sqlite3_bind_double(st, 12, f64(n.order))
		sqlite3_bind_double(st, 13, f64(n.today_at))
		bind_text(st, 14, tags_to(n.tags))
		bind_int(st, 15, i64(n.favorite))
		bind_int(st, 16, i64(n.tint))
		bind_text(st, 17, n.url)
		bind_int(st, 18, i64(n.media))
		bind_text(st, 19, n.files)
		bind_int(st, 20, i64(n.deleted))
		sqlite3_step(st)
		sqlite3_reset(st)
	}
	sqlite3_finalize(st)

	st = prepare("INSERT INTO logs (id, note, day, minute, text, ord, deleted) VALUES (?, ?, ?, ?, ?, ?, ?)")
	for l, i in db.logs {
		bind_int(st, 1, i64(i))
		bind_int(st, 2, i64(l.note))
		bind_int(st, 3, i64(l.day))
		bind_int(st, 4, i64(l.minute))
		bind_text(st, 5, l.text)
		sqlite3_bind_double(st, 6, f64(l.order))
		bind_int(st, 7, i64(l.deleted))
		sqlite3_step(st)
		sqlite3_reset(st)
	}
	sqlite3_finalize(st)
	exec("COMMIT;")
}

// Tags are kept as "t:3,2", in their order; a plain number is the bit set
// an earlier version kept.
tags_to :: proc(t: Tags) -> string {
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "t:")
	for k in 0 ..< int(t.n) {
		if k > 0 do strings.write_byte(&b, ',')
		strings.write_int(&b, int(t.ids[k]))
	}
	return strings.to_string(b)
}

tags_from :: proc(s: string) -> Tags {
	t: Tags
	if strings.has_prefix(s, "t:") {
		for part in strings.split(s[2:], ",", context.temp_allocator) {
			if part == "" do continue
			i, ok := strconv.parse_int(part)
			if ok do tags_toggle(&t, i)
		}
		return t
	}
	bits, _ := strconv.parse_u64(s)
	for i in transmute(Tag_Set)bits do tags_toggle(&t, i)
	return t
}
