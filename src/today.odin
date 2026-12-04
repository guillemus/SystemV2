package systemv2

import "core:fmt"
import "core:slice"
import "core:strings"
import "libs:dui"

// Today reads like a paper log: the day's tasks and the lines written on it
// in one column, tasks carried over from earlier days until they're done.
// Under it the earlier days, each folded to a line, open on demand.

DAY_COL :: 860

today_screen :: proc() {
	cw := min(f32(DAY_COL), ui.size.x - SIDEBAR) - 80
	if dui.scroll(ui, {width = dui.grow(), height = dui.grow(), key = 1}) {
		if dui.row(ui, {width = dui.grow(), justify = .Center, padding = {0, 34, 0, 120}}) {
			if dui.column(ui, {width = dui.fixed(cw)}) {
				txt("Today", 12.5, ACCENT, .Semibold, 1.45)
				dui.gap(ui, 6)
				txt(day_long(db.today), 30, TEXT, .Bold)
				dui.gap(ui, 22)
				today_blocks()
				earlier_days()
			}
		}
	}
}

@(private = "file")
Block :: struct {
	task:  Note_Id,
	log:   int,
	order: f32,
}

// Today is edited like one document. Every row is a field: a task, its
// subtasks and the lines under it, a line of the day, and the empty row at
// the end. The arrows move between rows; Enter splits a row into a new one
// of its kind, or on an empty row takes it out a level; Tab and Shift-Tab
// move a row in and out; Backspace at a row's start goes up; Cmd-Enter
// ticks a task; Alt-Shift-Up and Down move a row.

@(private = "file")
Row_Kind :: enum u8 {
	Task, // on Today, at the top level
	Sub, // a subtask of one
	Note, // a line under a task
	Day, // a line of the day
	End, // the empty row at the end
}

@(private = "file")
Outline :: struct {
	on:     bool, // Today's rows are being drawn
	rows:   [dynamic]Id, // this frame's rows, top to bottom
	items:  [dynamic]Row_Item,
	blocks: []Block,
	from:   Id, // a row asking to go to the one above or below
	dir:    int, // -1 up, 1 down, 0 up to its end
	at:     int, // the caret it leaves from
}

@(private = "file")
ol: Outline

@(private = "file")
Row_Item :: struct {
	fid:  Id,
	kind: Row_Kind,
	r:    Rect,
	task: Note_Id,
	li:   int,
}

@(private = "file")
Row_Selection :: struct {
	on, dragging, all: bool,
	anchor, head:      Id,
	step_from:         Id,
	step:              int,
}

@(private = "file")
row_sel: Row_Selection

outline_selecting :: proc() -> bool {
	return row_sel.on
}

outline_clear :: proc() {
	row_sel = {}
}

@(private = "file")
row_selected :: proc(fid: Id) -> bool {
	if !row_sel.on do return false
	a, h, me := -1, -1, -1
	for it, i in ol.items {
		if it.fid == row_sel.anchor do a = i
		if it.fid == row_sel.head do h = i
		if it.fid == fid do me = i
	}
	return a >= 0 && h >= 0 && me >= min(a, h) && me <= max(a, h)
}

@(private = "file")
today_blocks :: proc() {
	blocks := make([dynamic]Block, context.temp_allocator)
	for t in today_tasks() do append(&blocks, Block{task = t, order = note(t).today_at})
	for l, i in db.logs do if !l.deleted && l.note == 0 && l.day == db.today do append(&blocks, Block{log = i, order = l.order})
	slice.stable_sort_by(blocks[:], proc(a, b: Block) -> bool {return a.order < b.order})

	// Last frame's rows, for the selection drawn this frame.
	prev_items := ol.items
	ol.on = true
	ol.rows = make([dynamic]Id, context.temp_allocator)
	ol.items = make([dynamic]Row_Item, context.temp_allocator)
	ol.blocks = blocks[:]
	_ = prev_items

	// ⌘A with a row's whole text selected selects every row.
	if fid := ui.focus; !app.search && app.renaming == 0 && !row_sel.on && fid != 0 && fid != id("composer") {
		if s, ok := field_text(fid); ok {
			lo, hi := dui.field_selection(ui, fid)
			if lo == 0 && hi == len(s) && dui.key_peek(ui, .A, {.Cmd}) && is_outline_row(fid) {
				dui.key_pressed(ui, .A, {.Cmd})
				row_sel.all = true
			}
		}
	}
	for b in blocks {
		if b.task != 0 do today_task(b.task, db.today)
		else do log_line(b.log)
	}
	composer()
	ol.on = false
	outline_nav()
	outline_select()
}

