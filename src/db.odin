package systemv2

import "base:runtime"
import "core:c"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:reflect"
import "core:strings"

// The store lives in SQLite, a table per kind of row with a column per
// field. It's small, so it loads at start and is written back whole, in one
// transaction, a moment after it changes.

foreign import sqlite "../build/libsqlite3.a"

Sqlite :: struct {}
Stmt :: struct {}

SQLITE_OK :: 0
SQLITE_ROW :: 100
SQLITE_DONE :: 101
SQLITE_INTEGER :: 1
SQLITE_FLOAT :: 2
SQLITE_NULL :: 5
SQLITE_TRANSIENT := rawptr(~uintptr(0))

@(default_calling_convention = "c")
foreign sqlite {
	sqlite3_open :: proc(filename: cstring, db: ^^Sqlite) -> c.int ---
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
	sqlite3_column_count :: proc(s: ^Stmt) -> c.int ---
	sqlite3_column_name :: proc(s: ^Stmt, i: c.int) -> cstring ---
	sqlite3_column_type :: proc(s: ^Stmt, i: c.int) -> c.int ---
}

sql: ^Sqlite

// db_path is $SV2_DB, or the app's file in Application Support.
db_path :: proc() -> string {
	if p := os.get_env("SV2_DB", context.temp_allocator); p != "" do return p
	return fmt.tprintf("%s/boards.db", app_dir())
}

app_dir :: proc() -> string {
	home := os.get_env("HOME", context.temp_allocator)
	dir := fmt.tprintf("%s/Library/Application Support/SystemV2", home)
	os.make_directory(dir)
	return dir
}

exec :: proc(q: string, quiet := false) -> bool {
	err: cstring
	if sqlite3_exec(sql, strings.clone_to_cstring(q, context.temp_allocator), nil, nil, &err) != SQLITE_OK {
		if !quiet do fmt.eprintln("systemv2: sql:", err)
		return false
	}
	return true
}

prepare :: proc(q: string) -> ^Stmt {
	st: ^Stmt
	if sqlite3_prepare_v2(sql, strings.clone_to_cstring(q, context.temp_allocator), -1, &st, nil) != SQLITE_OK {
		fmt.eprintln("systemv2: sql:", sqlite3_errmsg(sql))
	}
	return st
}

// Tables follow the row structs: a column per field, named as it is.

@(private = "file")
Col :: enum u8 {
	Int,
	Real,
	Text,
}

@(private = "file")
col_of :: proc(t: ^runtime.Type_Info) -> Col {
	#partial switch v in runtime.type_info_base(t).variant {
	case ^runtime.Type_Info_String:
		return .Text
	case ^runtime.Type_Info_Float:
		return .Real
	}
	return .Int
}

@(private = "file")
fields_of :: proc($T: typeid) -> []reflect.Struct_Field {
	out := make([dynamic]reflect.Struct_Field, context.temp_allocator)
	for f in reflect.struct_fields_zipped(T) do if f.name != "deleted" do append(&out, f)
	return out[:]
}

@(private = "file")
table_make :: proc(name: string, $T: typeid) {
	exec(fmt.tprintf(`CREATE TABLE IF NOT EXISTS %s (id INTEGER PRIMARY KEY)`, name))
	for f in fields_of(T) {
		kind := [Col]string {
			.Int  = "INTEGER",
			.Real = "REAL",
			.Text = "TEXT",
		}
		exec(fmt.tprintf(`ALTER TABLE %s ADD COLUMN "%s" %s`, name, f.name, kind[col_of(f.type)]), quiet = true)
	}
}

@(private = "file")
columns :: proc($T: typeid) -> string {
	names := make([dynamic]string, context.temp_allocator)
	for f in fields_of(T) do append(&names, fmt.tprintf(`"%s"`, f.name))
	return strings.join(names[:], ", ", context.temp_allocator)
}

