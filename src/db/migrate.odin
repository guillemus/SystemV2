package db

import "core:fmt"
import "core:log"
import "core:os"
import "dsql:dsql"

@(private)
SCHEMA :: #load("schema.sql", string)

@(private, rodata)
migrations := [?]string{CONSTRAINTS, PINNED, COMPLETED}

@(private)
PINNED :: `ALTER TABLE boards ADD COLUMN pinned INTEGER NOT NULL DEFAULT 0`

@(private)
COMPLETED :: `ALTER TABLE cards ADD COLUMN completed INTEGER NOT NULL DEFAULT 0`

// The tables the app made from its structs before schema.sql: nullable columns, no keys, and
// ids that could be reused. Rows whose parent is gone were never shown and are dropped.
@(private)
CONSTRAINTS :: `
	CREATE TABLE boards_new (
		id INTEGER PRIMARY KEY AUTOINCREMENT,
		title TEXT NOT NULL,
		pos REAL NOT NULL,
		archived INTEGER NOT NULL
	);
	INSERT INTO boards_new (id, title, pos, archived)
	SELECT id, coalesce(title, ''), coalesce(pos, 0), coalesce(archived, 0)
	FROM boards;
	DROP TABLE boards;
	ALTER TABLE boards_new RENAME TO boards;

	CREATE TABLE lists_new (
		id INTEGER PRIMARY KEY AUTOINCREMENT,
		board INTEGER NOT NULL REFERENCES boards(id),
		title TEXT NOT NULL,
		pos REAL NOT NULL,
		archived INTEGER NOT NULL
	);
	INSERT INTO lists_new (id, board, title, pos, archived)
	SELECT id, board, coalesce(title, ''), coalesce(pos, 0), coalesce(archived, 0)
	FROM lists
	WHERE board IN (SELECT id FROM boards);
	DROP TABLE lists;
	ALTER TABLE lists_new RENAME TO lists;
	CREATE INDEX lists_board ON lists (board);

	CREATE TABLE cards_new (
		id INTEGER PRIMARY KEY AUTOINCREMENT,
		list INTEGER NOT NULL REFERENCES lists(id),
		title TEXT NOT NULL,
		body TEXT NOT NULL,
		pos REAL NOT NULL,
		labels INTEGER NOT NULL,
		cover INTEGER NOT NULL,
		created INTEGER NOT NULL,
		opened INTEGER NOT NULL,
		archived INTEGER NOT NULL
	);
	INSERT INTO cards_new (id, list, title, body, pos, labels, cover, created, opened, archived)
	SELECT id, list, coalesce(title, ''), coalesce(body, ''), coalesce(pos, 0), coalesce(labels, 0),
		coalesce(cover, 0), coalesce(created, 0), coalesce(opened, 0), coalesce(archived, 0)
	FROM cards
	WHERE list IN (SELECT id FROM lists);
	DROP TABLE cards;
	ALTER TABLE cards_new RENAME TO cards;
	CREATE INDEX cards_list ON cards (list);

	CREATE TABLE labels_new (
		id INTEGER PRIMARY KEY AUTOINCREMENT,
		board INTEGER NOT NULL REFERENCES boards(id),
		slot INTEGER NOT NULL,
		name TEXT NOT NULL,
		tint INTEGER NOT NULL
	);
	INSERT INTO labels_new (id, board, slot, name, tint)
	SELECT id, board, coalesce(slot, 0), coalesce(name, ''), coalesce(tint, 0)
	FROM labels
	WHERE board IN (SELECT id FROM boards);
	DROP TABLE labels;
	ALTER TABLE labels_new RENAME TO labels;
	CREATE INDEX labels_board ON labels (board);

	CREATE TABLE items_new (
		id INTEGER PRIMARY KEY AUTOINCREMENT,
		card INTEGER NOT NULL REFERENCES cards(id),
		text TEXT NOT NULL,
		done INTEGER NOT NULL,
		pos REAL NOT NULL
	);
	INSERT INTO items_new (id, card, text, done, pos)
	SELECT id, card, coalesce(text, ''), coalesce(done, 0), coalesce(pos, 0)
	FROM items
	WHERE card IN (SELECT id FROM cards);
	DROP TABLE items;
	ALTER TABLE items_new RENAME TO items;
	CREATE INDEX items_card ON items (card);

	CREATE TABLE events_new (
		id INTEGER PRIMARY KEY AUTOINCREMENT,
		card INTEGER NOT NULL REFERENCES cards(id),
		kind INTEGER NOT NULL,
		text TEXT NOT NULL,
		at INTEGER NOT NULL
	);
	INSERT INTO events_new (id, card, kind, text, at)
	SELECT id, card, coalesce(kind, 0), coalesce(text, ''), coalesce(at, 0)
	FROM events
	WHERE card IN (SELECT id FROM cards);
	DROP TABLE events;
	ALTER TABLE events_new RENAME TO events;
	CREATE INDEX events_card ON events (card);

	CREATE TABLE files_new (
		id INTEGER PRIMARY KEY AUTOINCREMENT,
		card INTEGER NOT NULL REFERENCES cards(id),
		kind INTEGER NOT NULL,
		path TEXT NOT NULL,
		name TEXT NOT NULL,
		size INTEGER NOT NULL,
		w INTEGER NOT NULL,
		h INTEGER NOT NULL,
		count INTEGER NOT NULL,
		added INTEGER NOT NULL
	);
	INSERT INTO files_new (id, card, kind, path, name, size, w, h, count, added)
	SELECT id, card, coalesce(kind, 0), coalesce(path, ''), coalesce(name, ''), coalesce(size, 0),
		coalesce(w, 0), coalesce(h, 0), coalesce(count, 0), coalesce(added, 0)
	FROM files
	WHERE card IN (SELECT id FROM cards);
	DROP TABLE files;
	ALTER TABLE files_new RENAME TO files;
	CREATE INDEX files_card ON files (card);

	CREATE TABLE place (
		id INTEGER PRIMARY KEY CHECK (id = 1),
		screen INTEGER NOT NULL,
		board INTEGER NOT NULL,
		card INTEGER NOT NULL
	);`