// The rows of the frame before, to tell an outline row before it's drawn.
@(private = "file")
last_rows: map[Id]bool

@(private = "file")
is_outline_row :: proc(fid: Id) -> bool {
	return fid in last_rows
}

@(private = "file")
outline_row :: proc(fid: Id, kind: Row_Kind, row: Id, task: Note_Id = 0, li := -1) {
	if !ol.on do return
	append(&ol.rows, fid)
	if kind != .End do append(&ol.items, Row_Item{fid, kind, dui.interact(ui, row).rect, task, li})
}

@(private = "file")
item_index :: proc(fid: Id) -> int {
	for it, i in ol.items do if it.fid == fid do return i
	return -1
}

@(private = "file")
item_at_y :: proc(y: f32) -> int {
	at := 0
	for it, i in ol.items do if it.r.y <= y do at = i
	return at
}

@(private = "file")
selected_items :: proc() -> []Row_Item {
	a, h := item_index(row_sel.anchor), item_index(row_sel.head)
	if a < 0 || h < 0 do return nil
	return ol.items[min(a, h):max(a, h) + 1]
}

@(private = "file")
copy_selection :: proc(items: []Row_Item) {
	b := strings.builder_make(context.temp_allocator)
	for it, i in items {
		if i > 0 do strings.write_byte(&b, '\n')
		switch it.kind {
		case .Task, .Sub:
			n := note(it.task)
			if it.kind == .Sub do strings.write_string(&b, "    ")
			strings.write_string(&b, n.done ? "- [x] " : "- [ ] ")
			strings.write_string(&b, n.title)
		case .Note:
			strings.write_string(&b, "    - ")
			strings.write_string(&b, db.logs[it.li].text)
		case .Day:
			strings.write_string(&b, db.logs[it.li].text)
		case .End:
		}
	}
	if ui.host.clipboard_set != nil do ui.host.clipboard_set(ui.host.user, strings.to_string(b))
}

@(private = "file")
remove_selection :: proc(items: []Row_Item) {
	kept := false
	for it in items {
		switch it.kind {
		case .Task:
			if note(it.task).deleted do continue
			_, l := board_of(it.task)
			kept = l != 0
			if kept do take_off_today(it.task)
			else do drop_note(it.task)
		case .Sub:
			if !kept && !note(it.task).deleted do drop_note(it.task)
		case .Note:
			if kept do continue
			db.logs[it.li].deleted = true
			touch()
		case .Day:
			kept = false
			db.logs[it.li].deleted = true
			touch()
		case .End:
		}
	}
	toast(fmt.tprintf("Removed %d row%s from Today. ⌘Z brings them back", len(items), len(items) == 1 ? "" : "s"))
	outline_clear()
}

@(private = "file")
tick_selection :: proc(items: []Row_Item) {
	all_done := true
	for it in items do if it.task != 0 && !note(it.task).done do all_done = false
	for it in items do if it.task != 0 && note(it.task).done == all_done do set_done(it.task, !all_done)
}

@(private = "file")
move_selection :: proc(dir: int, extend: bool) {
	h := item_index(row_sel.head)
	j := clamp(h + dir, 0, len(ol.items) - 1)
	if extend {
		row_sel.head = ol.items[j].fid
		return
	}
	fid := ol.items[j].fid
	outline_clear()
	focus_field(fid)
}

