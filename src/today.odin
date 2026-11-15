package systemv2

import "core:fmt"
import "core:math"
import "core:slice"
import "core:strings"

// Today reads like a paper log: the day's tasks and the lines written on it
// in one column, tasks carried over from earlier days until they're done.
// Under it the earlier days, each folded to a line, open on demand.

DAY_COL :: 860

today_screen :: proc(r: Rect) {
	sid := id("main")
	off := scroll_begin(sid, r)
	cw := min(f32(DAY_COL), r.width)
	x := r.x + math.floor((r.width - cw) / 2) + 40
	w := cw - 80
	y := day_head(x, r.y + 34 - off, w)
	y = today_blocks(x, y, w)
	y = earlier_days(x, y, w)
	suggest_draw()
	scroll_end(sid, y + off - r.y + 120)
}

@(private = "file")
day_head :: proc(x, y, w: f32) -> f32 {
	est := style(.Regular, 12.5, MUTED)
	at := text(x, y, "Today", style(.Semibold, 12.5, ACCENT), 1.45) + 8
	at = text(at, y, "·", est, 1.45) + 8
	text(at, y, weekday(db.today), est, 1.45)
	text(x, y + 12.5 * 1.45 + 8, day_long(db.today), style(.Bold, 32, TEXT, -0.64), 1.2)
	h: f32 = 12.5 * 1.45 + 8 + 32 * 1.2

	done, total := 0, 0
	for t in today_tasks() {
		total += 1
		if note(t).done do done += 1
	}
	if total > 0 {
		cy := y + h - 4 - 13 * 1.45 / 2
		tx := x + w - 120
		rrect({tx, cy - 2, 120, 4}, 2, LINE)
		if done > 0 do rrect({tx, cy - 2, math.round(120 * f32(done) / f32(total)), 4}, 2, GREEN)
		label := fmt.tprintf("%d of %d done", done, total)
		st := style(.Regular, 13, MUTED)
		mid_text(tx - 10 - measure(label, st), cy, label, st, 1.45)
	}
	return y + h + 26
}

@(private = "file")
Block :: struct {
	task:  Note_Id,
	log:   int,
	order: f32,
}

@(private = "file")
today_blocks :: proc(x, y0, w: f32) -> f32 {
	blocks := make([dynamic]Block, context.temp_allocator)
	for t in today_tasks() do append(&blocks, Block{task = t, order = note(t).today_at})
	for l, i in db.logs do if !l.deleted && l.note == 0 && l.day == db.today do append(&blocks, Block{log = i, order = l.order})
	slice.stable_sort_by(blocks[:], proc(a, b: Block) -> bool {return a.order < b.order})
	y := y0
	for b in blocks {
		if b.task != 0 do y += today_task(b.task, x, y, w, db.today)
		else do y += log_line(b.log, x, y, w)
	}
	return y + composer(x, y, w)
}

// today_task draws a task as it stood on day: its chip, how many days it's
// been carried, and under it the subtasks and lines of that day.
today_task :: proc(nid: Note_Id, x, y, w: f32, day: Day) -> f32 {
	n := note(nid)
	done := n.done && n.done_on <= day
	cy := y + 4 + 14.5
	st := style(.Medium, 14, done ? MUTED : TEXT)
	st.strike = done
	badge := 0
	if !done && n.since != 0 && n.since < day do badge = int(day - n.since) + 1
	title := fit(n.title == "" ? "Untitled" : n.title, st, w - 45 - (badge > 0 ? 70 : 0))
	chip := Rect{x, y + 4, 33 + measure(title, st) + 12, 29}
	cid := id2("tchip", int(nid), int(day))
	if clicked(cid, chip) do open_peek(nid)
	hv := ui.hot == cid || app.peek == nid
	if !done do rrect(chip, 9, hv ? RAISED : SURFACE)
	else if hv do rrect(chip, 9, SURFACE)
	if checkbox(id2("tcheck", int(nid), int(day)), x + 8, cy, done) do set_done(nid, !done)
	text(x + 33, cy - 10.5, title, st, 1.5)
	if badge > 0 do carried(chip.x + chip.width + 8, cy - 10, badge)

	bh := task_body(nid, x + 31, y + 39, w - 31, day)
	if bh > 0 do return 39 + bh + 8
	return 39
}