@(private = "file")
table_load :: proc(name: string, rows: ^[dynamic]$T) {
	table_make(name, T)
	fs := fields_of(T)
	st := prepare(fmt.tprintf("SELECT id, %s FROM %s ORDER BY id", columns(T), name))
	defer sqlite3_finalize(st)
	for sqlite3_step(st) == SQLITE_ROW {
		i := int(sqlite3_column_int64(st, 0))
		if i <= 0 do continue
		for len(rows) <= i {
			r: T
			r.deleted = true
			append(rows, r)
		}
		r: T
		for f, k in fs {
			p := rawptr(uintptr(&r) + f.offset)
			col := c.int(k + 1)
			switch col_of(f.type) {
			case .Text:
				s := sqlite3_column_text(st, col)
				(^string)(p)^ = s == nil ? "" : strings.clone(string(s))
			case .Real:
				v := sqlite3_column_double(st, col)
				if f.type.size == 4 do (^f32)(p)^ = f32(v)
				else do (^f64)(p)^ = v
			case .Int:
				v := sqlite3_column_int64(st, col)
				mem.copy(p, &v, f.type.size)
			}
		}
		rows[i] = r
	}
}

@(private = "file")
table_save :: proc(name: string, rows: []$T) {
	fs := fields_of(T)
	marks := strings.repeat(", ?", len(fs), context.temp_allocator)
	st := prepare(fmt.tprintf("INSERT INTO %s (id, %s) VALUES (?%s)", name, columns(T), marks))
	defer sqlite3_finalize(st)
	for &r, i in rows {
		if i == 0 || r.deleted do continue
		sqlite3_bind_int64(st, 1, i64(i))
		for f, k in fs {
			p := rawptr(uintptr(&r) + f.offset)
			col := c.int(k + 2)
			switch col_of(f.type) {
			case .Text:
				s := (^string)(p)^
				sqlite3_bind_text(st, col, raw_data(s), c.int(len(s)), SQLITE_TRANSIENT)
			case .Real:
				sqlite3_bind_double(st, col, f.type.size == 4 ? f64((^f32)(p)^) : (^f64)(p)^)
			case .Int:
				sqlite3_bind_int64(st, col, int_at(p, f.type))
			}
		}
		sqlite3_step(st)
		sqlite3_reset(st)
	}
}

@(private = "file")
int_at :: proc(p: rawptr, t: ^runtime.Type_Info) -> i64 {
	switch t.size {
	case 1:
		return i64((^u8)(p)^)
	case 2:
		return i64((^u16)(p)^)
	case 4:
		if v, ok := runtime.type_info_base(t).variant.(^runtime.Type_Info_Integer); ok && !v.signed do return i64((^u32)(p)^)
		return i64((^i32)(p)^)
	}
	return (^i64)(p)^
}

TABLES :: []string{"boards", "lists", "cards", "labels", "items", "events", "files"}

// db_open loads the store, or seeds it on a first run with $SV2_SEED. The
// app keeps the file locked while it runs, so a write from outside fails
// rather than being lost when the app next saves; the CLI talks to the app
// instead (cli.odin), and opened with cli it says false if the app holds it.
db_open :: proc(cli := false) -> bool {
	path := db_path()
	fresh := path == ":memory:" || !os.exists(path)
	if sqlite3_open(strings.clone_to_cstring(path, context.temp_allocator), &sql) != SQLITE_OK {
		fmt.eprintln("systemv2: can't open", path)
		os.exit(1)
	}
	if cli {
		if !exec("BEGIN EXCLUSIVE; COMMIT;", quiet = true) do return false
	} else {
		exec("PRAGMA locking_mode=EXCLUSIVE")
	}
	table_load("boards", &db.boards)
	table_load("lists", &db.lists)
	table_load("cards", &db.cards)
	table_load("labels", &db.labels)
	table_load("items", &db.items)
	table_load("events", &db.events)
	table_load("files", &db.files)
	store_init()

	if fresh {
		if sc := os.get_env("SV2_SEED", context.temp_allocator); sc != "" {
			if !seed(sc) do fmt.eprintfln("systemv2: no scenario %q, one of %v", sc, SCENARIOS)
		} else if os.get_env("SV2_DB", context.temp_allocator) == "" {
			import_notes(fmt.tprintf("%s/notes.db", app_dir()))
		}
	}
	return true
}