@(private = "file")
outline_select :: proc() {
	clear(&last_rows)
	for r in ol.rows do last_rows[r] = true
	s := &row_sel
	if len(ol.items) == 0 {
		s^ = {}
		return
	}
	if s.all {
		s^ = {
			on     = true,
			anchor = ol.items[0].fid,
			head   = ol.items[len(ol.items) - 1].fid,
		}
		blur_field()
	}
	if s.step != 0 {
		i := item_index(s.step_from)
		j := i + s.step
		s.step = 0
		if i >= 0 && j >= 0 && j < len(ol.items) {
			s^ = {
				on     = true,
				anchor = ol.items[i].fid,
				head   = ol.items[j].fid,
			}
			blur_field()
		}
	}
	// A drag that starts in a row's text and leaves the row selects rows.
	p := ui.pointer
	if !s.on && p.down[.Left] && ui.focus != 0 {
		i := item_index(ui.focus)
		if i >= 0 {
			r := ol.items[i].r
			started := p.press_pos.y >= r.y && p.press_pos.y < r.y + r.h
			y := started ? dui.pointer_pos(ui).y : r.y
			if y < r.y || y >= r.y + r.h {
				j := item_at_y(y)
				if j != i {
					s^ = {
						on       = true,
						dragging = true,
						anchor   = ui.focus,
						head     = ol.items[j].fid,
					}
					blur_field()
				}
			}
		}
	}
	if !s.on do return
	if item_index(s.anchor) < 0 || item_index(s.head) < 0 {
		s^ = {}
		return
	}
	if s.dragging {
		if p.down[.Left] do s.head = ol.items[item_at_y(dui.pointer_pos(ui).y)].fid
		else do s.dragging = false
		ui.dirty = true
		return
	}
	if p.pressed[.Left] {
		s^ = {}
		return
	}
	items := selected_items()
	switch {
	case dui.key_pressed(ui, .Escape):
		s^ = {}
	case dui.key_pressed(ui, .A, {.Cmd}):
		s.anchor, s.head = ol.items[0].fid, ol.items[len(ol.items) - 1].fid
	case dui.key_pressed(ui, .C, {.Cmd}):
		copy_selection(items)
		toast(fmt.tprintf("Copied %d row%s", len(items), len(items) == 1 ? "" : "s"))
	case dui.key_pressed(ui, .X, {.Cmd}):
		copy_selection(items)
		remove_selection(items)
	case dui.key_pressed(ui, .Backspace), dui.key_pressed(ui, .Delete):
		remove_selection(items)
	case dui.key_pressed(ui, .Enter, {.Cmd}):
		tick_selection(items)
	case dui.key_pressed(ui, .Up, {.Shift}):
		move_selection(-1, true)
	case dui.key_pressed(ui, .Down, {.Shift}):
		move_selection(1, true)
	case dui.key_pressed(ui, .Up):
		move_selection(-1, false)
	case dui.key_pressed(ui, .Down):
		move_selection(1, false)
	}
}

@(private = "file")
open_to_write :: proc(nid: Note_Id) {
	open_note(nid)
	focus_field(id("page-body", int(nid)))
}

// outline_go asks to move to the row above or below, once all are drawn.
@(private = "file")
outline_go :: proc(fid: Id, f: Ed) {
	if f.shift_up || f.shift_down {
		row_sel.step_from, row_sel.step = fid, f.shift_up ? -1 : 1
		return
	}
	if f.up do ol.from, ol.dir, ol.at = fid, -1, caret_of(fid)
	if f.down do ol.from, ol.dir, ol.at = fid, 1, caret_of(fid)
	if f.backspace_start do ol.from, ol.dir = fid, 0
}

@(private = "file")
outline_nav :: proc() {
	if ol.from == 0 do return
	defer ol.from = 0
	for r, i in ol.rows {
		if r != ol.from do continue
		j := i + (ol.dir > 0 ? 1 : -1)
		if j < 0 || j >= len(ol.rows) do return
		if ol.dir == 0 do focus_field(ol.rows[j])
		else do focus_field(ol.rows[j], ol.dir < 0 && ol.at == 0 ? -1 : ol.at)
		return
	}
}

// block_order is an order just after a block of Today, or just before it:
// the task's, or with no task the line li's.
@(private = "file")
block_order :: proc(task: Note_Id, li: int, after: bool) -> f32 {
	for b, i in ol.blocks {
		if task != 0 ? b.task != task : (b.task != 0 || b.log != li) do continue
		if after do return i + 1 < len(ol.blocks) ? (b.order + ol.blocks[i + 1].order) / 2 : b.order + 1
		return i > 0 ? (ol.blocks[i - 1].order + b.order) / 2 : b.order - 1
	}
	return today_end()
}

// task_above is the task of the closest block above, for Tab to go into.
@(private = "file")
task_above :: proc(task: Note_Id, li: int) -> Note_Id {
	above := Note_Id(0)
	for b in ol.blocks {
		if task != 0 ? b.task == task : (b.task == 0 && b.log == li) do return above
		if b.task != 0 do above = b.task
	}
	return 0
}

@(private = "file")
move_block :: proc(task: Note_Id, li: int, dir: int) {
	for b, i in ol.blocks {
		if task != 0 ? b.task != task : (b.task != 0 || b.log != li) do continue
		j := i + dir
		if j < 0 || j >= len(ol.blocks) do return
		o := ol.blocks[j]
		bo, oo := o.order, b.order
		if bo == oo do bo += f32(dir) * 0.001
		set_block_order(b, bo)
		set_block_order(o, oo)
		return
	}
}