@(private = "file")
task_body :: proc(nid: Note_Id, x, y0, w: f32, day: Day) -> f32 {
	y := y0
	subs := children(nid, .Task)
	ctx := int(day)
	if day == db.today {
		// Subtasks done on earlier days fold into one line.
		earlier := make([dynamic]Note_Id, context.temp_allocator)
		for s in subs do if note(s).done && note(s).done_on < day do append(&earlier, s)
		if len(earlier) > 0 {
			open := app.earlier_open[nid]
			same := true
			for s in earlier do if note(s).done_on != note(earlier[0]).done_on do same = false
			label := same ? fmt.tprintf("%d done on %s", len(earlier), weekday(note(earlier[0]).done_on)[:3]) : fmt.tprintf("%d done earlier", len(earlier))
			lst := style(.Regular, 12, MUTED)
			eid := id("earlier-subs", int(nid))
			if clicked(eid, {x, y, 20 + measure(label, lst) + 4, 24}) do app.earlier_open[nid] = !open
			if ui.hot == eid do lst.color = TEXT
			draw_icon(open ? .Chevron_Down : .Chevron_Right, x + 4, y + 6, 12, 12, lst.color, 2)
			mid_text(x + 20, y + 12, label, lst, 1.45)
			y += 24
			if open do for s in earlier do y += subtask_row(s, x, y, w, ctx)
		}
		for s in subs do if !note(s).done || note(s).done_on == day do y += subtask_row(s, x, y, w, ctx)
	} else {
		for s in subs do if note(s).done && note(s).done_on == day do y += subtask_row(s, x, y, w, ctx)
	}
	for l, i in db.logs do if !l.deleted && l.note == nid && l.day == day do y += note_line(i, x, y, w)
	return y - y0
}

// new_subtask focuses a subtask just made; left empty, it goes again.
new_subtask :: proc(sid: Note_Id, ctx: int) {
	app.fresh, app.fresh_ctx = sid, ctx
	focus_later(id2("sub", int(sid), ctx))
}

Date_Shown :: enum u8 {
	None,
	Weekday, // "Fri", in the peek
	Day, // "Fri, Nov 6", on the page
}

// subtask_row is a subtask with its box and an editable title; Enter makes
// the next one, Backspace in an empty one removes it, and one left empty
// goes once the caret leaves it. A done one can show the day it was done.
subtask_row :: proc(sid: Note_Id, x, y, w: f32, ctx: int, date := Date_Shown.None) -> f32 {
	s := note(sid)
	fid := id2("sub", int(sid), ctx)
	if sid == app.fresh && s.title == "" && !focused(id2("sub", int(sid), app.fresh_ctx)) {
		app.fresh = 0
		delete_note(sid)
		return 0
	}
	label := ""
	if s.done && s.done_on != 0 && date != .None {
		label = date == .Weekday ? weekday(s.done_on)[:3] : day_label(s.done_on)
	}
	dst := style(.Regular, 11.5, MUTED)
	dw := label == "" ? 0 : measure(label, dst) + 10
	ds := plain(style(.Regular, 14, s.done ? MUTED : TEXT), 1.5)
	ds.base.strike = s.done
	f := field(fid, x + 30, y + 5, w - 34 - dw, s.title, ds, {placeholder = "Subtask"})
	h := f.height + 10
	if label != "" do mid_text(x + w - 4 - measure(label, dst), y + h / 2, label, dst, 1.45)
	done := s.done
	if checkbox(id2("subcheck", int(sid), ctx), x + 4, y + h / 2, done) do set_done(sid, !done)
	if f.changed do set_text(&s.title, f.text)
	if f.submitted {
		new_subtask(insert_after(sid, .Task), ctx)
	}
	if f.backspace_empty {
		sibs := children(s.parent, .Task)
		for c, i in sibs do if c == sid && i > 0 do focus_later(id2("sub", int(sibs[i - 1]), ctx))
		delete_note(sid)
	}
	return h
}

// note_style is how lines written under a task read: links underlined,
// links to tasks as mention chips.
note_style :: proc() -> Doc_Style {
	return {base = style(.Regular, 14, with_alpha(TEXT, 0.8)), lh = 1.6, rich = true, wrap = true, strong = TEXT, link_color = LINK, chips = true}
}

@(private = "file")
note_line :: proc(li: int, x, y, w: f32) -> f32 {
	l := &db.logs[li]
	if kind, _, name := para_kind(l.text); kind == .Embed {
		draw_embed(name, x, y, w)
		return embed_height(name, w)
	}
	f := field(id("note-line", li), x + 6, y + 3, w - 12, l.text, note_style())
	log_edited(li, f)
	return f.height + 6
}

