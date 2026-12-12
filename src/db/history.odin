package db

import "core:fmt"
import "core:slice"
import "core:strings"
import "dsql:dsql"

// The undo log: temporary triggers write, for every row changed on this connection, the SQL
// that changes it back (https://sqlite.org/undoredo.html). The app groups entries into steps.

@(private = "file")
TRACKED :: []string{"boards", "lists", "cards", "labels", "items", "events", "files"}

// Facts the app finds out, not edits: undo leaves them alone.
@(private = "file")
UNTRACKED :: []string{"cards.opened", "files.w", "files.h", "files.count"}

history_init :: proc() -> Error {
	dsql.exec(
		conn,
		`CREATE TEMP TABLE undo_log (seq INTEGER PRIMARY KEY AUTOINCREMENT, tbl TEXT, row INTEGER, op TEXT, sql TEXT)`,
	) or_return

	for table in TRACKED {
		columns := make([dynamic]string, context.temp_allocator)
		dsql.select(conn, &columns, `SELECT name FROM pragma_table_info(?) WHERE pk = 0`, table) or_return
		dsql.exec_script(conn, triggers(table, columns[:])) or_return
	}
	return nil
}

@(private = "file")
triggers :: proc(table: string, columns: []string) -> string {
	names := make([dynamic]string, context.temp_allocator)
	values := make([dynamic]string, context.temp_allocator)
	changed := make([dynamic]string, context.temp_allocator)
	sets := make([dynamic]string, context.temp_allocator)
	for c in columns {
		append(&names, fmt.tprintf(`"%s"`, c))
		append(&values, fmt.tprintf(`quote(old."%s")`, c))
		if slice.contains(UNTRACKED, fmt.tprintf("%s.%s", table, c)) do continue
		append(&changed, fmt.tprintf(`"%s"`, c))
		append(&sets, fmt.tprintf(`'"%s"=' || quote(old."%s")`, c, c))
	}

	return fmt.tprintf(
		`
		CREATE TEMP TRIGGER undo_%[0]s_insert AFTER INSERT ON %[0]s BEGIN
			INSERT INTO undo_log (tbl, row, op, sql)
			VALUES ('%[0]s', new.id, 'i', 'DELETE FROM %[0]s WHERE id=' || new.id);
		END;
		CREATE TEMP TRIGGER undo_%[0]s_update AFTER UPDATE OF %[1]s ON %[0]s BEGIN
			INSERT INTO undo_log (tbl, row, op, sql)
			VALUES ('%[0]s', old.id, 'u', 'UPDATE %[0]s SET ' || %[2]s || ' WHERE id=' || old.id);
		END;
		CREATE TEMP TRIGGER undo_%[0]s_delete BEFORE DELETE ON %[0]s BEGIN
			INSERT INTO undo_log (tbl, row, op, sql)
			VALUES ('%[0]s', old.id, 'd', 'INSERT INTO %[0]s (id,%[3]s) VALUES (' || old.id || ',' || %[4]s || ')');
		END;`,
		table,
		strings.join(changed[:], ",", context.temp_allocator),
		strings.join(sets[:], " || ',' || ", context.temp_allocator),
		strings.join(names[:], ",", context.temp_allocator),
		strings.join(values[:], " || ',' || ", context.temp_allocator),
	)
}

// The latest entry, 0 for none.
history_mark :: proc() -> (seq: i64, err: Error) {
	err = dsql.get(conn, &seq, `SELECT coalesce(max(seq), 0) FROM undo_log`)
	return
}

// Grows the step from..to by what came after it, leaving out updates of rows the step already
// puts back, as when typing in one field.
history_merge :: proc(from, to: i64) -> Error {
	query :: `
		DELETE FROM undo_log AS n
		WHERE n.seq > ?2 AND n.op = 'u' AND EXISTS (
			SELECT 1 FROM undo_log o
			WHERE o.seq BETWEEN ?1 AND ?2 AND o.tbl = n.tbl AND o.row = n.row AND o.op != 'd')`

	return dsql.exec(conn, query, from, to)
}

history_drop :: proc(from, to: i64) -> Error {
	return dsql.exec(conn, `DELETE FROM undo_log WHERE seq BETWEEN ? AND ?`, from, to)
}

// Undoes the step from..to, and returns the step that does it again.
history_apply :: proc(from, to: i64) -> (new_from, new_to: i64, err: Error) {
	query :: `
		SELECT sql
		FROM undo_log
		WHERE seq BETWEEN ? AND ?
		ORDER BY seq DESC`

	statements := make([dynamic]string, context.temp_allocator)
	dsql.select(conn, &statements, query, from, to) or_return

	begin() or_return
	defer if err != nil do rollback()

	dsql.exec(conn, `PRAGMA defer_foreign_keys = ON`) or_return
	history_drop(from, to) or_return
	before := history_mark() or_return
	for s in statements do dsql.exec_script(conn, s) or_return
	new_to = history_mark() or_return
	commit() or_return
	return before + 1, new_to, nil
}
