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
	fid: Id
	if typing do fid = history_field()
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

// history_field is what the changes being made belong to: one run of them is one step.
@(private = "file")
history_field :: proc() -> Id {
	if run := pick_run(); run != 0 do return run

	return editing_id()
}

// history_begin stops a typing run once its field loses focus.
history_begin :: proc() {
	if n := len(hist.undo); n > 0 && hist.undo[n - 1].fid != history_field() {
		hist.undo[n - 1].fid = 0
	}
}

// history_cancel takes back the latest step if it belongs to run, leaving nothing to redo.
history_cancel :: proc(run: Id) {
	history_commit()

	count := len(hist.undo)
	if count == 0 || hist.undo[count - 1].fid != run do return

	step := pop(&hist.undo)
	new_from, new_to, err := db.history_apply(step.from, step.to)
	check(err)
	changed()
	if err != .None do return

	check(db.history_drop(new_from, new_to))
	hist.mark = log_mark()
}

@(private = "file")
history_step :: proc(from, to: ^[dynamic]Step, undo: bool) {
	pick_drop()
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

// An Undo button belongs to one particular step, even if another edit arrives via the CLI.
latest_step :: proc() -> i64 {
	if len(hist.undo) == 0 do return 0
	return hist.undo[len(hist.undo) - 1].to
}

history_keys :: proc() {
	if app.search do return
	can := dui.edit_commands(ui)
	if .Undo not_in can && dui.key_pressed(ui, .Z, {.Cmd}) do history_undo()
	if .Redo in can do return
	if dui.key_pressed(ui, .Z, {.Cmd, .Shift}) || dui.key_pressed(ui, .Y, {.Cmd}) do history_redo()
}
