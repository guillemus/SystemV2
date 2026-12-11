package db

// Everything search and CLI refs look through. Matching is the caller's: SQLite folds case for
// ASCII only. Archived is set when the row's card, list or board is.

type Title[ID ~int64] struct {
	ID    ID
	Title string
}

type CardText struct {
	ID       CardID
	Title    string
	Body     string
	Opened   int64
	Archived bool
}

type CommentText struct {
	ID       int64
	Card     CardID
	Text     string
	At       int64
	Archived bool
}

type FileText struct {
	ID       int64
	Card     CardID
	Kind     FileKind
	Name     string
	Archived bool
}

func scanTitle[ID ~int64](s scanner) (t Title[ID], err error) {
	err = s.Scan(&t.ID, &t.Title)
	return
}

func (d *DB) BoardTitles() []Title[BoardID] {
	return all(d, scanTitle[BoardID], "SELECT id, title FROM boards ORDER BY id")
}

func (d *DB) ListTitles() []Title[ListID] {
	return all(d, scanTitle[ListID], "SELECT id, title FROM lists ORDER BY id")
}

const archivedColumn = "(c.archived != 0 OR l.archived != 0 OR b.archived != 0)"

const cardJoins = `
	JOIN lists l ON l.id = c.list
	JOIN boards b ON b.id = l.board `

func (d *DB) CardTexts() []CardText {
	return all(d, func(s scanner) (c CardText, err error) {
		err = s.Scan(&c.ID, &c.Title, &c.Body, &c.Opened, &c.Archived)
		return
	}, "SELECT c.id, c.title, c.body, c.opened, "+archivedColumn+" FROM cards c"+cardJoins+"ORDER BY c.id")
}

func (d *DB) CommentTexts() []CommentText {
	return all(d, func(s scanner) (e CommentText, err error) {
		err = s.Scan(&e.ID, &e.Card, &e.Text, &e.At, &e.Archived)
		return
	}, "SELECT e.id, e.card, e.text, e.at, "+archivedColumn+
		" FROM events e JOIN cards c ON c.id = e.card"+cardJoins+"WHERE e.kind = 0 ORDER BY e.id")
}

func (d *DB) FileTexts() []FileText {
	return all(d, func(s scanner) (f FileText, err error) {
		err = s.Scan(&f.ID, &f.Card, &f.Kind, &f.Name, &f.Archived)
		return
	}, "SELECT f.id, f.card, f.kind, f.name, "+archivedColumn+
		" FROM files f JOIN cards c ON c.id = f.card"+cardJoins+"ORDER BY f.id")
}

type ArchivedKind int

const (
	ArchivedBoard ArchivedKind = iota
	ArchivedList
	ArchivedCard
)

type Archived struct {
	Kind ArchivedKind
	ID   int64
	At   int64
}

// Archive is what's archived, the latest first.
func (d *DB) Archive() []Archived {
	return all(d, func(s scanner) (a Archived, err error) {
		err = s.Scan(&a.Kind, &a.ID, &a.At)
		return
	}, `
		SELECT 0 AS kind, id, archived AS at FROM boards WHERE archived != 0
		UNION ALL
		SELECT 1, id, archived FROM lists WHERE archived != 0
		UNION ALL
		SELECT 2, id, archived FROM cards WHERE archived != 0
		ORDER BY at DESC, kind, id`)
}

// Place is where the app was left; zero before the first time. Not part of undo.
func (d *DB) Place() Place {
	p, _ := one(d, func(s scanner) (p Place, err error) {
		err = s.Scan(&p.Screen, &p.Board, &p.Card)
		return
	}, "SELECT screen, board, card FROM place")
	return p
}

func (d *DB) SetPlace(p Place) {
	d.exec("INSERT OR REPLACE INTO place (id, screen, board, card) VALUES (1, ?, ?, ?)", p.Screen, p.Board, p.Card)
}
