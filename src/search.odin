package systemv2

import "core:fmt"
import "core:slice"
import "core:strings"

// The search palette, ⌘K from anywhere: tasks, notes and days that hold the
// query, grouped, over a dimmed screen. Enter opens one, a task in the peek;
// ⌘Enter puts a task on Today.

PALETTE_W :: 680

Hit_Kind :: enum u8 {
	Task,
	Note,
	Day,
}

Hit :: struct {
	kind:  Hit_Kind,
	nid:   Note_Id,
	day:   Day,
	title: string,
	meta:  string,
}

@(private = "file")
Palette :: struct {
	hits:       [dynamic]Hit,
	groups:     [Hit_Kind]int, // how many hits each group has
	last_mouse: Vec2,
}

@(private = "file")
pal: Palette

open_search :: proc() {
	app.search = true
	app.search_at = 0
	focus_later(id("search-query"), true)
}

close_search :: proc() {
	app.search = false
	if focused(id("search-query")) do blur()
}

search_palette :: proc() {
	target: f32 = app.search ? 1 : 0
	if script_running() do app.search_t = target
	ease(&app.search_t, target, 26)
	if app.search_t <= 0 do return
	t := app.search_t

	// The scrim takes every press around the palette, and closes it.
	scrim := Rect{0, 0, plat.w, plat.h}
	fill(scrim, {0, 0, 0, u8(115 * t)})
	sid := id("search-scrim")
	if clicked(sid, scrim, .Default) do close_search()
	block(scrim)

	area := plat.w - 251 - 252
	px := f32(int(251 + area / 2 - PALETTE_W / 2 + 0.5))
	py: f32 = 8 - (1 - t) * 6
	saved := batch.alpha
	batch.alpha = t
	defer batch.alpha = saved

	find_hits(app.query, app.scope)
	n := len(pal.hits)
	if n > 0 do app.search_at = clamp(app.search_at, 0, n - 1)

	// Heights first: the box is drawn under its contents.
	h: f32 = 2 + 46 + 6 + 6 + 38.4
	for k in Hit_Kind do if pal.groups[k] > 0 do h += group_head_h(k) + f32(pal.groups[k]) * ROW_H
	if n == 0 do h += 44
	box := Rect{px, py, PALETTE_W, h}
	shadow(box, 12, {0, 24}, 60, 0, {0, 0, 0, 153})
	rrect(box, 12, CARD)
	stroke(box, 12, 1, LINE)
	if plat.pressed && contains(box, plat.mouse) do ed.claimed = true
	block(box)

	// The query, and the scope at its right.
	cy := py + 1 + 22.5
	draw_icon(.Search, px + 15, cy - 7.5, 15, 15, MUTED)
	sx := px + 1 + 678 - 12
	scopes := [Search_Scope]string{.All = "All", .Tasks = "Tasks", .Notes = "Notes", .Days = "Days"}
	#reverse for label, sc in scopes {
		on := sc == app.scope
		st := on ? style(.Medium, 12, TEXT) : style(.Regular, 12, MUTED)
		w := measure(label, st) + 18
		sx -= w
		r := Rect{sx, cy - 12.7, w, 25.4}
		cid := id("scope", int(sc))
		if clicked(cid, r) {
			app.scope = sc
			app.search_at = 0
			ed.claimed = true
		}
		if on do rrect(r, 6, RAISED)
		else if ui.hot == cid do st.color = TEXT
		mid_text(sx + 9, cy, label, st, 1.45)
		sx -= 2
	}
	qid := id("search-query")
	qx := px + 40
	qs := plain(style(.Medium, 15, TEXT), 1.45)
	f := field(qid, qx, cy - 15 * 1.45 / 2, sx - 10 - qx, app.query, qs, {placeholder = "Search notes, tasks and days", place_color = FAINT})
	if f.changed {
		set_ui(&app.query, f.text)
		app.search_at = 0
	}
	fill({px + 1, py + 1 + 45, PALETTE_W - 2, 1}, LINE)

	if key(.Tab) do app.scope = Search_Scope((int(app.scope) + 1) % len(Search_Scope))
	if key(.Tab, {.Shift}) do app.scope = Search_Scope((int(app.scope) + len(Search_Scope) - 1) % len(Search_Scope))
	if n > 0 {
		if key(.Down) || key(.N, {.Ctrl}) do app.search_at = (app.search_at + 1) % n
		if key(.Up) || key(.P, {.Ctrl}) do app.search_at = (app.search_at + n - 1) % n
	}
	if f.cancelled {
		close_search()
		return
	}
	if f.submitted && n > 0 {
		open_hit(pal.hits[app.search_at], key(.Enter, {.Cmd}))
		return
	}

	// The hits, by group.
	mouse_moved := plat.mouse != pal.last_mouse
	pal.last_mouse = plat.mouse
	y := py + 1 + 46 + 6
	x := px + 7
	if n == 0 {
		st := style(.Regular, 13, MUTED)
		msg := app.query == "" ? "Nothing here yet" : fmt.tprintf("Nothing holds “%s”", app.query)
		mid_text(x + 10, y + 22, msg, st, 1.45)
		y += 44
	}
	at := 0
	for k in Hit_Kind {
		if pal.groups[k] == 0 do continue
		gh := group_head_h(k)
		text(x + 8, y + gh - 4 - 15.95, group_label(k), style(.Semibold, 11, FAINT, 0.88), 1.45)
		y += gh
		for _ in 0 ..< pal.groups[k] {
			r := Rect{x, y, 666, ROW_H}
			rid := id("hit", at)
			if clicked(rid, r) {
				open_hit(pal.hits[at], .Cmd in plat.mods)
				return
			}
			if ui.hot == rid && mouse_moved do app.search_at = at
			hit_row(pal.hits[at], r, at == app.search_at)
			y += ROW_H
			at += 1
		}
	}
	y += 6

	// What the keys do.
	fill({px + 1, y, PALETTE_W - 2, 1}, LINE)
	hx := px + 1 + 14
	hst := style(.Regular, 12, MUTED)
	for hint in ([]string{"Up / down to move", "Enter to open", "Cmd+Enter adds to today", "Esc to close"}) {
		hx += mid_text(hx, y + 1 + 10 + 8.7, hint, hst, 1.45) + 14
	}
}

