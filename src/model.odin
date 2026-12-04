package systemv2

import "core:c/libc"
import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"

// Everything is a note. A page is a note in the tree, a board holds lists, a
// list holds tasks, and a task can hold subtasks. Notes sit in one flat array
// and point at each other by id; id 0 means none, and a deleted note keeps
// its slot. Logs are dated lines, on a task or, with no task, on the day.

Note_Id :: distinct i32
Day :: distinct i32 // days since 1970-01-01

Kind :: enum u8 {
	Page,
	Board,
	List,
	Task,
}

Tint :: enum u8 {
	Violet,
	Amber,
	Green,
	Sky,
	Red,
	Gray,
}

Note :: struct {
	kind:     Kind,
	parent:   Note_Id,
	title:    string,
	body:     string,
	done:     bool,
	done_on:  Day,
	day:      Day, // on Today since this day; it carries over until done
	since:    Day, // the first day it went on Today, for its "day N"
	created:  Day,
	updated:  Day,
	order:    f32, // among its siblings
	today_at: f32, // its place on Today, among the day's log lines
	tint:     Tint,
	shut:     bool, // a note collapsed in the sidebar
	deleted:  bool,
}

Log :: struct {
	note:    Note_Id, // 0: a line on the day itself
	day:     Day,
	minute:  i32, // of the day, for lines on the day
	text:    string,
	order:   f32, // lines on the day share Today's order with its tasks
	deleted: bool,
}

Store :: struct {
	notes:    [dynamic]Note, // index is the id; 0 is unused
	logs:     [dynamic]Log,
	today:    Day,
	dirty:    bool,
	dirty_at: f64,
	gen:      u64, // bumped on every change, so derived lists know to rebuild
}

db: Store

TINTS := [Tint]Color {
	.Violet = {0x8b, 0x7c, 0xf6, 255},
	.Amber  = {0xf5, 0xa5, 0x24, 255},
	.Green  = {0x3e, 0xcf, 0x8e, 255},
	.Sky    = {0x38, 0xbd, 0xf8, 255},
	.Red    = {0xf0, 0x61, 0x6d, 255},
	.Gray   = {0x8b, 0x8e, 0x99, 255},
}

note :: proc(nid: Note_Id) -> ^Note {
	if nid <= 0 || int(nid) >= len(db.notes) do return &db.notes[0]
	return &db.notes[nid]
}

touch :: proc(n: ^Note = nil) {
	if n != nil do n.updated = db.today
	db.dirty = true
	db.dirty_at = ui != nil ? ui.time : 0
	db.gen += 1
}

// Each note's children, sorted, rebuilt only after a change: boards and
// tables ask for them per row, and scanning every note each time is slow.
@(private = "file")
Kids :: struct {
	gen: u64,
	ok:  bool,
	of:  map[Note_Id][dynamic]Note_Id,
}

@(private = "file")
kids: Kids

kids_of :: proc(parent: Note_Id) -> []Note_Id {
	if !kids.ok || kids.gen != db.gen {
		for _, &v in kids.of do clear(&v)
		for n, i in db.notes {
			if i == 0 || n.deleted do continue
			if n.parent not_in kids.of do kids.of[n.parent] = make([dynamic]Note_Id)
			append(&kids.of[n.parent], Note_Id(i))
		}
		for _, &v in kids.of do slice.sort_by(v[:], proc(a, b: Note_Id) -> bool {return note(a).order < note(b).order})
		kids.gen, kids.ok = db.gen, true
	}
	if v, ok := kids.of[parent]; ok do return v[:]
	return nil
}

new_note :: proc(kind: Kind, parent: Note_Id, title: string) -> Note_Id {
	if len(db.notes) == 0 do append(&db.notes, Note{deleted = true})
	nid := Note_Id(len(db.notes))
	order: f32 = 0
	for n in db.notes do if !n.deleted && n.parent == parent && n.kind == kind do order = max(order, n.order)
	append(
		&db.notes,
		Note {
			kind = kind,
			parent = parent,
			title = strings.clone(title),
			created = db.today,
			updated = db.today,
			order = order + 1,
		},
	)
	touch()
	return nid
}

