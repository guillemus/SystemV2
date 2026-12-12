package db

import "dsql:dsql"

label_get :: proc(id: Label_Id, allocator := context.allocator) -> (label: Label_Row, err: Error) {
	query :: `
		SELECT id, board, slot, name, tint
		FROM labels
		WHERE id = ?`

	err = dsql.get(conn, &label, query, id, allocator = allocator)
	return
}

label_list :: proc(board: Board_Id, allocator := context.allocator) -> ([dynamic]Label_Row, Error) {
	query :: `
		SELECT id, board, slot, name, tint
		FROM labels
		WHERE board = ?
		ORDER BY id`

	labels := make([dynamic]Label_Row, allocator)
	err := dsql.select(conn, &labels, query, board)
	return labels, err
}

label_create :: proc(board: Board_Id, slot: u8, name: string, tint: Tint) -> (Label_Id, Error) {
	query :: `
		INSERT INTO labels (board, slot, name, tint)
		VALUES (?, ?, ?, ?)`

	id, err := dsql.insert(conn, query, board, slot, name, tint)
	return Label_Id(id), err
}

label_set_name :: proc(id: Label_Id, name: string) -> Error {
	return dsql.exec(conn, `UPDATE labels SET name = ? WHERE id = ?`, name, id)
}

label_set_tint :: proc(id: Label_Id, tint: Tint) -> Error {
	return dsql.exec(conn, `UPDATE labels SET tint = ? WHERE id = ?`, tint, id)
}

// Takes the label off its board's cards too.
label_delete :: proc(id: Label_Id) -> (err: Error) {
	clear_slot :: `
		UPDATE cards
		SET labels = cards.labels & ~(1 << l.slot)
		FROM labels l, lists s
		WHERE l.id = ? AND s.board = l.board AND cards.list = s.id AND cards.labels & (1 << l.slot) != 0`

	begin() or_return
	defer if err != nil do rollback()

	dsql.exec(conn, clear_slot, id) or_return
	dsql.exec(conn, `DELETE FROM labels WHERE id = ?`, id) or_return
	return commit()
}