// log_line is a line written on the day itself, after the time it was.
@(private = "file")
log_line :: proc(li: int, x, y, w: f32) -> f32 {
	l := &db.logs[li]
	tw := text(x + 6, y + 9, clock(l.minute), style(.Mono, 14, MUTED), 1.65) - (x + 6)
	ds := note_style()
	ds.base.color = with_alpha(TEXT, 0.851)
	ds.lh = 1.65
	f := field(id("day-line", li), x + 6 + tw + 8, y + 9, w - 12 - tw - 8, l.text, ds)
	log_edited(li, f)
	return f.height + 18
}

log_edited :: proc(li: int, f: Field) {
	l := &db.logs[li]
	if f.link != "" do follow_link(f.link)
	if f.changed do set_text(&l.text, f.text)
	if f.submitted do blur()
	if !f.focused && strings.trim_space(l.text) == "" {
		l.deleted = true
		touch()
	}
}

// The composer adds to the day: a line, "[ ] title" a new task, "[[" an
// existing task or note, picked from what matches.

@(private = "file")
Suggest :: struct {
	on:    bool,
	x, y:  f32,
	items: [dynamic]Note_Id,
	at:    int,
}

@(private = "file")
sugg: Suggest

@(private = "file")
composer :: proc(x, y, w: f32) -> f32 {
	fid := id("composer")
	ds := Doc_Style{base = style(.Regular, 14, TEXT), lh = 1.6, wrap = true}
	f := field(fid, x + 8, y + 17, w - 16, app.composer, ds, {placeholder = "Write anything. [ ] makes a task, [[ brings in a task or note", place_color = FAINT})
	if f.changed do set_ui(&app.composer, f.text)

	sugg.on = false
	if f.focused && strings.has_prefix(app.composer, "[[") {
		q := strings.trim_space(strings.trim_suffix(app.composer[2:], "]]"))
		clear(&sugg.items)
		matches(q, &sugg.items, 6)
		if len(sugg.items) > 0 {
			sugg.on = true
			sugg.x, sugg.y = x, y + 17 + f.height + 6
			if f.changed do sugg.at = 0
			if key(.Down) do sugg.at = (sugg.at + 1) % len(sugg.items)
			if key(.Up) do sugg.at = (sugg.at + len(sugg.items) - 1) % len(sugg.items)
			sugg.at = clamp(sugg.at, 0, len(sugg.items) - 1)
		}
	}
	if f.submitted do composer_submit(sugg.on ? sugg.items[sugg.at] : 0)
	return 17 + f.height + 7
}

@(private = "file")
composer_submit :: proc(pick: Note_Id) {
	s := strings.trim_space(app.composer)
	switch {
	case pick != 0:
		bring_in(pick)
	case strings.has_prefix(s, "[ ]") || strings.has_prefix(s, "[]"):
		title := strings.trim_space(s[strings.index_byte(s, ']') + 1:])
		if title != "" do put_on_today(new_note(.Task, 0, title))
	case strings.has_prefix(s, "[[") && strings.has_suffix(s, "]]") && find_by_title(s[2:len(s) - 2]) != 0:
		bring_in(find_by_title(s[2:len(s) - 2]))
	case s != "":
		add_log(0, s)
	}
	set_ui(&app.composer, "")
	edit_set(id("composer"), "")
	sugg.on = false
}

// bring_in puts a task on Today, or links a note from a line on it.
@(private = "file")
bring_in :: proc(nid: Note_Id) {
	n := note(nid)
	if n.kind == .Task do put_on_today(nid)
	else do add_log(0, fmt.tprintf("[[%s]]", n.title))
}

// matches finds the tasks and notes whose titles hold q, open tasks first.
matches :: proc(q: string, out: ^[dynamic]Note_Id, limit: int) {
	ql := strings.to_lower(q, context.temp_allocator)
	pass :: proc(ql: string, out: ^[dynamic]Note_Id, limit: int, want: Kind, open: bool) {
		for &n, i in db.notes {
			if len(out) >= limit do return
			if i == 0 || n.deleted || n.kind != want || n.title == "" do continue
			if want == .Task && (n.done != !open || (on_today(&n) && !n.done)) do continue
			if !strings.contains(strings.to_lower(n.title, context.temp_allocator), ql) do continue
			append(out, Note_Id(i))
		}
	}
	pass(ql, out, limit, .Task, true)
	pass(ql, out, limit, .Page, true)
	pass(ql, out, limit, .Task, false)
}

