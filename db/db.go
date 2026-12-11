// Package db is the one SQLite file holding every board. The app keeps it locked while it
// runs; the CLI talks to the app then, and opens the file itself otherwise.
package db

import (
	"database/sql"
	"errors"
	"fmt"
	"log"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"time"

	sqlite "modernc.org/sqlite"
)

type DB struct {
	sql    *sql.DB
	failed error
}

func AppDir() string {
	home, _ := os.UserHomeDir()
	return filepath.Join(home, "Library", "Application Support", "SystemV2")
}

// Path is $SV2_DB, or the app's file in Application Support.
func Path() string {
	if p := os.Getenv("SV2_DB"); p != "" {
		return p
	}
	return filepath.Join(AppDir(), "boards.db")
}

// Open opens the database at path, bringing it to the schema. A busy of 0 gives up at once
// when another process holds it.
func Open(path string, busy time.Duration) (*DB, error) {
	d, err := connect(path, busy)
	if err != nil {
		return nil, err
	}
	if err := d.migrate(path); err != nil {
		d.Close()
		return nil, err
	}
	return d, nil
}

func connect(path string, busy time.Duration) (*DB, error) {
	dsn := ":memory:"
	if path != ":memory:" {
		if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
			return nil, err
		}
		abs, err := filepath.Abs(path)
		if err != nil {
			return nil, err
		}
		dsn = (&url.URL{Scheme: "file", Path: abs}).String()
	}
	dsn += fmt.Sprintf("?_pragma=busy_timeout(%d)", busy.Milliseconds())

	handle, err := sql.Open("sqlite", dsn)
	if err != nil {
		return nil, err
	}
	// The lock, the pragmas and the undo triggers belong to one connection.
	handle.SetMaxOpenConns(1)
	handle.SetMaxIdleConns(1)

	d := &DB{sql: handle}
	for _, pragma := range []string{
		"PRAGMA locking_mode = EXCLUSIVE",
		"PRAGMA journal_mode = WAL",
		"PRAGMA synchronous = NORMAL",
		"PRAGMA foreign_keys = ON",
	} {
		if _, err := handle.Exec(pragma); err != nil {
			handle.Close()
			return nil, err
		}
	}
	return d, nil
}

func (d *DB) Close() error {
	return d.sql.Close()
}

// IsLocked reports whether Open failed because another process holds the database.
func IsLocked(err error) bool {
	var e *sqlite.Error
	return errors.As(err, &e) && e.Code()&0xff == 5
}

// Tx runs fn in a savepoint, so transactions nest.
func (d *DB) Tx(fn func() error) error {
	if err := d.exec("SAVEPOINT tx"); err != nil {
		return err
	}
	done := false
	defer func() {
		if !done {
			d.exec("ROLLBACK TO tx; RELEASE tx")
		}
	}()
	if err := fn(); err != nil {
		return err
	}
	done = true
	return d.exec("RELEASE tx")
}

func (d *DB) exec(query string, args ...any) error {
	_, err := d.sql.Exec(query, args...)
	if err != nil {
		d.report(query, err)
	}
	return err
}

func (d *DB) insert(query string, args ...any) int64 {
	res, err := d.sql.Exec(query, args...)
	if err != nil {
		d.report(query, err)
		return 0
	}
	id, _ := res.LastInsertId()
	return id
}

type scanner interface{ Scan(...any) error }

// all reads every row before returning, as the one connection is busy until then.
func all[T any](d *DB, scan func(scanner) (T, error), query string, args ...any) []T {
	rows, err := d.sql.Query(query, args...)
	if err != nil {
		d.report(query, err)
		return nil
	}
	defer rows.Close()

	var out []T
	for rows.Next() {
		v, err := scan(rows)
		if err != nil {
			d.report(query, err)
			return nil
		}
		out = append(out, v)
	}
	if err := rows.Err(); err != nil {
		d.report(query, err)
	}
	return out
}

func one[T any](d *DB, scan func(scanner) (T, error), query string, args ...any) (T, bool) {
	v, err := scan(d.sql.QueryRow(query, args...))
	if err != nil {
		if !errors.Is(err, sql.ErrNoRows) {
			d.report(query, err)
		}
		var zero T
		return zero, false
	}
	return v, true
}

func scalar[T any](d *DB, query string, args ...any) T {
	v, _ := one(d, func(s scanner) (v T, err error) {
		err = s.Scan(&v)
		return
	}, query, args...)
	return v
}

// TakeError is the latest failure of a call that returns none, since last asked.
func (d *DB) TakeError() error {
	err := d.failed
	d.failed = nil
	return err
}

func (d *DB) report(query string, err error) {
	d.failed = err
	log.Printf("db: %v in %s", err, strings.Join(strings.Fields(query), " "))
}