@(private = "file")
set_block_order :: proc(b: Block, order: f32) {
	if b.task != 0 {
		note(b.task).today_at = order
		touch(note(b.task))
	} else {
		db.logs[b.log].order = order
		touch()
	}
}

@(private = "file")
task_fid :: proc(nid: Note_Id) -> Id {
	return id2("ttitle", int(nid), int(db.today))
}

// new_today_task makes a task on Today, in no list. One made empty goes
// again if left so.
@(private = "file")
new_today_task :: proc(title: string, order: f32) -> Note_Id {
	nid := new_note(.Task, 0, title)
	n := note(nid)
	n.day, n.since, n.today_at = db.today, db.today, order
	if title == "" do app.fresh, app.fresh_ctx = nid, int(db.today)
	return nid
}

@(private = "file")
new_day_line :: proc(text: string, order: f32) -> int {
	li := add_log(0, text)
	db.logs[li].order = order
	return li
}

// note_lines are the lines written under a task on a day, in their order.
note_lines :: proc(nid: Note_Id, day: Day) -> []int {
	out := make([dynamic]int, context.temp_allocator)
	for l, i in db.logs do if !l.deleted && l.note == nid && l.day == day do append(&out, i)
	slice.stable_sort_by(out[:], proc(a, b: int) -> bool {return db.logs[a].order < db.logs[b].order})
	return out[:]
}

// new_note_line puts a line under task nid on Today, next to line li.
@(private = "file")
new_note_line :: proc(nid: Note_Id, li: int, text: string, after: bool) -> int {
	lines := note_lines(nid, db.today)
	at: f32 = after ? f32(len(lines)) : -1
	for l, k in lines {
		db.logs[l].order = f32(k)
		if l == li do at = after ? f32(k) + 0.5 : f32(k) - 0.5
	}
	nl := add_log(nid, text)
	db.logs[nl].order = at
	return nl
}

@(private = "file")
can_unmake :: proc(nid: Note_Id) -> bool {
	n := note(nid)
	return n.parent == 0 && len(children(nid, .Task)) == 0 && len(note_lines(nid, db.today)) == 0 && n.body == ""
}

@(private = "file")
task_keys :: proc(nid: Note_Id, tid: Id, f: Ed) {
	n := note(nid)
	if !f.focused do return
	outline_go(tid, f)
	if f.shift_enter {
		open_to_write(nid)
		return
	}
	if f.cmd_enter {
		set_done(nid, !n.done)
		return
	}
	if f.submitted {
		c := min(caret_of(tid), len(f.text))
		switch {
		case f.text == "":
			// An empty task loses its box and becomes a line.
			if !can_unmake(nid) do return
			li := new_day_line("", n.today_at)
			drop_note(nid)
			focus_field(id("day-line", li), 0)
		case c == 0:
			t := new_today_task("", block_order(nid, 0, false))
			focus_field(task_fid(t), 0)
		case:
			tail := f.text[c:]
			set_text(&n.title, f.text[:c])
			t := new_today_task(tail, block_order(nid, 0, true))
			focus_field(task_fid(t), 0)
		}
		return
	}
	if f.backspace_empty && can_unmake(nid) {
		ol.from, ol.dir = tid, 0
		drop_note(nid)
		return
	}
	if f.tab {
		// Into the task above, as its last subtask.
		above := task_above(nid, 0)
		if above == 0 || len(children(nid, .Task)) > 0 do return
		c := caret_of(tid)
		n.parent = above
		n.order = order_before(children(above, .Task), 1 << 30)
		n.day, n.since = 0, 0
		touch(n)
		focus_field(id2("sub", int(nid), int(db.today)), c)
		return
	}
	if f.alt_up do move_block(nid, 0, -1)
	if f.alt_down do move_block(nid, 0, 1)
}

// outdent_sub takes a subtask out to Today's top level, after its task.
@(private = "file")
outdent_sub :: proc(sid: Note_Id, c: int) {
	s := note(sid)
	at := block_order(top_task(s.parent), 0, true)
	s.parent = 0
	s.day, s.since, s.today_at = db.today, db.today, at
	touch(s)
	if s.title == "" do app.fresh, app.fresh_ctx = sid, int(db.today)
	focus_field(task_fid(sid), c)
}

