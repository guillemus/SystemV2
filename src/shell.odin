package systemv2

import "core:fmt"
import "libs:dui"

// The frame around every screen: the top bar with search and New, and the
// sidebar with Today, the boards and the tree of notes.

TOP :: 52
SIDEBAR :: 252

top_bar :: proc() {
	dui.window_drag_area(ui, {0, 0, ui.size.x, TOP})
	leading, _ := dui.titlebar_inset(ui)
	if dui.row(ui, {width = dui.grow(), height = dui.fixed(TOP), align = .Center, fill = BG}) {
		// Brand, after the traffic lights unless full screen hides them.
		if dui.row(
			ui,
			{
				width = dui.fixed(SIDEBAR - 2),
				height = dui.grow(),
				align = .Center,
				gap = 9,
				padding = {leading > 0 ? leading + 6 : 14, 0, 0, 0},
			},
		) {
			if dui.box(
				ui,
				{
					width = dui.fixed(26),
					height = dui.fixed(26),
					radius = 7,
					gradient = dui.linear_gradient(135, ACCENT, hex(0x4f4596)),
					align = .Center,
					justify = .Center,
				},
			) {
				icon(.Logo, 14, BG, 2.5)
			}
			txt("Guillem's notes", 13.5, TEXT, .Semibold)
		}
		dui.leaf(ui, {width = dui.fixed(1), height = dui.grow(), fill = LINE})

		// Search, in the middle of what's left.
		if dui.row(
			ui,
			{width = dui.grow(), height = dui.grow(), align = .Center, justify = .Center, padding = {16, 0, 16, 0}},
		) {
			if dui.row(
				ui,
				{
					width = dui.grow(1, 0, 620),
					height = dui.fixed(34),
					padding = {12, 0, 10, 0},
					gap = 10,
					align = .Center,
					radius = 9,
					fill = SURFACE,
					hover = {fill = hex(0x16171c)},
					clickable = true,
					cursor = .Pointer,
					role = .Button,
					label = "Search",
				},
			) {
				icon(.Search, 15, MUTED)
				txt("Search notes, tasks and days", 13, MUTED, width = dui.grow())
				kbd("⌘K", MUTED, RAISED)
			}
			if dui.interact(ui, ui.last_id).clicked do open_search()
		}

		// New.
		if dui.row(
			ui,
			{
				width = dui.fixed(SIDEBAR - 14),
				height = dui.grow(),
				align = .Center,
				justify = .End,
				padding = {0, 0, 14, 0},
			},
		) {
			if dui.row(
				ui,
				{
					height = dui.fixed(30),
					padding = {10, 0, 10, 0},
					gap = 6,
					align = .Center,
					radius = 8,
					fill = ACCENT,
					hover = {fill = ACCENT_HOVER},
					clickable = true,
					cursor = .Pointer,
					role = .Button,
					label = "New note",
				},
			) {
				icon(.Plus, 15, BG, 2)
				txt("New", 13, BG, .Semibold)
				kbd("N", BG, with_alpha(BG, 0.161), with_alpha(BG, 0.302))
			}
			if dui.interact(ui, ui.last_id).clicked do new_page(0)
		}
	}
}

// new_page makes a note in parent and opens it, its title ready for typing.
new_page :: proc(parent: Note_Id) {
	nid := new_note(.Page, parent, "")
	if parent != 0 do unshut(parent)
	open_note(nid)
	focus_field(id("page-title", int(nid)))
}

Row_Icon :: enum u8 {
	None,
	Board,
	Note,
	Folder,
}

// A page dragged in the sidebar tree, and where it would land.
Page_Drag :: struct {
	page: Note_Id,
}

Tree_Drop :: struct {
	parent:   Note_Id,
	index:    int,
	ok:       bool,
	before:   Note_Id, // the row it would go above, or
	after:    Note_Id, // below,
	into:     Note_Id, // or inside
	hover:    Note_Id, // a closed row held over, opened after a moment
	hover_at: f64,
}

@(private = "file")
tree_drop: Tree_Drop

@(private = "file")
Row_Opts :: struct {
	icon:       Row_Icon,
	active:     bool,
	depth:      int,
	expandable: bool,
	open:       bool,
	count:      int,
	spacer:     bool,
	nid:        Note_Id,
	mark:       u8, // a drop line above (1) or below (2), or a ring (3)
}

