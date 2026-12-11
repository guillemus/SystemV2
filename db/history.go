package db

import (
	"fmt"
	"slices"
	"strings"
)

// The undo log: temporary triggers write, for every row changed on this connection, the SQL
// that changes it back (https://sqlite.org/undoredo.html). The app groups entries into steps.

var tracked = []string{"boards", "lists", "cards", "labels", "items", "events", "files"}

// Facts the app finds out, not edits: undo leaves them alone.
var untracked = []string{"cards.opened", "files.w", "files.h", "files.count"}

func (d *DB) StartHistory() error {
	err := d.exec("CREATE TEMP TABLE undo_log (seq INTEGER PRIMARY KEY AUTOINCREMENT, tbl TEXT, row INTEGER, op TEXT, sql TEXT)")
	if err != nil {
		return err
	}
	for _, table := range tracked {
		columns := all(d, func(s scanner) (name string, err error) {
			err = s.Scan(&name)
			return
		}, "SELECT name FROM pragma_table_info(?) WHERE pk = 0", table)
		if err := d.exec(triggers(table, columns)); err != nil {
			return err
		}
	}
	return nil
}

func triggers(table string, columns []string) string {
	var names, values, changed, sets []string
	for _, c := range columns {
		names = append(names, `"`+c+`"`)
		values = append(values, `quote(old."`+c+`")`)
		if slices.Contains(untracked, table+"."+c) {
			continue
		}
		changed = append(changed, `"`+c+`"`)
		sets = append(sets, fmt.Sprintf(`'"%s"=' || quote(old."%s")`, c, c))
	}

	return fmt.Sprintf(`
		CREATE TEMP TRIGGER undo_%[1]s_insert AFTER INSERT ON %[1]s BEGIN
			INSERT INTO undo_log (tbl, row, op, sql)
			VALUES ('%[1]s', new.id, 'i', 'DELETE FROM %[1]s WHERE id=' || new.id);
		END;
		CREATE TEMP TRIGGER undo_%[1]s_update AFTER UPDATE OF %[2]s ON %[1]s BEGIN
			INSERT INTO undo_log (tbl, row, op, sql)
			VALUES ('%[1]s', old.id, 'u', 'UPDATE %[1]s SET ' || %[3]s || ' WHERE id=' || old.id);
		END;
		CREATE TEMP TRIGGER undo_%[1]s_delete BEFORE DELETE ON %[1]s BEGIN
			INSERT INTO undo_log (tbl, row, op, sql)
			VALUES ('%[1]s', old.id, 'd', 'INSERT INTO %[1]s (id,%[4]s) VALUES (' || old.id || ',' || %[5]s || ')');
		END;`,
		table,
		strings.Join(changed, ","),
		strings.Join(sets, " || ',' || "),
		strings.Join(names, ","),
		strings.Join(values, " || ',' || "),
	)
}

// Mark is the latest entry, 0 for none.
func (d *DB) Mark() int64 {
	return scalar[int64](d, "SELECT coalesce(max(seq), 0) FROM undo_log")
}

// MergeSteps grows the step from..to by what came after it, leaving out updates of rows the step
// already puts back, as when typing in one field.
func (d *DB) MergeSteps(from, to int64) {
	d.exec(`
		DELETE FROM undo_log AS n
		WHERE n.seq > ?2 AND n.op = 'u' AND EXISTS (
			SELECT 1 FROM undo_log o
			WHERE o.seq BETWEEN ?1 AND ?2 AND o.tbl = n.tbl AND o.row = n.row AND o.op != 'd')`, from, to)
}

func (d *DB) DropSteps(from, to int64) error {
	return d.exec("DELETE FROM undo_log WHERE seq BETWEEN ? AND ?", from, to)
}

// ApplyStep undoes the step from..to, and returns the step that does it again.
func (d *DB) ApplyStep(from, to int64) (newFrom, newTo int64, err error) {
	statements := all(d, func(s scanner) (sql string, err error) {
		err = s.Scan(&sql)
		return
	}, "SELECT sql FROM undo_log WHERE seq BETWEEN ? AND ? ORDER BY seq DESC", from, to)

	err = d.Tx(func() error {
		if err := d.exec("PRAGMA defer_foreign_keys = ON"); err != nil {
			return err
		}
		if err := d.DropSteps(from, to); err != nil {
			return err
		}
		newFrom = d.Mark() + 1
		for _, s := range statements {
			if err := d.exec(s); err != nil {
				return err
			}
		}
		newTo = d.Mark()
		return nil
	})
	return newFrom, newTo, err
}
