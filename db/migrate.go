package db

import (
	_ "embed"
	"errors"
	"fmt"
	"os"
)

//go:embed schema.sql
var schema string

// Never edit a shipped step.
var migrations = []string{constraints, pinned}

const pinned = `ALTER TABLE boards ADD COLUMN pinned INTEGER NOT NULL DEFAULT 0`

// The tables as first made, before schema.sql: nullable columns, no keys, and ids that could be
// reused. Rows whose parent is gone were never shown and are dropped.
const constraints = `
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

// migrate brings the database to the schema: makes an empty one, runs the steps an older one
// missed, after copying it to <file>.v<version>.bak, and refuses a newer one.
func (d *DB) migrate(path string) error {
	var version, tables int
	if err := d.sql.QueryRow("PRAGMA user_version").Scan(&version); err != nil {
		return err
	}
	if err := d.sql.QueryRow("SELECT count(*) FROM sqlite_schema WHERE type = 'table'").Scan(&tables); err != nil {
		return err
	}

	if tables == 0 {
		return d.Tx(func() error {
			if err := d.exec(schema); err != nil {
				return err
			}
			return d.versionSet(len(migrations))
		})
	}
	if version == len(migrations) {
		return nil
	}
	if version > len(migrations) {
		return fmt.Errorf("%s is at version %d, this build reads up to %d; update systemv2", path, version, len(migrations))
	}

	if path != ":memory:" {
		backup := fmt.Sprintf("%s.v%d.bak", path, version)
		if _, err := os.Stat(backup); errors.Is(err, os.ErrNotExist) {
			if err := d.exec("VACUUM INTO ?", backup); err != nil {
				return err
			}
		}
	}

	if err := d.exec("PRAGMA foreign_keys = OFF"); err != nil {
		return err
	}
	defer d.exec("PRAGMA foreign_keys = ON")

	for i, step := range migrations[version:] {
		err := d.Tx(func() error {
			if err := d.exec(step); err != nil {
				return err
			}
			var broken int
			if err := d.sql.QueryRow("SELECT count(*) FROM pragma_foreign_key_check").Scan(&broken); err != nil {
				return err
			}
			if broken != 0 {
				return errors.New("broken foreign keys")
			}
			return d.versionSet(version + i + 1)
		})
		if err != nil {
			return fmt.Errorf("%s: migration %d failed: %w", path, version+i+1, err)
		}
	}
	return nil
}

func (d *DB) versionSet(version int) error {
	return d.exec(fmt.Sprintf("PRAGMA user_version = %d", version))
}