@(private = "file")
sub_keys :: proc(sid: Note_Id, fid: Id, f: Ed, ctx: int) {
	s := note(sid)
	if !f.focused do return
	outline_go(fid, f)
	if f.shift_enter {
		open_to_write(sid)
		return
	}
	if f.cmd_enter {
		set_done(sid, !s.done)
		return
	}
	if f.submitted {
		c := min(caret_of(fid), len(f.text))
		switch {
		case f.text == "":
			outdent_sub(sid, 0)
		case c == 0:
			sibs := children(s.parent, .Task)
			for x, i in sibs do if x == sid {
				t := new_note(.Task, s.parent, "")
				note(t).order = i > 0 ? (note(sibs[i - 1]).order + s.order) / 2 : s.order - 1
				touch()
				new_subtask(t, ctx)
			}
		case:
			tail := f.text[c:]
			set_text(&s.title, f.text[:c])
			t := insert_after(sid, .Task)
			set_text(&note(t).title, tail)
			new_subtask(t, ctx)
			focus_field(id2("sub", int(t), ctx), 0)
		}
		return
	}
	if f.backspace_empty {
		ol.from, ol.dir = fid, 0
		drop_note(sid)
		return
	}
	if f.shift_tab {
		outdent_sub(sid, caret_of(fid))
		return
	}
	for dir in ([]int{-1, 1}) {
		if !(dir < 0 ? f.alt_up : f.alt_down) do continue
		sibs := children(s.parent, .Task)
		for x, i in sibs do if x == sid && i + dir >= 0 && i + dir < len(sibs) {
			o := note(sibs[i + dir])
			s.order, o.order = o.order, s.order
			touch(s)
		}
	}
}

@(private = "file")
note_keys :: proc(li: int, fid: Id, f: Ed) {
	if !f.focused do return
	outline_go(fid, f)
	nid := db.logs[li].note
	if f.submitted {
		c := min(caret_of(fid), len(f.text))
		switch {
		case f.text == "":
			// Out a level: a line of the day, after its task.
			db.logs[li].note = 0
			db.logs[li].order = block_order(top_task(nid), 0, true)
			touch()
			focus_field(id("day-line", li), 0)
		case c == 0:
			focus_field(id("note-line", new_note_line(nid, li, "", false)), 0)
		case:
			tail := f.text[c:]
			set_text(&db.logs[li].text, f.text[:c])
			focus_field(id("note-line", new_note_line(nid, li, tail, true)), 0)
		}
		return
	}
	if f.backspace_empty {
		ol.from, ol.dir = fid, 0
		db.logs[li].deleted = true
		touch()
		return
	}
	if f.shift_tab {
		c := caret_of(fid)
		db.logs[li].note = 0
		db.logs[li].order = block_order(top_task(nid), 0, true)
		touch()
		focus_field(id("day-line", li), c)
	}
}

@(private = "file")
day_keys :: proc(li: int, fid: Id, f: Ed) {
	if !f.focused do return
	outline_go(fid, f)
	// "[ ] " at the start makes the line a task.
	if f.changed {
		for pre in ([]string{"[ ] ", "[] "}) {
			if !strings.has_prefix(f.text, pre) do continue
			t := new_today_task(f.text[len(pre):], db.logs[li].order)
			db.logs[li].deleted = true
			touch()
			focus_field(task_fid(t))
			return
		}
	}
	if f.submitted {
		c := min(caret_of(fid), len(f.text))
		switch {
		case f.text == "":
			blur_field()
		case c == 0:
			focus_field(id("day-line", new_day_line("", block_order(0, li, false))), 0)
		case:
			tail := f.text[c:]
			set_text(&db.logs[li].text, f.text[:c])
			focus_field(id("day-line", new_day_line(tail, block_order(0, li, true))), 0)
		}
		return
	}
	if f.backspace_empty {
		ol.from, ol.dir = fid, 0
		db.logs[li].deleted = true
		touch()
		return
	}
	if f.tab {
		// Under the task above, as its last line.
		above := task_above(0, li)
		if above == 0 do return
		c := caret_of(fid)
		db.logs[li].note = above
		db.logs[li].order = f32(len(note_lines(above, db.today)))
		touch()
		focus_field(id("note-line", li), c)
		return
	}
	if f.alt_up do move_block(0, li, -1)
	if f.alt_down do move_block(0, li, 1)
}