// sidebar_row draws a row of the sidebar and says whether it was clicked;
// toggled says its chevron was.
@(private = "file")
sidebar_row :: proc(label: string, o: Row_Opts, key: u64, loc := #caller_location) -> (click, toggled: bool, rid: Id) {
	renaming := o.nid != 0 && app.renaming == o.nid
	row := dui.Box {
		dir = .Row,
		width = dui.grow(),
		height = dui.fixed(28),
		align = .Center,
		radius = 7,
		padding = {8 + f32(o.depth) * 16, 0, 8, 0},
		fill = o.active ? RAISED : {},
		hover = {fill = o.active ? RAISED : HOVER},
		clickable = !renaming,
		cursor = .Pointer,
		role = .Button,
		label = untitled(label),
		key = key,
	}
	if o.mark == 3 do row.border, row.border_width = ACCENT, 1.5
	if dui.box(ui, row, loc) {
		h := dui.here(ui).hovered || o.active
		if o.expandable {
			if dui.box(
				ui,
				{
					width = dui.fixed(21),
					height = dui.fixed(20),
					align = .Center,
					clickable = true,
					cursor = .Pointer,
					role = .Button,
					label = o.open ? "Close" : "Open",
				},
			) {
				icon(o.open ? .Chevron_Down : .Chevron_Right, 14, dui.here(ui).hovered ? MUTED : FAINT, 2)
			}
			toggled = dui.interact(ui, ui.last_id).clicked
		} else if o.spacer {
			dui.gap(ui, o.depth == 0 ? 21 : 16)
		}
		switch o.icon {
		case .Board:
			icon(.Board, 14, MUTED)
		case .Note:
			icon(.Note, 14, MUTED)
		case .Folder:
			icon(.Folder, 14, MUTED)
		case .None:
		}
		if o.icon != .None do dui.gap(ui, 7)
		if renaming {
			rename_field(o.nid)
		} else {
			color := h ? TEXT : MUTED
			txt(untitled(label), 13, label == "" ? FAINT : color, width = dui.grow())
		}
		if o.count >= 0 do txt(fmt.tprintf("%d", o.count), 11.5, FAINT)
		if o.mark == 1 || o.mark == 2 {
			at: f32 = o.mark == 1 ? 0 : 1
			dui.leaf(
				ui,
				{
					position = .Absolute,
					anchor = {0, at},
					pivot = {0, 0.5},
					offset = {8 + f32(o.depth) * 16, 0},
					width = dui.fixed(220 - f32(o.depth) * 16),
					height = dui.fixed(2),
					radius = 1,
					fill = ACCENT,
				},
			)
		}
	}
	rid = ui.last_id
	click = !toggled && dui.interact(ui, rid).clicked
	if o.nid != 0 do note_menu(o.nid)
	return
}

// section is a sidebar heading with a + to make one.
@(private = "file")
section :: proc(label: string, loc := #caller_location) -> (add: bool) {
	dui.gap(ui, 16)
	if dui.row(ui, {width = dui.grow(), height = dui.fixed(16), align = .Center, padding = {8, 0, 4, 0}}, loc) {
		txt(upper(label), 11, FAINT, .Semibold, 1.45, width = dui.grow())
		add = icon_button(.Plus, 14, 22, FAINT, fmt.tprintf("New %s", label), radius = 5).clicked
	}
	dui.gap(ui, 6)
	return
}

open_count :: proc(board: Note_Id) -> int {
	c := 0
	for l in children(board, .List) do for t in children(l, .Task) do if !note(t).done do c += 1
	return c
}

