package db

const cardSelect = `
	SELECT c.id, c.list, c.title, c.body, c.pos, c.labels, c.cover, c.created, c.opened, c.archived,
		(SELECT count(*) FROM items i WHERE i.card = c.id),
		(SELECT count(*) FROM items i WHERE i.card = c.id AND i.done != 0),
		(SELECT count(*) FROM events e WHERE e.card = c.id AND e.kind = 0),
		(SELECT count(*) FROM files f WHERE f.card = c.id),
		coalesce((SELECT f.path FROM files f WHERE f.id = c.cover AND f.card = c.id AND f.kind = 2), '')
	FROM cards c `

func scanCard(s scanner) (c Card, err error) {
	err = s.Scan(&c.ID, &c.List, &c.Title, &c.Body, &c.Pos, &c.Labels, &c.Cover, &c.Created, &c.Opened, &c.Archived,
		&c.Items, &c.Done, &c.Comments, &c.Files, &c.CoverPath)
	return
}

func (d *DB) Card(id CardID) (Card, bool) {
	return one(d, scanCard, cardSelect+"WHERE c.id = ?", id)
}

// Cards are a list's cards not archived, in their order.
func (d *DB) Cards(list ListID) []Card {
	return all(d, scanCard, cardSelect+"WHERE c.list = ? AND c.archived = 0 ORDER BY c.pos, c.id", list)
}

func (d *DB) CardPosEnd(list ListID) float64 {
	return scalar[float64](d, "SELECT coalesce(max(pos) + 1, 1) FROM cards WHERE list = ? AND archived = 0", list)
}

func (d *DB) CreateCard(list ListID, title string, pos float64, created int64) CardID {
	return CardID(d.insert(`
		INSERT INTO cards (list, title, body, pos, labels, cover, created, opened, archived)
		VALUES (?, ?, '', ?, 0, 0, ?, 0, 0)`, list, title, pos, created))
}

func (d *DB) SetCardTitle(id CardID, title string) {
	d.exec("UPDATE cards SET title = ? WHERE id = ?", title, id)
}

func (d *DB) SetCardBody(id CardID, body string) {
	d.exec("UPDATE cards SET body = ? WHERE id = ?", body, id)
}

func (d *DB) SetCardPlace(id CardID, list ListID, pos float64) {
	d.exec("UPDATE cards SET list = ?, pos = ? WHERE id = ?", list, pos, id)
}

func (d *DB) SetCardLabels(id CardID, labels int64) {
	d.exec("UPDATE cards SET labels = ? WHERE id = ?", labels, id)
}

func (d *DB) SetCardCover(id CardID, file int64) {
	d.exec("UPDATE cards SET cover = ? WHERE id = ?", file, id)
}

func (d *DB) SetCardCreated(id CardID, at int64) {
	d.exec("UPDATE cards SET created = ? WHERE id = ?", at, id)
}

func (d *DB) SetCardOpened(id CardID, at int64) {
	d.exec("UPDATE cards SET opened = ? WHERE id = ?", at, id)
}

func (d *DB) SetCardArchived(id CardID, at int64) {
	d.exec("UPDATE cards SET archived = ? WHERE id = ?", at, id)
}

func (d *DB) DeleteCard(id CardID) error {
	return d.Tx(func() error {
		for _, q := range []string{
			"DELETE FROM items WHERE card = ?",
			"DELETE FROM events WHERE card = ?",
			"DELETE FROM files WHERE card = ?",
			"DELETE FROM cards WHERE id = ?",
		} {
			if err := d.exec(q, id); err != nil {
				return err
			}
		}
		return nil
	})
}