set_text :: proc(s: ^string, v: string) {
	if s^ == v do return
	old := s^
	s^ = strings.clone(v)
	delete(old)
	touch()
}

// delete_note deletes a note and everything inside it. The last delete can
// be undone (undo_delete), since a right click makes deleting easy.
delete_note :: proc(nid: Note_Id) {
	clear(&undo_ids)
	delete_tree(nid, true)
	touch()
}

// drop_note deletes what the editor made and nobody wrote in, such as an
// empty task left behind; it's not worth an undo.
drop_note :: proc(nid: Note_Id) {
	delete_tree(nid, false)
	touch()
}

undo_ids: [dynamic]Note_Id

@(private = "file")
delete_tree :: proc(nid: Note_Id, record: bool) {
	n := note(nid)
	if nid == 0 || n.deleted do return
	n.deleted = true
	if record do append(&undo_ids, nid)
	for i in 1 ..< len(db.notes) do if !db.notes[i].deleted && db.notes[i].parent == nid do delete_tree(Note_Id(i), record)
}

undo_delete :: proc() -> Note_Id {
	if len(undo_ids) == 0 do return 0
	for nid in undo_ids do note(nid).deleted = false
	first := undo_ids[0]
	clear(&undo_ids)
	touch()
	return first
}

children :: proc(parent: Note_Id, kind: Kind) -> []Note_Id {
	out := make([dynamic]Note_Id, context.temp_allocator)
	for k in kids_of(parent) do if note(k).kind == kind do append(&out, k)
	return out[:]
}

of_kind :: proc(kind: Kind) -> []Note_Id {
	out := make([dynamic]Note_Id, context.temp_allocator)
	for n, i in db.notes do if i > 0 && !n.deleted && n.kind == kind do append(&out, Note_Id(i))
	slice.sort_by(out[:], proc(a, b: Note_Id) -> bool {return note(a).order < note(b).order})
	return out[:]
}

// board_of finds the board a task's card is on, and its list.
board_of :: proc(task: Note_Id) -> (board, list: Note_Id) {
	nid := task
	n := note(nid)
	for n.kind == .Task && n.parent != 0 && note(n.parent).kind == .Task {
		nid = n.parent
		n = note(nid)
	}
	if n.kind != .Task do return 0, 0
	l := note(n.parent)
	if l.kind != .List do return 0, 0
	return l.parent, n.parent
}

is_subtask :: proc(nid: Note_Id) -> bool {
	n := note(nid)
	return n.kind == .Task && n.parent != 0 && note(n.parent).kind == .Task
}

subtask_counts :: proc(nid: Note_Id) -> (done, total: int) {
	for s in children(nid, .Task) {
		total += 1
		if note(s).done do done += 1
	}
	return
}

// on_today says whether a task shows on Today: open ones from their day on,
// carried until done, and done ones on the day they were done.
on_today :: proc(n: ^Note) -> bool {
	if n.kind != .Task || n.deleted || n.day == 0 do return false
	if n.done do return n.done_on == db.today
	return n.day <= db.today
}

today_tasks :: proc() -> []Note_Id {
	out := make([dynamic]Note_Id, context.temp_allocator)
	for &n, i in db.notes do if i > 0 && on_today(&n) && !is_subtask(Note_Id(i)) do append(&out, Note_Id(i))
	return out[:]
}

today_count :: proc() -> int {
	c := 0
	for t in today_tasks() do if !note(t).done do c += 1
	return c
}

// set_done ticks or unticks a task. Ticking also ticks its open subtasks;
// unticking leaves them, since some were likely done for real.
set_done :: proc(nid: Note_Id, done: bool) {
	n := note(nid)
	n.done = done
	n.done_on = done ? db.today : 0
	touch(n)
	if done do for s in children(nid, .Task) do if !note(s).done do set_done(s, true)
}