@(private = "file")
suggest_draw :: proc() {
	if !sugg.on do return
	w: f32 = 380
	r := Rect{sugg.x, sugg.y, w, 12 + f32(len(sugg.items)) * 32}
	if contains(r, plat.mouse) && plat.pressed do ed.claimed = true
	shadow(r, 10, {0, 12}, 32, 0, {0, 0, 0, 110})
	rrect(r, 10, CARD)
	stroke(r, 10, 1, LINE)
	for nid, i in sugg.items {
		n := note(nid)
		row := Rect{r.x + 6, r.y + 6 + f32(i) * 32, w - 12, 32}
		rid := id("suggest", int(nid))
		if clicked(rid, row) {
			sugg.at = i
			composer_submit(nid)
			focus(id("composer"))
			return
		}
		if ui.hot == rid do sugg.at = i
		if i == sugg.at do rrect(row, 6, MENU_HOVER)
		cy := row.y + 16
		if n.kind == .Task do checkbox(0, row.x + 10, cy, n.done, .Search)
		else do draw_icon(.Note, row.x + 9, cy - 7.5, 15, 15, MUTED)
		loc := ""
		if n.kind == .Task {
			if _, l := board_of(nid); l != 0 do loc = note(l).title
		} else if n.parent != 0 {
			loc = note(n.parent).title
		}
		wst := style(.Regular, 12, FAINT)
		ww := loc == "" ? 0 : measure(loc, wst)
		mid_text(row.x + 32, cy, fit(n.title, style(.Regular, 13.5, TEXT), row.width - 32 - ww - 22), style(.Regular, 13.5, TEXT))
		if loc != "" do mid_text(row.x + row.width - 10 - ww, cy, loc, wst)
	}
}

// Earlier days.

@(private = "file")
earlier_days :: proc(x, y0, w: f32) -> f32 {
	seen := make(map[Day]bool, 16, context.temp_allocator)
	for n, i in db.notes do if i > 0 && !n.deleted && n.kind == .Task && n.done && n.done_on < db.today && n.done_on != 0 do seen[n.done_on] = true
	for l in db.logs do if !l.deleted && l.day < db.today do seen[l.day] = true
	days := make([dynamic]Day, 0, len(seen), context.temp_allocator)
	for d in seen do append(&days, d)
	if len(days) == 0 do return y0
	slice.sort_by(days[:], proc(a, b: Day) -> bool {return a > b})

	limit := 5 + app.older * 7
	y := y0 + 76
	text(x + 6, y, "EARLIER", style(.Semibold, 11, FAINT, 0.88), 1.45)
	y += 11 * 1.45 + 8 + 2
	for d, i in days {
		if i >= limit do break
		y += day_group(d, x, y, w) + 2
	}
	if len(days) <= limit do return y - 2
	label := "Show older days"
	st := style(.Regular, 12.5, MUTED)
	r := Rect{x, y, measure(label, st) + 12, 8 + 12.5 * 1.45}
	oid := id("older")
	if clicked(oid, r) do app.older += 1
	if ui.hot == oid do st.color = TEXT
	text(x + 6, y + 8, label, st, 1.45)
	return y + r.height
}

@(private = "file")
day_group :: proc(d: Day, x, y, w: f32) -> f32 {
	open := app.day_open[d]
	hid := id("day", int(d))
	if clicked(hid, {x, y, w, 36}) do app.day_open[d] = !open
	cy := y + 18
	draw_icon(open ? .Chevron_Down : .Chevron_Right, x + 6, cy - 7, 14, 14, MUTED, 2)
	at := x + 30
	at += mid_text(at, cy, day_label(d), style(.Semibold, 14, TEXT)) + 10
	mid_text(at, cy, day_summary(d), style(.Regular, 12.5, FAINT))
	if !open do return 36

	by := y + 36
	for t in day_tasks(d) do by += today_task(t, x + 18, by, w - 18, d)
	for l, i in db.logs do if !l.deleted && l.note == 0 && l.day == d do by += log_line(i, x + 18, by, w - 18)
	return by - y + 8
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
	if len(parts) == 0 do append(&parts, fmt.tprintf("%d line%s", lines, lines == 1 ? "" : "s"))
	return strings.join(parts[:], " · ", context.temp_allocator)
}
