package systemv2

import "core:fmt"

// The frame around every screen: the top bar with search and New, and the
// sidebar with Today, favorites, boards and the tree of notes.

TOP :: 52
SIDEBAR :: 252

top_bar :: proc() {
	w := plat.w
	fill({0, 0, w, TOP}, BG)

	// Brand, after the traffic lights unless full screen hides them.
	fill({250, 0, 1, TOP}, LINE)
	bx: f32 = plat.full || plat.hidden ? 14 : 84
	gradient({bx, 13, 26, 26}, 7, 135, ACCENT, hex(0x4f4596))
	draw_icon(.Logo, bx + 6, 19, 14, 14, BG, 2.5)
	mid_text(bx + 35, 26, "Guillem's notes", style(.Semibold, 13.5, TEXT))

	// Search.
	area := w - 251 - 252
	sw := min(f32(620), area - 32)
	sx := 251 + (area - sw) / 2
	sr := Rect{sx, 9, sw, 34}
	plat.no_drag[0] = sr
	sid := id("top-search")
	if clicked(sid, sr) do open_search()
	rrect(sr, 9, ui.hot == sid ? hex(0x16171c) : SURFACE)
	draw_icon(.Search, sx + 12, 26 - 7.5, 15, 15, MUTED)
	mid_text(sx + 37, 26, "Search notes, tasks and days", style(.Regular, 13, MUTED))
	kw := measure("⌘K", style(.Medium, 11, MUTED)) + 10
	kbd(sx + sw - 10 - kw, 26, "⌘K", MUTED, RAISED)

	// New.
	nst := style(.Semibold, 13, BG)
	kw = measure("N", style(.Medium, 11, BG)) + 12
	bw := 10 + 15 + 6 + measure("New", nst) + 6 + kw + 10
	br := Rect{w - 14 - bw, 11, bw, 30}
	plat.no_drag[1] = br
	nid := id("top-new")
	if clicked(nid, br) do new_page(0)
	rrect(br, 8, ui.hot == nid ? hex(0x9a8df7) : ACCENT)
	draw_icon(.Plus, br.x + 10, 26 - 7.5, 15, 15, BG, 2)
	at := br.x + 31
	at += mid_text(at, 26, "New", nst) + 6
	kbd(at, 26, "N", BG, with_alpha(BG, 0.161), with_alpha(BG, 0.302), 0)
}

// new_page makes a note in parent and opens it, its title ready for typing.
new_page :: proc(parent: Note_Id) {
	nid := new_note(.Page, parent, "")
	if parent != 0 do app.tree_open[parent] = true
	open_note(nid)
	focus_later(id("page-title", int(nid)))
}

Row_Icon :: enum u8 {
	None,
	Board,
	Note,
}

// sidebar_row draws a row of the sidebar and says whether it was clicked;
// toggled says its chevron was.
sidebar_row :: proc(
	rid: Id,
	x, y: f32,
	label: string,
	icon: Row_Icon,
	active: bool,
	depth := 0,
	expandable := false,
	open := false,
	count := -1,
	spacer := false,
) -> (
	click, toggled: bool,
) {
	r := Rect{x, y, 236, 28}
	click = clicked(rid, r)
	h := ui.hot == rid
	if active do rrect(r, 7, RAISED)
	else if h do rrect(r, 7, HOVER)

	// Children step in 16; a leaf below the top has 16 where its chevron
	// would be, at the top the chevron's 14 and the gap.
	at := x + 8 + f32(depth) * 16
	cy := y + 14
	if expandable {
		cr := Rect{at - 4, y + 4, 22, 20}
		cid := rid ~ 0x5bd1e995
		if clicked(cid, cr) {
			toggled = true
			click = false
		}
		draw_icon(open ? .Chevron_Down : .Chevron_Right, at, cy - 6, 14, 12, ui.hot == cid ? MUTED : FAINT, 2)
		at += 21
	} else if spacer {
		at += depth == 0 ? 21 : 16
	}
	switch icon {
	case .Board:
		draw_icon(.Board, at, cy - 7, 14, 14, MUTED)
		at += 21
	case .Note:
		draw_icon(.Note, at, cy - 7, 14, 14, MUTED)
		at += 21
	case .None:
	}
	color := active || h ? TEXT : MUTED
	right := x + 236 - 8
	cw: f32 = 0
	if count >= 0 {
		cs := fmt.tprintf("%d", count)
		cst := style(.Regular, 11.5, FAINT)
		cw = measure(cs, cst)
		mid_text(right - cw, cy, cs, cst)
		cw += 7
	}
	mid_text(at, cy, fit(label == "" ? "Untitled" : label, style(.Regular, 13, color), right - cw - at), style(.Regular, 13, label == "" ? FAINT : color))
	return
}

