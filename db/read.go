package db

// Query runs any one read-only statement, for `systemv2 sql`. A value is nil, int64, float64 or
// string.
func (d *DB) Query(query string) (columns []string, rows [][]any, err error) {
	if err := d.exec("PRAGMA query_only = 1"); err != nil {
		return nil, nil, err
	}
	defer d.exec("PRAGMA query_only = 0")

	res, err := d.sql.Query(query)
	if err != nil {
		return nil, nil, err
	}
	defer res.Close()

	if columns, err = res.Columns(); err != nil {
		return nil, nil, err
	}
	for res.Next() {
		row := make([]any, len(columns))
		into := make([]any, len(columns))
		for i := range row {
			into[i] = &row[i]
		}
		if err := res.Scan(into...); err != nil {
			return nil, nil, err
		}
		for i, v := range row {
			if b, ok := v.([]byte); ok {
				row[i] = string(b)
			}
		}
		rows = append(rows, row)
	}
	return columns, rows, res.Err()
}
