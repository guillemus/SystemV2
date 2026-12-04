package systemv2

import "core:fmt"
import "core:slice"
import "core:strings"
import "libs:dui"

// The search palette, ⌘K from anywhere: tasks, notes and days that hold the
// query, grouped, over a dimmed screen. Enter opens one;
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
	hits:   [dynamic]Hit,
	groups: [Hit_Kind]int, // how many hits each group has
}

@(private = "file")
pal: Palette

open_search :: proc() {
	app.search = true
	app.search_at = 0
	focus_field(id("search-query"), all = true)
}

close_search :: proc() {
	app.search = false
	if focused(id("search-query")) do blur_field()
}

search_palette :: proc() {
	t := dui.tween(ui, f32(app.search ? 1 : 0), {duration = 0.12})
	if t <= 0.001 && !app.search do return

	find_hits(app.query, app.scope)
	n := len(pal.hits)
	if n > 0 do app.search_at = clamp(app.search_at, 0, n - 1)

	// The keys a list takes go to it before the query field sees them.
	if app.search {
		if dui.key_pressed(ui, .Tab) do app.scope = Search_Scope((int(app.scope) + 1) % len(Search_Scope))
		if dui.key_pressed(ui, .Tab, {.Shift}) do app.scope = Search_Scope((int(app.scope) + len(Search_Scope) - 1) % len(Search_Scope))
		if n > 0 {
			if dui.key_pressed(ui, .Down) || dui.key_pressed(ui, .N, {.Ctrl}) do app.search_at = (app.search_at + 1) % n
			if dui.key_pressed(ui, .Up) || dui.key_pressed(ui, .P, {.Ctrl}) do app.search_at = (app.search_at + n - 1) % n
		}
	}

	// The scrim takes every press around the palette, and closes it.
	scrim := dui.Box {
		width     = dui.grow(),
		height    = dui.grow(),
		fill      = {0, 0, 0, u8(115 * t)},
		align     = .Center,
		padding   = {SIDEBAR - 1, 8, SIDEBAR, 0},
		clickable = true,
		label     = "Close search",
	}
	dui.layer_begin(
		ui,
		id("search"),
		{anchor = {mode = .Fill}, modal = app.search, closing = !app.search, box = scrim},
	)
	defer dui.layer_end(ui)
	if dui.interact(ui, id("search")).clicked do close_search()
	panel := dui.Box {
		width = dui.fixed(PALETTE_W),
		radius = 12,
		fill = CARD,
		border = LINE,
		border_width = 1,
		shadow = {color = {0, 0, 0, 153}, offset = {0, 24}, blur = 60},
		translate = {0, -(1 - t) * 6},
		opacity = t,
		block_pointer = true,
		role = .Dialog,
		label = "Search",
	}
	if dui.box(ui, panel) do palette_body(n)
}

