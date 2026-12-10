#+test
package db

import "core:reflect"
import "core:testing"
import "dsql:dsql"

@(private = "file")
Column :: struct {
	name:    string,
	type:    string,
	notnull: bool,
	pk:      bool,
}

@(test)
test_schema_odin_matches_schema_sql :: proc(t: ^testing.T) {
	testing.expect(t, open_at(":memory:") == nil)
	defer close()

	tables := make([dynamic]string, context.temp_allocator)
	dsql.select(
		conn,
		&tables,
		`SELECT name FROM sqlite_schema WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name`,
	)
	testing.expect_value(t, len(tables), len(schema_rows))

	for entry in schema_rows {
		columns := make([dynamic]Column, context.temp_allocator)
		dsql.select(
			conn,
			&columns,
			`SELECT name, type, "notnull", pk FROM pragma_table_info(?) ORDER BY cid`,
			entry.table,
		)
		fields := reflect.struct_fields_zipped(entry.row)
		if !testing.expectf(t, len(fields) == len(columns), "%s: %d fields, %d columns", entry.table, len(fields), len(columns)) do continue

		for column, i in columns {
			field := fields[i]
			testing.expectf(t, field.name == column.name, "%s.%s is column %s", entry.table, field.name, column.name)
			testing.expectf(t, column.notnull || column.pk, "%s.%s is nullable", entry.table, column.name)

			want := "INTEGER"
			if reflect.is_string(field.type) do want = "TEXT"
			if reflect.is_float(field.type) do want = "REAL"
			testing.expectf(t, column.type == want, "%s.%s is %s", entry.table, column.name, column.type)
		}
	}
}
