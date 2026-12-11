package db

import (
	_ "embed"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

//go:embed testdata/schema_v0.sql
var schemaV0 string

func describe(d *DB) string {
	text := func(s scanner) (v string, err error) {
		err = s.Scan(&v)
		return
	}
	var out strings.Builder
	for _, table := range all(d, text, "SELECT name FROM sqlite_schema WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name") {
		fmt.Fprintln(&out, table)
		for _, query := range []string{
			`SELECT concat_ws(' ', name, type, "notnull", pk) FROM pragma_table_info(?) ORDER BY cid`,
			`SELECT concat_ws(' ', "table", "from", "to") FROM pragma_foreign_key_list(?) ORDER BY id`,
			`SELECT name FROM pragma_index_list(?) ORDER BY name`,
		} {
			for _, line := range all(d, text, query, table) {
				fmt.Fprintln(&out, " ", line)
			}
		}
	}
	return out.String()
}

func open(t *testing.T, path string) *DB {
	t.Helper()
	d, err := Open(path, 0)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { d.Close() })
	return d
}

func TestOldDatabaseComesToTheSchemaWithItsRows(t *testing.T) {
	want := describe(open(t, ":memory:"))

	path := filepath.Join(t.TempDir(), "old.db")
	old, err := connect(path, 0)
	if err != nil {
		t.Fatal(err)
	}
	old.exec("PRAGMA foreign_keys = OFF")
	if err := old.exec(schemaV0); err != nil {
		t.Fatal(err)
	}
	if err := old.exec(`
		INSERT INTO boards VALUES (1, 'kept', 1, 0);
		INSERT INTO lists VALUES (2, 1, 'Doing', 1, 0);
		INSERT INTO cards VALUES (3, 2, 'card', '', 1, 0, 0, 0, 0, 0);
		INSERT INTO items VALUES (4, 3, 'item', 1, 1);
		INSERT INTO items VALUES (5, 99, 'orphan', 0, 1);`); err != nil {
		t.Fatal(err)
	}
	old.Close()

	d := open(t, path)
	rows := scalar[int](d, `SELECT (SELECT count(*) FROM boards) + (SELECT count(*) FROM lists) +
		(SELECT count(*) FROM cards) + (SELECT count(*) FROM items)`)
	if rows != 4 {
		t.Errorf("rows = %d, want 4", rows)
	}
	if v := scalar[int](d, "PRAGMA user_version"); v != len(migrations) {
		t.Errorf("version = %d, want %d", v, len(migrations))
	}
	if got := describe(d); got != want {
		t.Errorf("schema differs:\n%s\nwant:\n%s", got, want)
	}
	if _, err := os.Stat(path + ".v0.bak"); err != nil {
		t.Error("no backup:", err)
	}
}

func TestUndoAndRedoPutRowsBack(t *testing.T) {
	d := open(t, ":memory:")
	if err := d.StartHistory(); err != nil {
		t.Fatal(err)
	}

	board := d.CreateBoard("Work", 1)
	list := d.CreateList(board, "Doing", 1)
	card := d.CreateCard(list, "it's a card", 1.5, 0)
	made := d.Mark()

	if err := d.DeleteBoard(board); err != nil {
		t.Fatal(err)
	}
	from, to, err := d.ApplyStep(made+1, d.Mark())
	if err != nil {
		t.Fatal(err)
	}
	if back, _ := d.Card(card); back.Title != "it's a card" || back.Pos != 1.5 {
		t.Errorf("card = %+v", back)
	}

	if _, _, err = d.ApplyStep(from, to); err != nil {
		t.Fatal(err)
	}
	if _, ok := d.Card(card); ok {
		t.Error("redo left the card")
	}
}

func TestSecondOpenIsRefused(t *testing.T) {
	path := filepath.Join(t.TempDir(), "boards.db")
	open(t, path)
	if _, err := Open(path, 0); !IsLocked(err) {
		t.Fatal("second open:", err)
	}
}

func TestQueryOnlyReads(t *testing.T) {
	d := open(t, ":memory:")
	d.CreateBoard("Work", 1)
	columns, rows, err := d.Query("SELECT id, title, pos, NULL AS n FROM boards")
	if err != nil || len(columns) != 4 || len(rows) != 1 || rows[0][1] != "Work" || rows[0][3] != nil {
		t.Fatal(columns, rows, err)
	}
	if _, _, err := d.Query("DELETE FROM boards"); err == nil {
		t.Fatal("wrote")
	}
}