// within says whether nid is ancestor or under it.
within :: proc(nid, ancestor: Note_Id) -> bool {
	for p := nid; p != 0; p = note(p).parent do if p == ancestor do return true
	return false
}

// move_page puts a page under parent, before its index-th other page.
move_page :: proc(nid, parent: Note_Id, index: int) {
	if parent != 0 && within(parent, nid) do return
	others := make([dynamic]Note_Id, context.temp_allocator)
	for o in children(parent, .Page) do if o != nid do append(&others, o)
	n := note(nid)
	n.parent = parent
	n.order = order_before(others[:], index)
	touch(n)
}

// order_before is an order that sorts before the index-th of notes.
order_before :: proc(notes: []Note_Id, index: int) -> f32 {
	switch {
	case len(notes) == 0:
		return 1
	case index <= 0:
		return note(notes[0]).order - 1
	case index >= len(notes):
		return note(notes[len(notes) - 1]).order + 1
	}
	return (note(notes[index - 1]).order + note(notes[index]).order) / 2
}

// put_on_today puts a task on Today, at its end.
put_on_today :: proc(nid: Note_Id) {
	n := note(nid)
	if on_today(n) && !n.done do return
	n.day = db.today
	if n.since == 0 || n.done do n.since = db.today
	n.done = false
	n.today_at = today_end()
	touch(n)
}

take_off_today :: proc(nid: Note_Id) {
	n := note(nid)
	n.day = 0
	n.since = 0
	touch(n)
}

today_end :: proc() -> f32 {
	m: f32 = 0
	for &n in db.notes do if on_today(&n) do m = max(m, n.today_at)
	for l in db.logs do if !l.deleted && l.note == 0 && l.day == db.today do m = max(m, l.order)
	return m + 1
}

add_log :: proc(nid: Note_Id, text: string) -> int {
	t := libc.time(nil)
	tm := libc.localtime(&t)
	minute := i32(tm.tm_hour * 60 + tm.tm_min)
	order := nid == 0 ? today_end() : f32(len(note_lines(nid, db.today)))
	append(&db.logs, Log{note = nid, day = db.today, minute = minute, text = strings.clone(text), order = order})
	if nid != 0 do touch(note(nid))
	else do touch()
	return len(db.logs) - 1
}

logs_of :: proc(nid: Note_Id) -> []int {
	out := make([dynamic]int, context.temp_allocator)
	for l, i in db.logs do if !l.deleted && l.note == nid do append(&out, i)
	slice.sort_by(out[:], proc(a, b: int) -> bool {
		la, lb := db.logs[a], db.logs[b]
		if la.day != lb.day do return la.day > lb.day
		if la.order != lb.order do return la.order < lb.order
		return a < b
	})
	return out[:]
}

find_by_title :: proc(title: string) -> Note_Id {
	for n, i in db.notes do if i > 0 && !n.deleted && strings.equal_fold(n.title, title) do return Note_Id(i)
	return 0
}

// backlinks finds the notes and days whose text links to nid.
Backlink :: struct {
	from:    Note_Id,
	day:     Day, // for a link from a day's log line
	excerpt: string,
}

backlinks :: proc(nid: Note_Id) -> []Backlink {
	out := make([dynamic]Backlink, context.temp_allocator)
	title := note(nid).title
	if title == "" do return out[:]
	needle := fmt.tprintf("[[%s]]", title)

	// Log lines link from their day, one entry a day, newest first. A day
	// says which tasks touched this note, or else its own line.
	days := make([dynamic]Day, context.temp_allocator)
	for l in db.logs {
		if l.deleted || l.note == nid || !strings.contains(l.text, needle) do continue
		if !slice.contains(days[:], l.day) do append(&days, l.day)
	}
	slice.sort_by(days[:], proc(a, b: Day) -> bool {return a > b})
	for d in days {
		tasks := make([dynamic]string, context.temp_allocator)
		line := ""
		for l in db.logs {
			if l.deleted || l.day != d || l.note == nid || !strings.contains(l.text, needle) do continue
			if l.note == 0 {
				if line == "" do line = l.text
				continue
			}
			t := note(l.note)
			append(&tasks, t.done && t.done_on == d ? fmt.tprintf("%s, done", t.title) : t.title)
		}
		ex := len(tasks) > 0 ? strings.join(tasks[:], " · ", context.temp_allocator) : line
		append(&out, Backlink{day = d, excerpt = unmark(ex)})
	}

	for n, i in db.notes {
		if i == 0 || n.deleted || Note_Id(i) == nid do continue
		if at := strings.index(n.body, needle); at >= 0 {
			lo, hi := para_range(n.body, at)
			ex := strip_prefix(n.body[lo:hi])
			if dot := strings.index(ex, ". "); dot >= 0 do ex = ex[:dot]
			append(&out, Backlink{from = Note_Id(i), excerpt = unmark(ex)})
		}
	}
	return out[:]
}