// row_box is an outline row's box: a hover tint, the selection's, and
// the focused row's.
@(private = "file")
row_box :: proc(fid: Id, pad: dui.Pad, key: u64) -> dui.Box {
	sel := row_selected(fid)
	return {
		dir = .Row,
		width = dui.grow(),
		padding = pad,
		align = .Start,
		radius = 7,
		fill = sel ? SELECTION : focused(fid) ? HOVER : {},
		hover = {fill = sel ? SELECTION : HOVER},
		key = key,
	}
}

// today_task draws a task as it stood on day, with the subtasks and lines
// of that day under it. Today's are edited in place.
today_task :: proc(nid: Note_Id, day: Day) {
	n := note(nid)
	done := n.done && n.done_on <= day
	editing := day == db.today
	tid := task_fid(nid)
	if editing && nid == app.fresh && n.title == "" && !focused(tid) {
		app.fresh = 0
		drop_note(nid)
		return
	}
	dui.scope(ui, int(nid) * 100003 + int(day))
	list_name := ""
	if _, l := board_of(nid); l != 0 do list_name = note(l).title
	f: Ed
	if dui.box(ui, row_box(tid, {8, 6, 6, 6}, 0)) {
		hovered := dui.here(ui).hovered
		if dui.box(ui, {height = dui.fixed(14.5 * 1.5), justify = .Center}) {
			if checkbox(done) do set_done(nid, !done)
		}
		dui.gap(ui, 12)
		look := Ed_Look {
			size        = 14.5,
			color       = done ? MUTED : TEXT,
			w           = .Medium,
			lh          = 1.5,
			placeholder = "Task",
			rich        = .Line,
			nav         = true,
			strike      = done,
		}
		if editing {
			f = edit_field(tid, n.title, look)
			if f.link != "" do follow_link(f.link)
			if f.changed do set_text(&n.title, f.text)
		} else {
			if dui.box(
				ui,
				{width = dui.grow(), clickable = true, cursor = .Pointer, role = .Link, label = untitled(n.title)},
			) {
				txt(untitled(n.title), 14.5, look.color, .Medium, 1.5, width = dui.grow())
			}
			if dui.interact(ui, ui.last_id).clicked do open_note(nid)
		}
		if list_name != "" {
			dui.gap(ui, 12)
			txt(list_name, 12, FAINT, lh = 1.8)
		}
		dui.gap(ui, 2)
		if hovered || focused(tid) {
			if icon_button(.Expand, 13, 22, FAINT, "Open", 2).clicked do open_note(nid)
		} else {
			dui.gap(ui, 22)
		}
	}
	row := ui.last_id
	note_menu(nid)
	if editing {
		outline_row(tid, .Task, row, nid)
		task_keys(nid, tid, f)
	}
	if dui.column(ui, {width = dui.grow(), padding = {28 + 8, 0, 0, 0}}) do task_body(nid, day)
}

@(private = "file")
task_body :: proc(nid: Note_Id, day: Day) {
	subs := children(nid, .Task)
	ctx := int(day)
	if day == db.today {
		for s in subs do if !note(s).done || note(s).done_on == day do subtask_row(s, ctx)
	} else {
		for s in subs do if note(s).done && note(s).done_on == day do subtask_row(s, ctx)
	}
	for li in note_lines(nid, day) do note_line(li)
}

// new_subtask focuses a subtask just made; left empty, it goes again.
new_subtask :: proc(sid: Note_Id, ctx: int) {
	app.fresh, app.fresh_ctx = sid, ctx
	focus_field(id2("sub", int(sid), ctx))
}

// subtask_row is a subtask with its box and an editable title; Enter makes
// the next one, Backspace in an empty one removes it, and one left empty
// goes once the caret leaves it.
subtask_row :: proc(sid: Note_Id, ctx: int) {
	s := note(sid)
	fid := id2("sub", int(sid), ctx)
	if sid == app.fresh && s.title == "" && !focused(id2("sub", int(sid), app.fresh_ctx)) {
		app.fresh = 0
		drop_note(sid)
		return
	}
	outline := ol.on && ctx == int(db.today)
	f: Ed
	if dui.box(ui, row_box(fid, {4, 5, 4, 5}, u64(sid))) {
		if dui.box(ui, {height = dui.fixed(21), justify = .Center}) {
			done := s.done
			if checkbox(done) do set_done(sid, !done)
		}
		dui.gap(ui, 14)
		f = edit_field(
			fid,
			s.title,
			{
				size = 14,
				color = s.done ? MUTED : TEXT,
				lh = 1.5,
				placeholder = "Subtask",
				rich = .Line,
				nav = outline,
				strike = s.done,
			},
		)
		if f.link != "" do follow_link(f.link)
		if f.changed do set_text(&s.title, f.text)
	}
	row := ui.last_id
	note_menu(sid)
	if outline {
		outline_row(fid, .Sub, row, sid)
		sub_keys(sid, fid, f, ctx)
		return
	}
	if f.submitted do new_subtask(insert_after(sid, .Task), ctx)
	if f.backspace_empty {
		sibs := children(s.parent, .Task)
		for c, i in sibs do if c == sid && i > 0 do focus_field(id2("sub", int(sibs[i - 1]), ctx))
		drop_note(sid)
	}
}