@(private = "file")
palette_body :: proc(n: int) {
	// The query, and the scope at its right.
	if dui.row(ui, {width = dui.grow(), height = dui.fixed(46), padding = {15, 0, 12, 0}, gap = 10, align = .Center}) {
		icon(.Search, 15, MUTED)
		f := edit_field(
			id("search-query"),
			app.query,
			{size = 15, color = TEXT, w = .Medium, lh = 1.45, placeholder = "Search notes, tasks and days"},
		)
		if f.changed {
			set_ui(&app.query, f.text)
			app.search_at = 0
		}
		if f.cancelled {
			close_search()
		} else if (f.submitted || f.cmd_enter) && n > 0 {
			open_hit(pal.hits[app.search_at], f.cmd_enter)
		}
		scopes := [Search_Scope]string {
			.All   = "All",
			.Tasks = "Tasks",
			.Notes = "Notes",
			.Days  = "Days",
		}
		for label, sc in scopes {
			on := sc == app.scope
			if dui.box(
				ui,
				{
					height = dui.fixed(25.4),
					padding = {9, 0, 9, 0},
					align = .Center,
					justify = .Center,
					radius = 6,
					fill = on ? RAISED : {},
					clickable = true,
					cursor = .Pointer,
					role = .Tab,
					label = label,
					key = u64(sc),
				},
			) {
				txt(label, 12, on || dui.here(ui).hovered ? TEXT : MUTED, on ? .Medium : .Regular, 1.45)
			}
			if dui.interact(ui, ui.last_id).clicked {
				app.scope = sc
				app.search_at = 0
			}
		}
	}
	dui.leaf(ui, {width = dui.grow(), height = dui.fixed(1), fill = LINE})

	// The hits, by group.
	if dui.column(ui, {width = dui.grow(), padding = {7, 6, 7, 6}}) {
		if n == 0 {
			msg := app.query == "" ? "Nothing here yet" : fmt.tprintf("Nothing holds “%s”", app.query)
			if dui.box(ui, {height = dui.fixed(44), padding = {10, 0, 0, 0}, justify = .Center}) do txt(msg, 13, MUTED, lh = 1.45)
		}
		at := 0
		first := true
		for k in Hit_Kind {
			if pal.groups[k] == 0 do continue
			dui.gap(ui, first ? 8 : 12)
			first = false
			if dui.box(ui, {padding = {8, 0, 0, 4}}) do txt(group_label(k), 11, FAINT, .Semibold, 1.45)
			for _ in 0 ..< pal.groups[k] {
				h := pal.hits[at]
				active := at == app.search_at
				if dui.row(
					ui,
					{
						width = dui.grow(),
						height = dui.fixed(ROW_H),
						padding = {10, 0, 10, 0},
						gap = 10,
						align = .Center,
						radius = 8,
						fill = active ? RAISED : {},
						clickable = true,
						cursor = .Pointer,
						role = .Option,
						label = h.title,
						key = u64(at),
					},
				) {
					hit_row(h, active)
				}
				res := dui.interact(ui, ui.last_id)
				if res.hovered && dui.pointer_moved(ui) do app.search_at = at
				if res.clicked do open_hit(h, .Cmd in ui.mods)
				at += 1
			}
		}
	}

	// What the keys do.
	dui.leaf(ui, {width = dui.grow(), height = dui.fixed(1), fill = LINE})
	if dui.row(ui, {width = dui.grow(), padding = {14, 10, 14, 10}, gap = 14}) {
		for hint in ([]string{"Up / down to move", "Enter to open", "Cmd+Enter adds to today", "Esc to close"}) do txt(hint, 12, MUTED, lh = 1.45)
	}
}

@(private = "file")
ROW_H :: 12 + 13 * 1.45 + 11.5 * 1.45

@(private = "file")
group_label :: proc(k: Hit_Kind) -> string {
	if app.query == "" {
		switch k {
		case .Task:
			return "ON TODAY"
		case .Note:
			return "RECENT"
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
hit_row :: proc(h: Hit, active: bool) {
	switch h.kind {
	case .Task:
		checkbox(note(h.nid).done, .Search, false)
	case .Note:
		icon(note(h.nid).kind == .Board ? .Board : .Note_Lines, 14, MUTED)
	case .Day:
		icon(.Sun, 14, MUTED)
	}
	if dui.column(ui, {width = dui.grow()}) {
		// In the active row, the part that matches stands out.
		q := strings.trim_space(app.query)
		lo := q == "" || !active ? -1 : index_fold(h.title, q)
		base := ts(13, TEXT, .Regular, 1.45)
		if lo >= 0 {
			hi := ts(13, LINK, .Semibold, 1.45)
			spans := []dui.Span {
				{text = h.title[:lo], style = base},
				{text = h.title[lo:lo + len(q)], style = hi},
				{text = h.title[lo + len(q):], style = base},
			}
			dui.rich_text(
				ui,
				spans,
				{size = 13, line_height = 13 * 1.45, nowrap = true, ellipsis = true, width = dui.grow()},
			)
		} else {
			txt(h.title, 13, TEXT, lh = 1.45, width = dui.grow())
		}
		txt(h.meta, 11.5, MUTED, lh = 1.45, width = dui.grow())
	}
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
			open_note(h.nid)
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
	limit :=
		scope == .All ? [Hit_Kind]int{.Task = 5, .Note = 4, .Day = 3} : [Hit_Kind]int{.Task = 12, .Note = 12, .Day = 12}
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
	case b == 0 && !n.done:
		append(&parts, "No list")
	}
	if n.done && n.done_on != 0 do append(&parts, fmt.tprintf("done %s", day_label(n.done_on)))
	if why != "" {
		append(&parts, why)
	} else {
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
			if n.updated < db.today - 7 do continue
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
		add_hit(
			{
				kind = .Note,
				nid = r.nid,
				title = title_of(r.nid),
				meta = strings.join(parts[:], " · ", context.temp_allocator),
			},
		)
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
path_of :: proc(nid: Note_Id) -> string {
	names := make([dynamic]string, context.temp_allocator)
	p := note(nid).parent
	for p != 0 && note(p).kind == .Page {
		inject_at(&names, 0, note(p).title)
		p = note(p).parent
	}
	return strings.join(names[:], " / ", context.temp_allocator)
}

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