@(private = "file")
ROW_H :: 12 + 13 * 1.45 + 11.5 * 1.45

@(private = "file")
group_head_h :: proc(k: Hit_Kind) -> f32 {
	first := true
	for g in Hit_Kind {
		if g == k do break
		if pal.groups[g] > 0 do first = false
	}
	return (first ? 8 : 12) + 11 * 1.45 + 4
}

@(private = "file")
group_label :: proc(k: Hit_Kind) -> string {
	if app.query == "" {
		switch k {
		case .Task:
			return "ON TODAY"
		case .Note:
			return "FAVORITES"
		case .Day:
			return "DAYS"
		}
	}
	switch k {
	case .Task:
		return "TASKS"
	case .Note:
		return "NOTES"
	case .Day:
		return "DAYS"
	}
	return ""
}

@(private = "file")
hit_row :: proc(h: Hit, r: Rect, active: bool) {
	if active do rrect(r, 8, RAISED)
	cy := r.y + r.height / 2
	lx := r.x + 10
	switch h.kind {
	case .Task:
		checkbox(0, lx + 0.5, cy, note(h.nid).done, .Search)
	case .Note:
		draw_icon(note(h.nid).kind == .Board ? .Board : .Note_Lines, lx, cy - 7, 14, 14, MUTED)
	case .Day:
		draw_icon(.Sun, lx, cy - 7, 14, 14, MUTED)
	}

	// The first tag at the right.
	right := r.x + r.width - 10
	if h.nid != 0 {
		tags := note(h.nid).tags
		if tags.n > 0 && int(tags.ids[0]) < len(db.tags) {
			tg := db.tags[tags.ids[0]]
			st := style(.Regular, 12, MUTED)
			right -= measure(tg.name, st)
			mid_text(right, cy, tg.name, st, 1.45)
			right -= 6 + 6
			circle({right + 3, cy}, 3, TINTS[tg.tint])
			right -= 10
		}
	}

	tx := lx + 14 + 10
	tw := right - tx
	tst := style(.Regular, 13, TEXT)
	title := fit(h.title, tst, tw)
	ty := r.y + 6
	// In the active row, the part that matches stands out.
	q := strings.trim_space(app.query)
	lo := q == "" || !active ? -1 : index_fold(title, q)
	if lo >= 0 {
		hst := style(.Semibold, 13, LINK)
		ax := text(tx, ty, title[:lo], tst, 1.45)
		ax = text(ax, ty, title[lo:lo + len(q)], hst, 1.45)
		text(ax, ty, title[lo + len(q):], tst, 1.45)
	} else {
		text(tx, ty, title, tst, 1.45)
	}
	mst := style(.Regular, 11.5, MUTED)
	text(tx, ty + 13 * 1.45, fit(h.meta, mst, tw), mst, 1.45)
}