// note_look is how lines written under a task read.
note_look :: proc() -> Ed_Look {
	return {size = 14, color = with_alpha(TEXT, 0.8), lh = 1.6, rich = .Line, placeholder = "Line"}
}

@(private = "file")
note_line :: proc(li: int) {
	l := &db.logs[li]
	fid := id("note-line", li)
	look := note_look()
	look.nav = ol.on
	f: Ed
	if dui.box(ui, row_box(fid, {6, 3, 6, 3}, u64(li))) {
		f = edit_field(fid, l.text, look)
	}
	row := ui.last_id
	line_menu(li)
	log_edited(li, f, ol.on)
	if ol.on {
		outline_row(fid, .Note, row, 0, li)
		note_keys(li, fid, f)
	}
}

// log_line is a line written on the day itself.
@(private = "file")
log_line :: proc(li: int) {
	l := &db.logs[li]
	look := note_look()
	look.color = with_alpha(TEXT, 0.88)
	look.size = 14.5
	look.placeholder = "Write something"
	look.nav = ol.on
	fid := id("day-line", li)
	f: Ed
	if dui.box(ui, row_box(fid, {8, 6, 6, 6}, u64(li))) {
		f = edit_field(fid, l.text, look)
	}
	row := ui.last_id
	line_menu(li)
	log_edited(li, f, ol.on)
	if ol.on {
		outline_row(fid, .Day, row, 0, li)
		day_keys(li, fid, f)
	}
}

log_edited :: proc(li: int, f: Ed, outline := false) {
	l := &db.logs[li]
	if f.link != "" do follow_link(f.link)
	if f.changed do set_text(&l.text, f.text)
	if f.submitted && !outline do blur_field()
	if !focused(f.id) && strings.trim_space(l.text) == "" {
		l.deleted = true
		touch()
	}
}

// The composer adds to the day: a line, or "[ ] title" for a new task.
// [[ completes a link to a note anywhere in the line, as in a page.

@(private = "file")
composer :: proc() {
	fid := id("composer")
	look := note_look()
	look.size = 14.5
	look.color = TEXT
	look.placeholder = "Write a line. [ ] makes a task, [[ links a note"
	look.nav = true
	if dui.box(ui, {width = dui.grow(), padding = {8, 10, 6, 7}}) {
		f := edit_field(fid, app.composer, look)
		if f.changed do set_ui(&app.composer, f.text)
		outline_row(fid, .End, 0)
		if f.up || f.backspace_start || f.backspace_empty {
			ol.from, ol.dir = fid, f.up ? -1 : 0
			ol.at = caret_of(fid)
		}
		if f.submitted do composer_submit()
	}
}

@(private = "file")
composer_submit :: proc() {
	s := strings.trim_space(app.composer)
	switch {
	case strings.has_prefix(s, "[ ]") || strings.has_prefix(s, "[]"):
		title := strings.trim_space(s[strings.index_byte(s, ']') + 1:])
		if title != "" do put_on_today(new_note(.Task, 0, title))
	case s != "":
		add_log(0, s)
	}
	set_ui(&app.composer, "")
	edit_set(id("composer"), "")
}

// Earlier days.