strip_prefix :: proc(s: string) -> string {
	_, pre, _ := para_kind(s)
	if pre >= len(s) do return s
	return s[pre:]
}

// Days.

days_from_civil :: proc(y_, m, d: int) -> Day {
	y := m <= 2 ? y_ - 1 : y_
	era := (y >= 0 ? y : y - 399) / 400
	yoe := y - era * 400
	mp := (m + 9) % 12
	doy := (153 * mp + 2) / 5 + d - 1
	doe := yoe * 365 + yoe / 4 - yoe / 100 + doy
	return Day(era * 146097 + doe - 719468)
}

civil :: proc(day: Day) -> (y, m, d: int) {
	z := int(day) + 719468
	era := (z >= 0 ? z : z - 146096) / 146097
	doe := z - era * 146097
	yoe := (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
	y = yoe + era * 400
	doy := doe - (365 * yoe + yoe / 4 - yoe / 100)
	mp := (5 * doy + 2) / 153
	d = doy - (153 * mp + 2) / 5 + 1
	m = mp < 10 ? mp + 3 : mp - 9
	if m <= 2 do y += 1
	return
}

WEEKDAYS := [7]string{"Thursday", "Friday", "Saturday", "Sunday", "Monday", "Tuesday", "Wednesday"}
MONTHS := [12]string{"Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"}

weekday :: proc(day: Day) -> string {
	return WEEKDAYS[((int(day) % 7) + 7) % 7]
}

// "Nov 7"
day_short :: proc(day: Day) -> string {
	_, m, d := civil(day)
	return fmt.tprintf("%s %d", MONTHS[m - 1], d)
}

// "Sat, Nov 7"
day_label :: proc(day: Day) -> string {
	return fmt.tprintf("%s, %s", weekday(day)[:3], day_short(day))
}

// "Saturday, Nov 7"
day_long :: proc(day: Day) -> string {
	return fmt.tprintf("%s, %s", weekday(day), day_short(day))
}

// The real date, or $SV2_TODAY (2026-11-07), so screenshots stay put.
current_day :: proc() -> Day {
	if s := os.get_env("SV2_TODAY", context.temp_allocator); len(s) == 10 {
		y, _ := strconv.parse_int(s[0:4])
		m, _ := strconv.parse_int(s[5:7])
		d, _ := strconv.parse_int(s[8:10])
		return days_from_civil(y, m, d)
	}
	t := libc.time(nil)
	tm := libc.localtime(&t)
	return days_from_civil(int(tm.tm_year) + 1900, int(tm.tm_mon) + 1, int(tm.tm_mday))
}

clock :: proc(minute: i32) -> string {
	return fmt.tprintf("%02d:%02d", minute / 60, minute % 60)
}

// insert_after makes an empty note of kind right after another, among its
// siblings.
insert_after :: proc(after: Note_Id, kind: Kind) -> Note_Id {
	parent, order := note(after).parent, note(after).order
	next := order + 2
	for c in children(parent, kind) {
		if note(c).order > order {
			next = note(c).order
			break
		}
	}
	nid := new_note(kind, parent, "")
	note(nid).order = (order + next) / 2
	touch()
	return nid
}