sidebar :: proc() {
	if dui.scroll(
		ui,
		{
			width = dui.fixed(SIDEBAR - 1),
			height = dui.grow(),
			padding = {8, 10, 8, 14},
			gap = 1,
			role = .Navigation,
			label = "Sidebar",
		},
	) {
		// Today.
		active := app.screen == .Today
		if dui.row(
			ui,
			{
				width = dui.grow(),
				height = dui.fixed(30),
				align = .Center,
				gap = 9,
				padding = {8, 0, 8, 0},
				radius = 7,
				fill = active ? RAISED : {},
				hover = {fill = active ? RAISED : HOVER},
				clickable = true,
				cursor = .Pointer,
				role = .Button,
				label = "Today",
			},
		) {
			h := active || dui.here(ui).hovered
			icon(.Sun, 15, ACCENT)
			txt("Today", 13, h ? TEXT : MUTED, .Medium, width = dui.grow())
			if c := today_count(); c > 0 do txt(fmt.tprintf("%d", c), 11.5, h ? TEXT : MUTED, .Medium)
		}
		if dui.interact(ui, ui.last_id).clicked do go_today()
		dui.gap(ui, 8)

		if section("Boards") {
			b := new_note(.Board, 0, "")
			go_board(b)
			focus_field(id("board-title", int(b)), all = true)
		}
		for b in of_kind(.Board) {
			n := note(b)
			oc := open_count(b)
			if c, _, _ := sidebar_row(n.title, {icon = .Board, active = app.screen == .Board && app.board == b, count = oc > 0 ? oc : -1, nid = b}, u64(b)); c do go_board(b)
		}

		if section("Notes") do new_page(0)
		drag, dragging := dui.dragging(ui, Page_Drag)
		td := &tree_drop
		if dragging do td.ok = false
		tree(0, 0, dragging ? drag.page : 0)
		// Below the tree, a page goes last at the top level.
		if dui.box(ui, {width = dui.grow(), height = dui.fixed(40)}) {}
		if dragging && !td.ok && dui.drag_over(ui, ui.last_id, Page_Drag) {
			td^ = {
				parent = 0,
				index  = 1 << 30,
				ok     = true,
			}
		}
	}
	if p, ok := dui.drop_target(ui, Page_Drag); ok && tree_drop.ok {
		td := tree_drop
		move_page(p.page, td.parent, td.index)
		if td.parent != 0 do unshut(td.parent)
	}
	if _, dragging := dui.dragging(ui, Page_Drag); !dragging do tree_drop = {}
}

@(private = "file")
tree :: proc(parent: Note_Id, depth: int, dragged: Note_Id) {
	td := &tree_drop
	k := 0 // the row's place among its siblings, the dragged page left out
	for p in children(parent, .Page) {
		n := note(p)
		kids := len(children(p, .Page)) > 0
		open := !n.shut
		mark: u8
		if td.before == p do mark = 1
		if td.after == p do mark = 2
		if td.into == p do mark = 3
		c, t, rid := sidebar_row(
			n.title,
			{
				icon = kids ? .Folder : .Note,
				active = app.screen == .Page && app.page == p,
				depth = depth,
				expandable = kids,
				open = open,
				spacer = !kids,
				nid = p,
				mark = mark,
			},
			u64(p),
		)
		if app.renaming != p do dui.drag_source(ui, Page_Drag{p}, 4)
		if c do open_note(p)
		if t {
			n.shut = open
			touch()
		}
		if dragged != 0 && dragged != p && !within(p, dragged) && dui.drag_over(ui, rid, Page_Drag) {
			tree_target(p, parent, k, kids && open, dui.interact(ui, rid).rect)
		}
		if p != dragged do k += 1
		if kids && open do tree(p, depth + 1, dragged)
	}
	if parent == 0 && dragged != 0 && !td.ok do td.before, td.after, td.into = 0, 0, 0
}

// tree_target sees whether the dragged page would land at row p: its top
// quarter puts it before p, its bottom quarter after (or first inside, when
// p is open), and its middle inside p, last.
@(private = "file")
tree_target :: proc(p, parent: Note_Id, k: int, open: bool, r: Rect) {
	td := &tree_drop
	f := (dui.pointer_pos(ui).y - r.y) / max(r.h, 1)
	td.ok = true
	td.before, td.after, td.into = 0, 0, 0
	switch {
	case f < 0.25:
		td.parent, td.index, td.before = parent, k, p
	case f > 0.75 && open:
		td.parent, td.index, td.after = p, 0, p
	case f > 0.75:
		td.parent, td.index, td.after = parent, k + 1, p
	case:
		td.parent, td.index, td.into = p, 1 << 30, p
		// Held over a closed page, it opens to show where it would go.
		if open || len(children(p, .Page)) == 0 do break
		if td.hover != p {
			td.hover, td.hover_at = p, ui.time
		} else if ui.time - td.hover_at > 0.6 {
			unshut(p)
		} else {
			dui.wake(ui, td.hover_at + 0.61)
		}
	}
	if td.into == 0 do td.hover = 0
}