@(private = "file")
earlier_days :: proc() {
	seen := make(map[Day]bool, 16, context.temp_allocator)
	for n, i in db.notes do if i > 0 && !n.deleted && n.kind == .Task && n.done && n.done_on < db.today && n.done_on != 0 do seen[n.done_on] = true
	for l in db.logs do if !l.deleted && l.day < db.today do seen[l.day] = true
	days := make([dynamic]Day, 0, len(seen), context.temp_allocator)
	for d in seen do append(&days, d)
	if len(days) == 0 do return
	slice.sort_by(days[:], proc(a, b: Day) -> bool {return a > b})

	limit := 5 + app.older * 7
	dui.gap(ui, 76)
	section_label("History")
	dui.gap(ui, 10)
	for d, i in days {
		if i >= limit do break
		day_group(d)
		dui.gap(ui, 2)
	}
	if len(days) <= limit do return
	if dui.box(
		ui,
		{padding = {6, 8, 6, 0}, clickable = true, cursor = .Pointer, role = .Button, label = "Show older days"},
	) {
		txt("Show older days", 12.5, dui.here(ui).hovered ? TEXT : MUTED, lh = 1.45)
	}
	if dui.interact(ui, ui.last_id).clicked do app.older += 1
}

@(private = "file")
day_group :: proc(d: Day) {
	dui.scope(ui, int(d))
	open := app.day_open[d]
	if dui.row(
		ui,
		{
			width = dui.grow(),
			height = dui.fixed(36),
			padding = {6, 0, 6, 0},
			gap = 10,
			align = .Center,
			clickable = true,
			cursor = .Pointer,
			role = .Button,
			label = day_label(d),
		},
	) {
		icon(open ? .Chevron_Down : .Chevron_Right, 14, MUTED, 2)
		txt(day_label(d), 14, TEXT, .Semibold)
		txt(day_summary(d), 12.5, FAINT)
	}
	if dui.interact(ui, ui.last_id).clicked do app.day_open[d] = !open
	if !open do return

	// In the order the day was written, as it was on Today.
	blocks := make([dynamic]Block, context.temp_allocator)
	for t in day_tasks(d) do append(&blocks, Block{task = t, order = note(t).today_at})
	for l, i in db.logs do if !l.deleted && l.note == 0 && l.day == d do append(&blocks, Block{log = i, order = l.order})
	slice.stable_sort_by(blocks[:], proc(a, b: Block) -> bool {return a.order < b.order})
	if dui.column(ui, {width = dui.grow(), padding = {18, 0, 0, 8}}) {
		for b in blocks {
			if b.task != 0 do today_task(b.task, d)
			else do log_line(b.log)
		}
	}
}

top_task :: proc(nid: Note_Id) -> Note_Id {
	t := nid
	for is_subtask(t) do t = note(t).parent
	return t
}

// day_tasks are the tasks something happened to on d: done, written
// under, or a subtask done. Those carried through the day come first, then
// the ones done, then the rest.
@(private = "file")
day_tasks :: proc(d: Day) -> []Note_Id {
	set := make(map[Note_Id]bool, 8, context.temp_allocator)
	for n, i in db.notes do if i > 0 && !n.deleted && n.kind == .Task && n.done && n.done_on == d do set[top_task(Note_Id(i))] = true
	for l in db.logs do if !l.deleted && l.note != 0 && l.day == d && !note(l.note).deleted do set[top_task(l.note)] = true
	out := make([dynamic]Note_Id, 0, len(set), context.temp_allocator)
	for t in set do if note(t).kind == .Task do append(&out, t)
	context.user_index = int(d)
	slice.sort_by(out[:], proc(a, b: Note_Id) -> bool {
		d := Day(context.user_index)
		rank :: proc(nid: Note_Id, d: Day) -> int {
			n := note(nid)
			if n.done && n.done_on == d do return 1
			if !(n.done && n.done_on < d) && n.since != 0 && n.since < d do return 0
			return 2
		}
		ra, rb := rank(a, d), rank(b, d)
		if ra != rb do return ra < rb
		if note(a).today_at != note(b).today_at do return note(a).today_at < note(b).today_at
		return a < b
	})
	return out[:]
}

@(private = "file")
day_summary :: proc(d: Day) -> string {
	done, subs, lines := 0, 0, 0
	for n, i in db.notes {
		if i == 0 || n.deleted || n.kind != .Task || !n.done || n.done_on != d do continue
		if is_subtask(Note_Id(i)) do subs += 1
		else do done += 1
	}
	for l in db.logs do if !l.deleted && l.day == d do lines += 1
	parts := make([dynamic]string, context.temp_allocator)
	if done > 0 do append(&parts, fmt.tprintf("%d done", done))
	if subs > 0 do append(&parts, fmt.tprintf("%d subtask%s done", subs, subs == 1 ? "" : "s"))
	if lines > 0 do append(&parts, fmt.tprintf("%d line%s", lines, lines == 1 ? "" : "s"))
	return strings.join(parts[:], " · ", context.temp_allocator)
}
