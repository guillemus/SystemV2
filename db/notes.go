package db

// Reading the notes.db of the notes app this was.

type OldNote struct {
	ID, Kind, Parent int64
	Title, Body      string
	Done             bool
	Created          int64 // days since 1970
}

type OldLog struct {
	Note, Day, Minute int64
	Text              string
}

func (d *DB) ReadNotes(path string) (notes []OldNote, logs []OldLog, err error) {
	if err := d.exec("ATTACH DATABASE ? AS old", path); err != nil {
		return nil, nil, err
	}
	defer d.exec("DETACH DATABASE old")

	notes = all(d, func(s scanner) (n OldNote, err error) {
		err = s.Scan(&n.ID, &n.Kind, &n.Parent, &n.Title, &n.Body, &n.Done, &n.Created)
		return
	}, `
		SELECT id, kind, coalesce(parent, 0), coalesce(title, ''), coalesce(body, ''),
			coalesce(done, 0), coalesce(created, 0)
		FROM old.notes
		WHERE deleted = 0
		ORDER BY kind, ord`)
	logs = all(d, func(s scanner) (l OldLog, err error) {
		err = s.Scan(&l.Note, &l.Day, &l.Minute, &l.Text)
		return
	}, `
		SELECT note, coalesce(day, 0), coalesce(minute, 0), coalesce(text, '')
		FROM old.logs
		WHERE deleted = 0 AND note != 0
		ORDER BY id`)
	return notes, logs, nil
}
