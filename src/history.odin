package systemv2

import "core:strings"
import "libs:dui"

HISTORY_LIMIT :: 1000

History_Spot :: struct {
	place: Place,
	fid:   Id,
	caret: int,
}

History_Change :: struct {
	is_log:         bool,
	at:             int,
	note_a, note_b: Note,
	log_a, log_b:   Log,
}

History_Entry :: struct {
	changes: [dynamic]History_Change,
	a, b:    History_Spot,
	fid:     Id,
}

History :: struct {
	undo, redo: [dynamic]History_Entry,
	notes:      [dynamic]Note,
	logs:       [dynamic]Log,
	gen:        u64,
	start:      History_Spot,
}

hist: History

@(private = "file")
copy_note :: proc(n: Note) -> Note {
	c := n
	c.title = strings.clone(n.title)
	c.body = strings.clone(n.body)
	return c
}

@(private = "file")
copy_log :: proc(l: Log) -> Log {
	c := l
	c.text = strings.clone(l.text)
	return c
}

@(private = "file")
free_note :: proc(n: Note) {
	delete(n.title)
	delete(n.body)
}

@(private = "file")
free_change :: proc(c: History_Change) {
	if c.is_log {
		delete(c.log_a.text)
		delete(c.log_b.text)
	} else {
		free_note(c.note_a)
		free_note(c.note_b)
	}
}

@(private = "file")
free_entry :: proc(e: History_Entry) {
	for c in e.changes do free_change(c)
	delete(e.changes)
}

@(private = "file")
clear_entries :: proc(list: ^[dynamic]History_Entry) {
	for e in list do free_entry(e)
	clear(list)
}

@(private = "file")
same_note :: proc(a, b: Note) -> bool {
	x, y := a, b
	x.updated, x.shut = y.updated, y.shut
	return x == y
}

@(private = "file")
spot_now :: proc() -> History_Spot {
	fid := editing_id()
	return {place(), fid, fid != 0 ? caret_of(fid) : 0}
}

@(private = "file")
is_noop :: proc(c: History_Change) -> bool {
	if c.is_log do return (c.log_a.deleted && c.log_b.deleted) || c.log_a == c.log_b
	return (c.note_a.deleted && c.note_b.deleted) || same_note(c.note_a, c.note_b)
}

@(private = "file")
text_only :: proc(c: History_Change) -> bool {
	if c.is_log {
		a, b := c.log_a, c.log_b
		a.text, b.text = "", ""
		return a == b
	}
	a, b := c.note_a, c.note_b
	a.title, a.body, b.title, b.body = "", "", "", ""
	return same_note(a, b)
}

@(private = "file")
is_empty_removal :: proc(c: History_Change) -> bool {
	if c.is_log do return !c.log_a.deleted && c.log_b.deleted && c.log_a.text == ""
	return !c.note_a.deleted && c.note_b.deleted && c.note_a.title == "" && c.note_a.body == ""
}

@(private = "file")
find_change :: proc(e: ^History_Entry, c: History_Change) -> int {
	for x, i in e.changes do if x.is_log == c.is_log && x.at == c.at do return i
	return -1
}

@(private = "file")
was_created :: proc(c: History_Change) -> bool {
	return c.is_log ? c.log_a.deleted : c.note_a.deleted
}

@(private = "file")
merge_changes :: proc(e: ^History_Entry, changes: []History_Change) {
	for c in changes {
		i := find_change(e, c)
		if i < 0 {
			append(&e.changes, c)
			continue
		}
		x := &e.changes[i]
		if c.is_log {
			delete(x.log_b.text)
			delete(c.log_a.text)
			x.log_b = c.log_b
		} else {
			free_note(x.note_b)
			free_note(c.note_a)
			x.note_b = c.note_b
		}
		if is_noop(x^) {
			free_change(x^)
			ordered_remove(&e.changes, i)
		}
	}
}

@(private = "file")
close_last :: proc() {
	e := &hist.undo[len(hist.undo) - 1]
	e.b = spot_now()
	if len(e.changes) > 0 do return
	free_entry(pop(&hist.undo))
}

history_init :: proc() {
	for n in db.notes do append(&hist.notes, copy_note(n))
	for l in db.logs do append(&hist.logs, copy_log(l))
	hist.gen = db.gen
}