@(private = "file")
open_hit :: proc(h: Hit, to_today: bool) {
	close_search()
	switch h.kind {
	case .Task:
		if to_today {
			put_on_today(h.nid)
			toast(fmt.tprintf("On Today: %s", note(h.nid).title))
		} else {
			open_peek(h.nid)
		}
	case .Note:
		if note(h.nid).kind == .Board do go_board(h.nid)
		else do open_note(h.nid)
	case .Day:
		go_today()
		if h.day != db.today do app.day_open[h.day] = true
	}
}

// index_fold finds q in s, ignoring case.
index_fold :: proc(s, q: string) -> int {
	if len(q) == 0 || len(q) > len(s) do return -1
	for i in 0 ..= len(s) - len(q) {
		if strings.equal_fold(s[i:i + len(q)], q) do return i
	}
	return -1
}

// Finding.

@(private = "file")
find_hits :: proc(query: string, scope: Search_Scope) {
	clear(&pal.hits)
	pal.groups = {}
	q := strings.trim_space(query)
	limit := scope == .All ? [Hit_Kind]int{.Task = 5, .Note = 4, .Day = 3} : [Hit_Kind]int{.Task = 12, .Note = 12, .Day = 12}
	if scope == .All || scope == .Tasks do find_tasks(q, limit[.Task])
	if scope == .All || scope == .Notes do find_notes(q, limit[.Note])
	if scope == .All || scope == .Days do find_days(q, limit[.Day])
}

@(private = "file")
add_hit :: proc(h: Hit) {
	append(&pal.hits, h)
	pal.groups[h.kind] += 1
}

@(private = "file")
Ranked :: struct {
	nid:   Note_Id,
	rank:  int,
	order: f32,
	why:   string, // what matched, when it isn't the title
}

@(private = "file")
find_tasks :: proc(q: string, limit: int) {
	found := make([dynamic]Ranked, context.temp_allocator)
	for &n, i in db.notes {
		nid := Note_Id(i)
		// Subtasks show through their task, which lists them when one matches.
		if i == 0 || n.deleted || n.kind != .Task || is_subtask(nid) do continue
		in_title := q == "" || index_fold(n.title, q) >= 0
		why := ""
		if q == "" {
			if !on_today(&n) || n.done do continue
		} else if !in_title {
			why = task_match(nid, q)
			if why == "" do continue
		}
		rank := 0
		if n.done do rank += 4
		if !on_today(&n) do rank += 2
		if !in_title do rank += 1
		append(&found, Ranked{nid, rank, n.today_at + n.order, why})
	}
	slice.sort_by(found[:], proc(a, b: Ranked) -> bool {
		if a.rank != b.rank do return a.rank < b.rank
		return a.order < b.order
	})
	for r in found[:min(len(found), limit)] {
		add_hit({kind = .Task, nid = r.nid, title = title_of(r.nid), meta = task_meta(r.nid, r.why)})
	}
}

// task_match says what of a task, besides its title, holds q: its subtasks,
// its body or its log.
@(private = "file")
task_match :: proc(nid: Note_Id, q: string) -> string {
	subs := children(nid, .Task)
	for s in subs {
		if index_fold(note(s).title, q) < 0 do continue
		names := make([dynamic]string, context.temp_allocator)
		for k in subs do append(&names, note(k).title)
		return strings.join(names[:], ", ", context.temp_allocator)
	}
	if line := line_with(note(nid).body, q); line != "" do return line
	for li in logs_of(nid) {
		if index_fold(db.logs[li].text, q) >= 0 do return plain_text(db.logs[li].text)
	}
	return ""
}

