package db

const boardSelect = "SELECT id, title, pos, archived, pinned FROM boards "

func scanBoard(s scanner) (b Board, err error) {
	err = s.Scan(&b.ID, &b.Title, &b.Pos, &b.Archived, &b.Pinned)
	return
}

func (d *DB) Board(id BoardID) (Board, bool) {
	return one(d, scanBoard, boardSelect+"WHERE id = ?", id)
}

// Boards are those not archived, in their order.
func (d *DB) Boards() []Board {
	return all(d, scanBoard, boardSelect+"WHERE archived = 0 ORDER BY pos, id")
}

func (d *DB) BoardPosEnd() float64 {
	return scalar[float64](d, "SELECT coalesce(max(pos) + 1, 1) FROM boards WHERE archived = 0")
}

func (d *DB) CreateBoard(title string, pos float64) BoardID {
	return BoardID(d.insert("INSERT INTO boards (title, pos, archived, pinned) VALUES (?, ?, 0, 0)", title, pos))
}

func (d *DB) SetBoardTitle(id BoardID, title string) {
	d.exec("UPDATE boards SET title = ? WHERE id = ?", title, id)
}

func (d *DB) SetBoardPos(id BoardID, pos float64) {
	d.exec("UPDATE boards SET pos = ? WHERE id = ?", pos, id)
}

func (d *DB) SetBoardArchived(id BoardID, at int64) {
	d.exec("UPDATE boards SET archived = ? WHERE id = ?", at, id)
}

func (d *DB) BoardPinnedEnd() int64 {
	return scalar[int64](d, "SELECT coalesce(max(pinned), 0) + 1 FROM boards")
}

func (d *DB) SetBoardPinned(id BoardID, pinned int64) {
	d.exec("UPDATE boards SET pinned = ? WHERE id = ?", pinned, id)
}

// DeleteBoard takes the board's lists, cards and labels with it.
func (d *DB) DeleteBoard(id BoardID) error {
	return d.Tx(func() error {
		for _, list := range all(d, scanID[ListID], "SELECT id FROM lists WHERE board = ?", id) {
			if err := d.DeleteList(list); err != nil {
				return err
			}
		}
		if err := d.exec("DELETE FROM labels WHERE board = ?", id); err != nil {
			return err
		}
		return d.exec("DELETE FROM boards WHERE id = ?", id)
	})
}

func scanID[T ~int64](s scanner) (id T, err error) {
	err = s.Scan(&id)
	return
}

const listSelect = "SELECT id, board, title, pos, archived FROM lists "

func scanList(s scanner) (l List, err error) {
	err = s.Scan(&l.ID, &l.Board, &l.Title, &l.Pos, &l.Archived)
	return
}

func (d *DB) List(id ListID) (List, bool) {
	return one(d, scanList, listSelect+"WHERE id = ?", id)
}

// Lists are a board's lists not archived, in their order.
func (d *DB) Lists(board BoardID) []List {
	return all(d, scanList, listSelect+"WHERE board = ? AND archived = 0 ORDER BY pos, id", board)
}

func (d *DB) ListPosEnd(board BoardID) float64 {
	return scalar[float64](d, "SELECT coalesce(max(pos) + 1, 1) FROM lists WHERE board = ? AND archived = 0", board)
}

func (d *DB) CreateList(board BoardID, title string, pos float64) ListID {
	return ListID(d.insert("INSERT INTO lists (board, title, pos, archived) VALUES (?, ?, ?, 0)", board, title, pos))
}

func (d *DB) SetListTitle(id ListID, title string) {
	d.exec("UPDATE lists SET title = ? WHERE id = ?", title, id)
}

func (d *DB) SetListPos(id ListID, pos float64) {
	d.exec("UPDATE lists SET pos = ? WHERE id = ?", pos, id)
}

func (d *DB) SetListArchived(id ListID, at int64) {
	d.exec("UPDATE lists SET archived = ? WHERE id = ?", at, id)
}

func (d *DB) DeleteList(id ListID) error {
	return d.Tx(func() error {
		for _, card := range all(d, scanID[CardID], "SELECT id FROM cards WHERE list = ?", id) {
			if err := d.DeleteCard(card); err != nil {
				return err
			}
		}
		return d.exec("DELETE FROM lists WHERE id = ?", id)
	})
}
