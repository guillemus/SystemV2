package systemv2

import "core:mem/virtual"
import "libs:dui"

// Undo and redo while the app stays open. Every change keeps a copy of the
// whole store as it was before, which for one person's boards is small;
// typing in one field makes one step, not one per key.

HISTORY_LIMIT :: 200

@(private = "file")
Snap :: struct {
	arena: virtual.Arena,
	data:  Data,
	place: Place,
	fid:   Id, // the field being typed in when it was taken
}

@(private = "file")
History :: struct {
	undo, redo: [dynamic]^Snap,
	cur:        ^Snap, // the store as of the last commit
	gen:        u64,
}

@(private = "file")
hist: History

@(private = "file")
snap_take :: proc(fid: Id = 0) -> ^Snap {
	s := new(Snap)
	_ = virtual.arena_init_growing(&s.arena)
	s.data = data_clone(&db.data, virtual.arena_allocator(&s.arena))
	s.place = place()
	s.fid = fid
	return s
}

@(private = "file")
snap_free :: proc(s: ^Snap) {
	if s == nil do return
	virtual.arena_destroy(&s.arena)
	free(s)
}

@(private = "file")
clear_snaps :: proc(list: ^[dynamic]^Snap) {
	for s in list do snap_free(s)
	clear(list)
}

history_init :: proc() {
	hist.cur = snap_take()
	hist.gen = db.gen
}

// history_commit, at the end of a frame, keeps what the store was before
// whatever this frame changed.
history_commit :: proc() {
	if hist.gen == db.gen do return
	hist.gen = db.gen
	fid := editing_id()
	last := len(hist.undo) > 0 ? hist.undo[len(hist.undo) - 1] : nil
	typing := fid != 0 && last != nil && last.fid == fid && len(hist.redo) == 0
	if typing {
		snap_free(hist.cur)
	} else {
		hist.cur.fid = fid
		append(&hist.undo, hist.cur)
		clear_snaps(&hist.redo)
		if len(hist.undo) > HISTORY_LIMIT {
			snap_free(hist.undo[0])
			ordered_remove(&hist.undo, 0)
		}
	}
	hist.cur = snap_take()
}

// history_begin stops a typing run once its field loses focus.
history_begin :: proc() {
	if n := len(hist.undo); n > 0 && hist.undo[n - 1].fid != editing_id() do hist.undo[n - 1].fid = 0
}

@(private = "file")
history_step :: proc(from, to: ^[dynamic]^Snap) {
	history_commit()
	if len(from) == 0 do return
	s := pop(from)
	hist.cur.fid = 0
	append(to, hist.cur)
	data_set(&s.data)
	set_place(s.place, remember = false)
	hist.gen = db.gen
	hist.cur = s
	hist.cur.fid = 0
	blur_field()
}

history_undo :: proc() {history_step(&hist.undo, &hist.redo)}
history_redo :: proc() {history_step(&hist.redo, &hist.undo)}

history_keys :: proc() {
	if app.search do return
	can := dui.edit_commands(ui)
	if .Undo not_in can && dui.key_pressed(ui, .Z, {.Cmd}) do history_undo()
	if .Redo in can do return
	if dui.key_pressed(ui, .Z, {.Cmd, .Shift}) || dui.key_pressed(ui, .Y, {.Cmd}) do history_redo()
}