// section is a sidebar heading: 16 above, 6 below, its label in a 1.45
// line box like the rest of the sidebar's text.
@(private = "file")
section :: proc(x, y: f32, label: string, add_id: Id) -> (h: f32, add: bool) {
	lh: f32 = 11 * 1.45
	text(x + 8, y + 16, upper(label), style(.Semibold, 11, FAINT, 0.88), 1.45)
	if add_id != 0 {
		cy := y + 16 + lh / 2
		r := Rect{x + 236 - 8 - 14 - 4, cy - 11, 22, 22}
		add = clicked(add_id, r)
		if ui.hot == add_id do rrect(r, 5, RAISED)
		draw_icon(.Plus, x + 236 - 8 - 14, cy - 7, 14, 14, ui.hot == add_id ? TEXT : FAINT)
	}
	return 16 + lh + 6, add
}

open_count :: proc(board: Note_Id) -> int {
	c := 0
	for l in children(board, .List) do for t in children(l, .Task) do if !note(t).done do c += 1
	return c
}

sidebar :: proc() {
	h := plat.h - TOP
	fill({0, TOP, SIDEBAR, h}, BG)
	fill({251, TOP, 1, h}, LINE)
	view := Rect{0, TOP, 251, h}
	sid := id("sidebar")
	off := scroll_begin(sid, view)
	x: f32 = 8
	y: f32 = TOP + 10 - off

	// Today.
	{
		r := Rect{x, y, 236, 30}
		tid := id("nav-today")
		if clicked(tid, r) do go_today()
		active := app.screen == .Today
		if active do rrect(r, 7, RAISED)
		else if ui.hot == tid do rrect(r, 7, HOVER)
		draw_icon(.Sun, x + 8, y + 7.5, 15, 15, ACCENT)
		color := active || ui.hot == tid ? TEXT : MUTED
		mid_text(x + 32, y + 15, "Today", style(.Medium, 13, color))
		cs := fmt.tprintf("%d", today_count())
		cst := style(.Medium, 11.5, color)
		mid_text(x + 236 - 8 - measure(cs, cst), y + 15, cs, cst)
		y += 30 + 1
	}

	sh, _ := section(x, y, "Favorites", 0)
	y += sh + 1
	favs := make([dynamic]Note_Id, context.temp_allocator)
	for b in of_kind(.Board) do if note(b).favorite do append(&favs, b)
	for n, i in db.notes do if i > 0 && !n.deleted && n.favorite && n.kind != .Board do append(&favs, Note_Id(i))
	for f in favs {
		n := note(f)
		active := (n.kind == .Board && app.screen == .Board && app.board == f) || (app.screen == .Page && app.page == f)
		if c, _ := sidebar_row(id("fav", int(f)), x, y, n.title, n.kind == .Board ? .Board : .Note, active); c {
			open_note(f)
		}
		y += 28 + 1
	}

	add: bool
	sh, add = section(x, y, "Boards", id("add-board"))
	if add {
		b := new_note(.Board, 0, "")
		go_board(b)
		focus_later(id("board-title", int(b)), true)
	}
	y += sh + 1
	for b in of_kind(.Board) {
		n := note(b)
		active := app.screen == .Board && app.board == b
		if c, _ := sidebar_row(id("board", int(b)), x, y, n.title, .Board, active, count = open_count(b)); c do go_board(b)
		y += 28 + 1
	}

	sh, add = section(x, y, "Notes", id("add-note"))
	if add do new_page(0)
	y += sh + 1
	tree :: proc(parent: Note_Id, depth: int, x: f32, y: ^f32) {
		for p in children(parent, .Page) {
			n := note(p)
			kids := len(children(p, .Page)) > 0
			open := app.tree_open[p]
			active := app.screen == .Page && app.page == p
			c, t := sidebar_row(id("tree", int(p)), x, y^, n.title, .Note, active, depth, kids, open, spacer = !kids)
			if c do open_note(p)
			if t do app.tree_open[p] = !open
			y^ += 28 + 1
			if kids && open do tree(p, depth + 1, x, y)
		}
	}
	tree(0, 0, x, &y)
	y += 14 - 1
	scroll_end(sid, y + off - TOP)
}
