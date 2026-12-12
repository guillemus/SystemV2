package db

import "dsql:dsql"

// Where the app was left; zero before the first time. Not part of undo.
place_get :: proc() -> (place: Place_Row, err: Error) {
	err = dsql.get(conn, &place, `SELECT id, screen, board, card FROM place`)
	if err == .No_Rows do err = .None
	return
}

place_set :: proc(screen: Screen, board: Board_Id, card: Card_Id) -> Error {
	query :: `
		INSERT OR REPLACE INTO place (id, screen, board, card)
		VALUES (1, ?, ?, ?)`

	return dsql.exec(conn, query, screen, board, card)
}
