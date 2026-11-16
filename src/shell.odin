package systemv2

import "core:fmt"

// The frame around every screen: the top bar with search and New, and the
// sidebar with Today, the boards and the tree of notes.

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
	if parent != 0 do unshut(parent)
	open_note(nid)
	focus_later(id("page-title", int(nid)))
}

Row_Icon :: enum u8 {
	None,
	Board,
	Note,
	Folder,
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
	nid: Note_Id = 0,
) -> (
	click, toggled: bool,
) {
	r := Rect{x, y, 236, 28}
	renaming := nid != 0 && app.renaming == nid
	click = !renaming && clicked(rid, r)
	if nid != 0 do right_click(rid, r, nid)
	h := ui.hot == rid || (nid != 0 && app.menu.open && app.menu.nid == nid)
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
	case .Folder:
		draw_icon(.Folder, at, cy - 7, 14, 14, MUTED)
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
	if renaming {
		rename_field(nid, at, cy, right - at)
		return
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
		if c := today_count(); c > 0 {
			cs := fmt.tprintf("%d", c)
			cst := style(.Medium, 11.5, color)
			mid_text(x + 236 - 8 - measure(cs, cst), y + 15, cs, cst)
		}
		y += 30 + 1
	}
	y += 8
	sh, add := section(x, y, "Boards", id("add-board"))
	if add {
		b := new_note(.Board, 0, "")
		go_board(b)
		focus_later(id("board-title", int(b)), true)
	}
	y += sh + 1
	for b in of_kind(.Board) {
		n := note(b)
		active := app.screen == .Board && app.board == b
		oc := open_count(b)
		if c, _ := sidebar_row(id("board", int(b)), x, y, n.title, .Board, active, count = oc > 0 ? oc : -1, nid = b); c do go_board(b)
		y += 28 + 1
	}

	sh, add = section(x, y, "Notes", id("add-note"))
	if add do new_page(0)
	y += sh + 1
	td := &app.tree_drag
	if td.page != 0 do td.ok = false
	tree :: proc(parent: Note_Id, depth: int, x: f32, y: ^f32) {
		td := &app.tree_drag
		k := 0 // the row's place among its siblings, the dragged page left out
		for p in children(parent, .Page) {
			n := note(p)
			kids := len(children(p, .Page)) > 0
			open := !n.shut
			active := app.screen == .Page && app.page == p
			rid := id("tree", int(p))
			c, t := sidebar_row(rid, x, y^, n.title, kids ? .Folder : .Note, active, depth, kids, open, spacer = !kids, nid = p)
			if c do open_note(p)
			if t {
				n.shut = open
				touch()
			}
			if is_active(rid) && ui.dragging && td.page == 0 && app.renaming != p do td^ = {page = p}
			if td.page != 0 && td.page != p && !within(p, td.page) {
				tree_target(p, parent, k, depth, kids && open, {x, y^, 236, 29})
			}
			if p != td.page do k += 1
			y^ += 28 + 1
			if kids && open do tree(p, depth + 1, x, y)
		}
	}
	tree(0, 0, x, &y)
	if td.page != 0 {
		// Below the tree, a page goes last at the top level.
		if !td.ok && plat.mouse.x < SIDEBAR && plat.mouse.y >= y {
			td.parent, td.index, td.ok, td.into = 0, 1 << 30, true, false
			td.mark = {x + 8, y - 1, 236 - 16, 2}
		}
		tree_drop()
	}
	y += 14 - 1
	scroll_end(sid, y + off - TOP)
	if td.page != 0 do tree_ghost()
}

// tree_target sees whether the dragged page would land at row p: its top
// quarter puts it before p, its bottom quarter after (or first inside, when
// p is open), and its middle inside p, last.
@(private = "file")
tree_target :: proc(p, parent: Note_Id, k, depth: int, open: bool, r: Rect) {
	td := &app.tree_drag
	if !contains(r, plat.mouse) do return
	f := (plat.mouse.y - r.y) / r.height
	indent := r.x + 8 + f32(depth) * 16
	td.ok = true
	td.into = false
	switch {
	case f < 0.25:
		td.parent, td.index = parent, k
		td.mark = {indent, r.y - 1, r.x + r.width - 8 - indent, 2}
	case f > 0.75 && open:
		td.parent, td.index = p, 0
		td.mark = {indent + 16, r.y + r.height - 1, r.x + r.width - 24 - indent, 2}
	case f > 0.75:
		td.parent, td.index = parent, k + 1
		td.mark = {indent, r.y + r.height - 1, r.x + r.width - 8 - indent, 2}
	case:
		td.parent, td.index, td.into = p, 1 << 30, true
		td.mark = {r.x, r.y, r.width, r.height - 1}
		// Held over a closed page, it opens to show where it would go.
		if open || len(children(p, .Page)) == 0 do break
		if td.hover != p {
			td.hover, td.hover_at = p, ui.t
		} else if ui.t - td.hover_at > 0.6 {
			unshut(p)
		} else {
			wake_in(td.hover_at + 0.6 - ui.t)
		}
	}
	if !td.into do td.hover = 0
}

@(private = "file")
tree_drop :: proc() {
	td := &app.tree_drag
	ui.cursor = .Grabbing
	if td.ok {
		if td.into {
			stroke(td.mark, 7, 1.5, ACCENT)
		} else {
			rrect(td.mark, 1, ACCENT)
		}
	}
	if !plat.down {
		if td.ok {
			move_page(td.page, td.parent, td.index)
			if td.parent != 0 do unshut(td.parent)
		}
		td^ = {}
	}
}

// tree_ghost is the dragged page's name, under the mouse.
@(private = "file")
tree_ghost :: proc() {
	n := note(app.tree_drag.page)
	st := style(.Regular, 13, TEXT)
	label := fit(n.title == "" ? "Untitled" : n.title, st, 180)
	r := Rect{plat.mouse.x + 12, plat.mouse.y - 12, 8 + 14 + 7 + measure(label, st) + 10, 26}
	shadow(r, 7, {0, 6}, 16, 0, {0, 0, 0, 120})
	rrect(r, 7, RAISED)
	draw_icon(len(children(app.tree_drag.page, .Page)) > 0 ? .Folder : .Note, r.x + 8, r.y + 6, 14, 14, MUTED)
	mid_text(r.x + 29, r.y + 13, label, st)
}
