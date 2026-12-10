package db

import "base:runtime"
import "core:fmt"
import "core:os"
import "dsql:dsql"

// One SQLite file holds every board. The app keeps it locked while it runs; the CLI talks to
// the app then, and opens the file itself otherwise.

@(private)
conn: ^dsql.DB

// What a db call can fail with. None is zero, so or_return works.
Error :: dsql.Error

// Why open failed: dsql's error, or a database this build can't read.
Open_Error :: union #shared_nil {
	Error,
	Schema_Error,
}

Schema_Error :: enum {
	None,
	Too_New,
}

app_dir :: proc() -> string {
	home := os.get_env("HOME", context.temp_allocator)
	dir := fmt.tprintf("%s/Library/Application Support/SystemV2", home)
	os.make_directory(dir)
	return dir
}

// path is $SV2_DB, or the app's file in Application Support.
path :: proc() -> string {
	if p := os.get_env("SV2_DB", context.temp_allocator); p != "" do return p
	return fmt.tprintf("%s/boards.db", app_dir())
}

// open opens the database at path(), bringing it to the schema. busy_ms 0 gives up at once
// when the app holds it.
open :: proc(busy_ms := 2000) -> Open_Error {
	return open_at(path(), busy_ms)
}

@(private)
open_at :: proc(file_path: string, busy_ms := 0) -> Open_Error {
	conn = dsql.open(file_path, busy_ms = busy_ms, allocator = runtime.heap_allocator()) or_return
	if err := connection_setup(file_path); err != nil {
		close()
		return err
	}
	return nil
}

@(private = "file")
connection_setup :: proc(file_path: string) -> Open_Error {
	dsql.exec(conn, `PRAGMA locking_mode = EXCLUSIVE`) or_return
	dsql.exec(conn, `PRAGMA journal_mode = WAL`) or_return
	dsql.exec(conn, `PRAGMA synchronous = NORMAL`) or_return
	dsql.exec(conn, `PRAGMA foreign_keys = ON`) or_return
	return migrate(file_path)
}

close :: proc() -> Error {
	err := dsql.close(conn)
	conn = nil
	return err
}

// Transactions are savepoints, so they nest.

begin :: proc(loc := #caller_location) -> Error {
	return dsql.exec(conn, `SAVEPOINT tx`, loc = loc)
}

commit :: proc(loc := #caller_location) -> Error {
	return dsql.exec(conn, `RELEASE tx`, loc = loc)
}

rollback :: proc(loc := #caller_location) -> Error {
	return dsql.exec_script(conn, `ROLLBACK TO tx; RELEASE tx`, loc)
}

error_message :: proc() -> string {
	if conn == nil do return ""
	return dsql.error_message(conn)
}