history_begin :: proc() {
	hist.start = spot_now()
	if n := len(hist.undo); n > 0 && hist.undo[n - 1].fid != editing_id() do hist.undo[n - 1].fid = 0
}

history_commit :: proc() {
	if hist.gen == db.gen do return
	hist.gen = db.gen
	for len(hist.notes) < len(db.notes) do append(&hist.notes, Note{deleted = true})
	for len(hist.logs) < len(db.logs) do append(&hist.logs, Log{deleted = true})

	changes := make([dynamic]History_Change, context.temp_allocator)
	for &n, i in db.notes {
		s := &hist.notes[i]
		if same_note(s^, n) {
			s.updated, s.shut = n.updated, n.shut
			continue
		}
		append(&changes, History_Change{at = i, note_a = s^, note_b = copy_note(n)})
		s^ = copy_note(n)
	}
	for &l, i in db.logs {
		s := &hist.logs[i]
		if s^ == l do continue
		append(&changes, History_Change{is_log = true, at = i, log_a = s^, log_b = copy_log(l)})
		s^ = copy_log(l)
	}
	if len(changes) == 0 do return

	last: ^History_Entry
	if n := len(hist.undo); n > 0 do last = &hist.undo[n - 1]

	fid := ui.focus
	typing := len(changes) == 1 && text_only(changes[0]) && fid != 0 && eds.want == 0 && editing_id() == fid
	if typing && last != nil && last.fid == fid && len(last.changes) == 1 && find_change(last, changes[0]) == 0 {
		merge_changes(last, changes[:])
		close_last()
		return
	}

	if last != nil {
		folds := true
		for c in changes {
			i := find_change(last, c)
			if !is_empty_removal(c) || i < 0 || !was_created(last.changes[i]) {
				folds = false
				break
			}
		}
		if folds {
			merge_changes(last, changes[:])
			close_last()
			return
		}
	}

	e := History_Entry {
		a   = hist.start,
		b   = spot_now(),
		fid = typing ? fid : 0,
	}
	append(&e.changes, ..changes[:])
	append(&hist.undo, e)
	clear_entries(&hist.redo)
	if len(hist.undo) > HISTORY_LIMIT {
		free_entry(hist.undo[0])
		ordered_remove(&hist.undo, 0)
	}
}

@(private = "file")
put_note :: proc(i: int, v: Note) {
	shut := db.notes[i].shut
	free_note(db.notes[i])
	free_note(hist.notes[i])
	db.notes[i] = copy_note(v)
	db.notes[i].shut = shut
	hist.notes[i] = copy_note(db.notes[i])
}

@(private = "file")
put_log :: proc(i: int, v: Log) {
	delete(db.logs[i].text)
	delete(hist.logs[i].text)
	db.logs[i] = copy_log(v)
	hist.logs[i] = copy_log(v)
}

@(private = "file")
history_step :: proc(from, to: ^[dynamic]History_Entry, forward: bool) {
	history_commit()
	if len(from) == 0 do return
	want := from[len(from) - 1]
	spot := forward ? want.b : want.a
	if spot.place != place() {
		go(spot.place)
		history_commit()
		if len(from) == 0 do return
	}
	e := pop(from)
	spot = forward ? e.b : e.a
	#reverse for c in e.changes {
		if c.is_log do put_log(c.at, forward ? c.log_b : c.log_a)
		else do put_note(c.at, forward ? c.note_b : c.note_a)
	}
	e.fid = 0
	append(to, e)
	touch()
	hist.gen = db.gen

	clear(&undo_ids)
	if app.toast_undo {
		delete(app.toast)
		app.toast = ""
		app.toast_undo = false
	}
	app.fresh = 0
	if spot.fid != 0 do focus_field(spot.fid, spot.caret)
	else do blur_field()
}

history_undo :: proc() {
	history_step(&hist.undo, &hist.redo, false)
}

history_redo :: proc() {
	history_step(&hist.redo, &hist.undo, true)
}

history_keys :: proc() {
	if app.search do return
	can := dui.edit_commands(ui)
	if .Undo not_in can && dui.key_pressed(ui, .Z, {.Cmd}) do history_undo()
	if .Redo in can do return
	if dui.key_pressed(ui, .Z, {.Cmd, .Shift}) || dui.key_pressed(ui, .Y, {.Cmd}) do history_redo()
}
