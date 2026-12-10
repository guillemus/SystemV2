package systemv2

import "app:db"
import "libs:dui"

// Undo and redo while the app stays open. The database logs how to take back each change
// (src/db/history.odin); a step is what one frame logged, and typing in one field makes one
// step, not one per key.

HISTORY_LIMIT :: 200

@(private = "file")
Step :: struct {
	from, to:      i64, // log entries
	fid:           Id, // the field being typed in when it was made
	before, after: Place,
}

@(private = "file")
History :: struct {
	undo, redo: [dynamic]Step,
	mark:       i64, // the log as of the last commit
	at:         Place, // where that was
}

@(private = "file")
hist: History

history_init :: proc() {
	check(db.history_init())
	hist.at = place()
}

@(private = "file")
log_mark :: proc() -> i64 {
	seq, err := db.history_mark()
	check(err)
	return seq
}

@(private = "file")
steps_drop :: proc(list: ^[dynamic]Step) {
	for s in list do check(db.history_drop(s.from, s.to))
	clear(list)
}

// history_commit, at the end of a frame, makes a step of whatever this frame changed. With
// typing off it never joins the step before.
history_commit :: proc(typing := true) {
	top := log_mark()
	if top <= hist.mark {
		// Navigating alone logs nothing, and undoing the next change comes back here.
		hist.at = place()
		return
	}
	fid := typing ? editing_id() : 0
	n := len(hist.undo)
	if fid != 0 && n > 0 && hist.undo[n - 1].fid == fid && len(hist.redo) == 0 {
		last := &hist.undo[n - 1]
		check(db.history_merge(last.from, last.to))
		last.to = log_mark()
		last.after = place()
	} else {
		steps_drop(&hist.redo)
		append(&hist.undo, Step{hist.mark + 1, top, fid, hist.at, place()})
		if len(hist.undo) > HISTORY_LIMIT {
			check(db.history_drop(hist.undo[0].from, hist.undo[0].to))
			ordered_remove(&hist.undo, 0)
		}
	}
	hist.mark = log_mark()
	hist.at = place()
}

// history_begin stops a typing run once its field loses focus.
history_begin :: proc() {
	if n := len(hist.undo); n > 0 && hist.undo[n - 1].fid != editing_id() do hist.undo[n - 1].fid = 0
}

@(private = "file")
history_step :: proc(from, to: ^[dynamic]Step, undo: bool) {
	history_commit()
	if len(from) == 0 do return
	s := pop(from)
	new_from, new_to, err := db.history_apply(s.from, s.to)
	check(err)
	changed()
	if err != .None do return
	append(to, Step{new_from, new_to, 0, s.before, s.after})
	set_place(undo ? s.before : s.after, remember = false)
	hist.mark = log_mark()
	hist.at = place()
	blur_field()
}

history_undo :: proc() {history_step(&hist.undo, &hist.redo, true)}
history_redo :: proc() {history_step(&hist.redo, &hist.undo, false)}

history_keys :: proc() {
	if app.search do return
	can := dui.edit_commands(ui)
	if .Undo not_in can && dui.key_pressed(ui, .Z, {.Cmd}) do history_undo()
	if .Redo in can do return
	if dui.key_pressed(ui, .Z, {.Cmd, .Shift}) || dui.key_pressed(ui, .Y, {.Cmd}) do history_redo()
}