db_save :: proc() -> bool {
	if !db.dirty do return true
	db.dirty = false
	if !exec("BEGIN;") do return false
	for t in TABLES do exec(fmt.tprintf("DELETE FROM %s;", t))
	table_save("boards", db.boards[:])
	table_save("lists", db.lists[:])
	table_save("cards", db.cards[:])
	table_save("labels", db.labels[:])
	table_save("items", db.items[:])
	table_save("events", db.events[:])
	table_save("files", db.files[:])
	if !exec("COMMIT;") {
		exec("ROLLBACK;", quiet = true)
		return false
	}
	return true
}

// import_notes brings the boards over from the notes app this was, once:
// its lists and open tasks become cards, subtasks a checklist, the task's
// notes its description and its log lines comments. Done tasks come over
// archived. The old file stays as it was.
@(private = "file")
import_notes :: proc(path: string) {
	if !os.exists(path) do return
	if !exec(fmt.tprintf("ATTACH DATABASE '%s' AS old", path), quiet = true) do return
	defer exec("DETACH DATABASE old", quiet = true)

	boards := make(map[i64]Board_Id, context.temp_allocator)
	lists := make(map[i64]List_Id, context.temp_allocator)
	cards := make(map[i64]Card_Id, context.temp_allocator)
	t := now()

	st := prepare(
		"SELECT id, kind, parent, title, body, done, created, ord FROM old.notes WHERE deleted = 0 ORDER BY kind, ord",
	)
	if st == nil do return
	defer sqlite3_finalize(st)
	for sqlite3_step(st) == SQLITE_ROW {
		oid := sqlite3_column_int64(st, 0)
		kind := sqlite3_column_int64(st, 1)
		parent := sqlite3_column_int64(st, 2)
		title := string(sqlite3_column_text(st, 3))
		body := string(sqlite3_column_text(st, 4))
		done := sqlite3_column_int64(st, 5) != 0
		// Days since 1970, to noon that day.
		created := Time(sqlite3_column_int64(st, 6)) * 86400 + 43200
		switch kind {
		case 1:
			boards[oid] = new_board(title)
		case 2:
			if b, ok := boards[parent]; ok do lists[oid] = new_list(b, title)
		case 3:
			if l, ok := lists[parent]; ok {
				ps := make([dynamic]f32, context.temp_allocator)
				for x in cards_of(l) do append(&ps, card(x).pos)
				append(
					&db.cards,
					Card {
						list = l,
						title = strings.clone(title),
						body = strings.clone(body),
						pos = pos_before(ps[:], len(ps)),
						created = created,
						archived = done ? t : 0,
					},
				)
				touch()
				cards[oid] = Card_Id(len(db.cards) - 1)
			} else if c, has := cards[parent]; has {
				it := add_item(c, title)
				db.items[it].done = done
			}
		}
	}

	lt := prepare("SELECT note, day, minute, text FROM old.logs WHERE deleted = 0 AND note != 0 ORDER BY id")
	if lt == nil do return
	defer sqlite3_finalize(lt)
	for sqlite3_step(lt) == SQLITE_ROW {
		c, ok := cards[sqlite3_column_int64(lt, 0)]
		if !ok do continue
		at := Time(sqlite3_column_int64(lt, 1)) * 86400 + Time(sqlite3_column_int64(lt, 2)) * 60
		append(
			&db.events,
			Event{card = c, kind = .Comment, text = strings.clone(string(sqlite3_column_text(lt, 3))), at = at},
		)
	}
	touch()
}
