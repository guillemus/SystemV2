package db

const labelSelect = "SELECT id, board, slot, name, tint FROM labels "

func scanLabel(s scanner) (l Label, err error) {
	err = s.Scan(&l.ID, &l.Board, &l.Slot, &l.Name, &l.Tint)
	return
}

func (d *DB) Label(id LabelID) (Label, bool) {
	return one(d, scanLabel, labelSelect+"WHERE id = ?", id)
}

func (d *DB) Labels(board BoardID) []Label {
	return all(d, scanLabel, labelSelect+"WHERE board = ? ORDER BY id", board)
}

func (d *DB) CreateLabel(board BoardID, slot int, name string, tint Tint) LabelID {
	return LabelID(d.insert("INSERT INTO labels (board, slot, name, tint) VALUES (?, ?, ?, ?)", board, slot, name, tint))
}

func (d *DB) SetLabelName(id LabelID, name string) {
	d.exec("UPDATE labels SET name = ? WHERE id = ?", name, id)
}

func (d *DB) SetLabelTint(id LabelID, tint Tint) {
	d.exec("UPDATE labels SET tint = ? WHERE id = ?", tint, id)
}

// DeleteLabel takes the label off its board's cards too.
func (d *DB) DeleteLabel(id LabelID) error {
	return d.Tx(func() error {
		err := d.exec(`
			UPDATE cards
			SET labels = cards.labels & ~(1 << l.slot)
			FROM labels l, lists s
			WHERE l.id = ? AND s.board = l.board AND cards.list = s.id AND cards.labels & (1 << l.slot) != 0`, id)
		if err != nil {
			return err
		}
		return d.exec("DELETE FROM labels WHERE id = ?", id)
	})
}

const itemSelect = "SELECT id, card, text, done, pos FROM items "

func scanItem(s scanner) (i Item, err error) {
	err = s.Scan(&i.ID, &i.Card, &i.Text, &i.Done, &i.Pos)
	return
}

func (d *DB) Item(id int64) (Item, bool) {
	return one(d, scanItem, itemSelect+"WHERE id = ?", id)
}

func (d *DB) Items(card CardID) []Item {
	return all(d, scanItem, itemSelect+"WHERE card = ? ORDER BY pos, id", card)
}

func (d *DB) ItemPosEnd(card CardID) float64 {
	return scalar[float64](d, "SELECT coalesce(max(pos) + 1, 1) FROM items WHERE card = ?", card)
}

func (d *DB) CreateItem(card CardID, text string, pos float64) int64 {
	return d.insert("INSERT INTO items (card, text, done, pos) VALUES (?, ?, 0, ?)", card, text, pos)
}

func (d *DB) SetItemText(id int64, text string) {
	d.exec("UPDATE items SET text = ? WHERE id = ?", text, id)
}

func (d *DB) SetItemDone(id int64, done bool) {
	d.exec("UPDATE items SET done = ? WHERE id = ?", done, id)
}

func (d *DB) SetItemPos(id int64, pos float64) {
	d.exec("UPDATE items SET pos = ? WHERE id = ?", pos, id)
}

func (d *DB) DeleteItem(id int64) {
	d.exec("DELETE FROM items WHERE id = ?", id)
}

const eventSelect = "SELECT id, card, kind, text, at FROM events "

func scanEvent(s scanner) (e Event, err error) {
	err = s.Scan(&e.ID, &e.Card, &e.Kind, &e.Text, &e.At)
	return
}

func (d *DB) Event(id int64) (Event, bool) {
	return one(d, scanEvent, eventSelect+"WHERE id = ?", id)
}

// Events are a card's comments and what happened to it, newest first.
func (d *DB) Events(card CardID) []Event {
	return all(d, scanEvent, eventSelect+"WHERE card = ? ORDER BY at DESC, id DESC", card)
}

func (d *DB) CreateEvent(card CardID, kind EventKind, text string, at int64) int64 {
	return d.insert("INSERT INTO events (card, kind, text, at) VALUES (?, ?, ?, ?)", card, kind, text, at)
}

func (d *DB) SetEventText(id int64, text string) {
	d.exec("UPDATE events SET text = ? WHERE id = ?", text, id)
}

func (d *DB) SetEventAt(id int64, at int64) {
	d.exec("UPDATE events SET at = ? WHERE id = ?", at, id)
}

func (d *DB) DeleteEvent(id int64) {
	d.exec("DELETE FROM events WHERE id = ?", id)
}

const fileSelect = "SELECT id, card, kind, path, name, size, w, h, count, added FROM files "

func scanFile(s scanner) (f File, err error) {
	err = s.Scan(&f.ID, &f.Card, &f.Kind, &f.Path, &f.Name, &f.Size, &f.W, &f.H, &f.Count, &f.Added)
	return
}

func (d *DB) File(id int64) (File, bool) {
	return one(d, scanFile, fileSelect+"WHERE id = ?", id)
}

func (d *DB) Files(card CardID) []File {
	return all(d, scanFile, fileSelect+"WHERE card = ? ORDER BY id", card)
}

func (d *DB) CreateFile(f File) int64 {
	return d.insert(`
		INSERT INTO files (card, kind, path, name, size, w, h, count, added)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
		f.Card, f.Kind, f.Path, f.Name, f.Size, f.W, f.H, f.Count, f.Added)
}

func (d *DB) SetFileName(id int64, name string) {
	d.exec("UPDATE files SET name = ? WHERE id = ?", name, id)
}

func (d *DB) SetFileAdded(id, at int64) {
	d.exec("UPDATE files SET added = ? WHERE id = ?", at, id)
}

func (d *DB) SetFilePixels(id int64, w, h int) {
	d.exec("UPDATE files SET w = ?, h = ? WHERE id = ?", w, h, id)
}

// SetFileCount applies only while the file is still the one that was measured.
func (d *DB) SetFileCount(id int64, path string, count int) {
	d.exec("UPDATE files SET count = ? WHERE id = ? AND path = ?", count, id, path)
}

// DeleteFile takes it off as its card's cover too.
func (d *DB) DeleteFile(id int64) error {
	return d.Tx(func() error {
		if err := d.exec("UPDATE cards SET cover = 0 WHERE cover = ?", id); err != nil {
			return err
		}
		return d.exec("DELETE FROM files WHERE id = ?", id)
	})
}