@(private)
steps: []string = migrations[:]

@(private)
schema_version :: proc() -> (version: int, err: Error) {
	err = dsql.get(conn, &version, `PRAGMA user_version`)
	return
}

@(private)
schema_empty :: proc() -> (bool, Error) {
	tables: int
	err := dsql.get(conn, &tables, `SELECT count(*) FROM sqlite_schema WHERE type = 'table'`)
	return tables == 0, err
}

// Brings the database to the schema: makes an empty one, runs the steps an older one missed,
// after copying it to <file>.v<version>.bak, and refuses a newer one.
@(private)
migrate :: proc(file_path: string) -> Open_Error {
	version := schema_version() or_return
	empty := schema_empty() or_return

	if empty {
		begin() or_return
		if err := dsql.exec_script(conn, SCHEMA); err != nil {
			rollback()
			return err
		}
		version_set(len(steps)) or_return
		return commit()
	}
	if version == len(steps) do return nil
	if version > len(steps) {
		log.errorf("%s is at version %d, this build reads up to %d; update systemv2", file_path, version, len(steps))
		return Schema_Error.Too_New
	}

	if file_path != ":memory:" {
		backup := fmt.tprintf("%s.v%d.bak", file_path, version)
		if !os.exists(backup) do dsql.exec(conn, `VACUUM INTO ?`, backup) or_return
	}

	dsql.exec(conn, `PRAGMA foreign_keys = OFF`) or_return
	defer dsql.exec(conn, `PRAGMA foreign_keys = ON`)

	for step, i in steps[version:] {
		begin() or_return
		err := dsql.exec_script(conn, step)
		if err == nil do err = keys_check()
		if err == nil do err = version_set(version + i + 1)
		if err != nil {
			rollback()
			log.errorf("%s: migration %d failed", file_path, version + i + 1)
			return err
		}
		commit() or_return
	}
	return nil
}

@(private = "file")
version_set :: proc(version: int) -> Error {
	return dsql.exec(conn, fmt.tprintf("PRAGMA user_version = %d", version))
}

@(private = "file")
keys_check :: proc() -> Error {
	broken: int
	dsql.get(conn, &broken, `SELECT count(*) FROM pragma_foreign_key_check`) or_return
	return broken == 0 ? .None : .Foreign_Key
}
