#+test
package db

import "core:fmt"
import "core:strings"
import "core:testing"
import "dsql:dsql"

@(private = "file")
describe :: proc() -> string {
	out := strings.builder_make(context.temp_allocator)
	tables := make([dynamic]string, context.temp_allocator)
	dsql.select(
		conn,
		&tables,
		`SELECT name FROM sqlite_schema WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name`,
	)
	for table in tables {
		fmt.sbprintfln(&out, "%s", table)
		for query in ([]string{`SELECT concat_ws(' ', name, type, "notnull", pk) FROM pragma_table_info(?) ORDER BY cid`, `SELECT concat_ws(' ', "table", "from", "to") FROM pragma_foreign_key_list(?) ORDER BY id`, `SELECT name FROM pragma_index_list(?) ORDER BY name`}) {
			lines := make([dynamic]string, context.temp_allocator)
			dsql.select(conn, &lines, query, table)
			for line in lines do fmt.sbprintfln(&out, "  %s", line)
		}
	}
	return strings.to_string(out)
}

@(test)
test_old_database_comes_to_the_schema_with_its_rows :: proc(t: ^testing.T) {
	testing.expect(t, open_at(":memory:") == nil)
	want := describe()
	close()

	err: Error
	conn, err = dsql.open(":memory:")
	testing.expect_value(t, err, Error.None)
	defer close()

	dsql.exec_script(conn, #load("testdata/schema_v0.sql", string))
	dsql.exec_script(
		conn,
		`INSERT INTO boards VALUES (1, 'kept', 1, 0);
		INSERT INTO lists VALUES (2, 1, 'Doing', 1, 0);
		INSERT INTO cards VALUES (3, 2, 'card', '', 1, 0, 0, 0, 0, 0);
		INSERT INTO items VALUES (4, 3, 'item', 1, 1);
		INSERT INTO items VALUES (5, 99, 'orphan', 0, 1);`,
	)

	testing.expect(t, migrate(":memory:") == nil)
	rows: int
	dsql.get(
		conn,
		&rows,
		`SELECT (SELECT count(*) FROM boards) + (SELECT count(*) FROM lists) + (SELECT count(*) FROM cards) + (SELECT count(*) FROM items)`,
	)
	testing.expect_value(t, rows, 4)
	version, _ := schema_version()
	testing.expect_value(t, version, len(steps))
	testing.expect_value(t, describe(), want)
}

@(test)
test_undo_and_redo_put_rows_back :: proc(t: ^testing.T) {
	testing.expect(t, open_at(":memory:") == nil)
	defer close()
	testing.expect_value(t, history_init(), Error.None)

	board, _ := board_create("Work", 1)
	list, _ := list_create(board, "Doing", 1)
	card, _ := card_create(list, "it's a card", 1.5, 0)
	made, _ := history_mark()

	testing.expect_value(t, board_delete(board), Error.None)
	gone, _ := history_mark()

	from, to, err := history_apply(made + 1, gone)
	testing.expect_value(t, err, Error.None)
	back, _ := card_get(card, context.temp_allocator)
	testing.expect_value(t, back.title, "it's a card")
	testing.expect_value(t, back.pos, f32(1.5))

	_, _, err = history_apply(from, to)
	testing.expect_value(t, err, Error.None)
	_, get_err := card_get(card, context.temp_allocator)
	testing.expect_value(t, get_err, Error.No_Rows)
}