@(private = "file")
task_meta :: proc(nid: Note_Id, why: string) -> string {
	n := note(nid)
	parts := make([dynamic]string, context.temp_allocator)
	b, l := board_of(nid)
	switch {
	case on_today(n) && !n.done:
		append(&parts, "Today")
	case is_subtask(nid):
		append(&parts, fmt.tprintf("in %s", note(n.parent).title))
	case b != 0:
		append(&parts, note(b).title, note(l).title)
	case:
		append(&parts, "Backlog")
	}
	if n.done && n.done_on != 0 do append(&parts, fmt.tprintf("done %s", day_label(n.done_on)))
	if why != "" {
		append(&parts, why)
	} else {
		if on_today(n) && !n.done && n.since != 0 && n.since < db.today {
			append(&parts, fmt.tprintf("carried %d days", int(db.today - n.since) + 1))
		}
		if d, t := subtask_counts(nid); t > 0 do append(&parts, fmt.tprintf("%d of %d subtasks", d, t))
	}
	return strings.join(parts[:], " · ", context.temp_allocator)
}

@(private = "file")
find_notes :: proc(q: string, limit: int) {
	found := make([dynamic]Ranked, context.temp_allocator)
	for &n, i in db.notes {
		if i == 0 || n.deleted || (n.kind != .Page && n.kind != .Board) do continue
		why := ""
		rank := 0
		if q == "" {
			if !n.favorite do continue
		} else if index_fold(n.title, q) < 0 {
			why = line_with(n.body, q)
			if why == "" do continue
			rank = 1
		}
		append(&found, Ranked{Note_Id(i), rank, n.order, why})
	}
	slice.stable_sort_by(found[:], proc(a, b: Ranked) -> bool {return a.rank < b.rank})
	for r in found[:min(len(found), limit)] {
		n := note(r.nid)
		parts := make([dynamic]string, context.temp_allocator)
		if path := path_of(r.nid); path != "" do append(&parts, path)
		switch {
		case r.why != "":
			append(&parts, r.why)
		case n.kind == .Board:
			append(&parts, fmt.tprintf("Board · %d lists", len(children(r.nid, .List))))
		case:
			if ex := first_sentence(n.body); ex != "" do append(&parts, ex)
		}
		add_hit({kind = .Note, nid = r.nid, title = title_of(r.nid), meta = strings.join(parts[:], " · ", context.temp_allocator)})
	}
}

@(private = "file")
find_days :: proc(q: string, limit: int) {
	if q == "" do return
	idx := make([dynamic]int, context.temp_allocator)
	for l, i in db.logs do if !l.deleted && index_fold(l.text, q) >= 0 do append(&idx, i)
	slice.sort_by(idx[:], proc(a, b: int) -> bool {
		if db.logs[a].day != db.logs[b].day do return db.logs[a].day > db.logs[b].day
		return a > b
	})
	for li in idx[:min(len(idx), limit)] {
		l := db.logs[li]
		title := day_label(l.day)
		if l.day == db.today do title = fmt.tprintf("%s · Today", title)
		meta := plain_text(l.text)
		if l.note != 0 do meta = fmt.tprintf("%s: %s", note(l.note).title, meta)
		add_hit({kind = .Day, day = l.day, title = title, meta = meta})
	}
}

@(private = "file")
title_of :: proc(nid: Note_Id) -> string {
	t := note(nid).title
	return t == "" ? "Untitled" : t
}

// path_of is where a note sits in the tree: its parents' titles.
@(private = "file")
path_of :: proc(nid: Note_Id) -> string {
	names := make([dynamic]string, context.temp_allocator)
	p := note(nid).parent
	for p != 0 && note(p).kind == .Page {
		inject_at(&names, 0, note(p).title)
		p = note(p).parent
	}
	return strings.join(names[:], " / ", context.temp_allocator)
}

@(private = "file")
line_with :: proc(body, q: string) -> string {
	at := index_fold(body, q)
	if at < 0 do return ""
	lo, hi := para_range(body, at)
	return plain_text(strip_prefix(body[lo:hi]))
}

@(private = "file")
first_sentence :: proc(body: string) -> string {
	lo, hi := para_range(body, 0)
	s := plain_text(strip_prefix(body[lo:hi]))
	if dot := strings.index(s, ". "); dot >= 0 do s = s[:dot]
	return s
}

// plain_text takes the marks out of a line, for showing it small.
plain_text :: proc(s: string) -> string {
	out := s
	for m in ([]string{"![[", "**", "[[", "]]", "`"}) {
		out, _ = strings.remove_all(out, m, context.temp_allocator)
	}
	return out
}
