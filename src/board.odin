package systemv2

import "core:fmt"
import "libs:dui"

// A board is lists of cards, seen as columns to drag cards between or as
// one table. Right-click a card or a list's head for what can be done to it.

COL_W :: 272
COL_GAP :: 12
HEAD_H :: 58

board_screen :: proc() {
	b := app.board
	if note(b).kind != .Board || note(b).deleted {
		go_today()
		return
	}
	lists := children(b, .List)
	board_head(b)
	if len(lists) == 0 {
		empty_board(b)
	} else {
		switch app.view {
		case .Board:
			columns(b, lists)
		case .Table:
			table_view(lists)
		}
	}
}

// list_tasks are a list's open cards, in their order. Done ones leave the
// board and stay in History.
list_tasks :: proc(l: Note_Id) -> []Note_Id {
	o := make([dynamic]Note_Id, context.temp_allocator)
	for t in children(l, .Task) do if !note(t).done do append(&o, t)
	return o[:]
}

@(private = "file")
board_head :: proc(b: Note_Id) {
	n := note(b)
	if dui.row(
		ui,
		{width = dui.grow(), height = dui.fixed(HEAD_H), padding = {24, 0, 24, 0}, gap = 10, align = .Center},
	) {
		icon(.Board, 15, MUTED)
		if dui.box(ui, {width = dui.grow()}) {
			f := edit_field(
				id("board-title", int(b)),
				n.title,
				{
					size = 15,
					color = TEXT,
					w = .Semibold,
					lh = 1.45,
					placeholder = "Untitled",
					width = dui.grow(1, 0, 480),
				},
			)
			if f.changed do set_text(&n.title, f.text)
			if f.submitted do blur_field()
		}
		// The view switch.
		if dui.row(ui, {padding = dui.all(2), radius = 9, fill = SURFACE}) {
			icons := [View]Icon {
				.Board = .Board,
				.Table = .Table,
			}
			labels := [View]string {
				.Board = "Board",
				.Table = "Table",
			}
			for v in View {
				on := app.view == v
				if dui.box(
					ui,
					{
						width = dui.fixed(30),
						height = dui.fixed(26),
						align = .Center,
						justify = .Center,
						radius = 7,
						fill = on ? RAISED : {},
						clickable = true,
						cursor = .Pointer,
						role = .Tab,
						label = labels[v],
						key = u64(v),
					},
				) {
					icon(icons[v], 14, on || dui.here(ui).hovered ? TEXT : MUTED)
				}
				if dui.interact(ui, ui.last_id).clicked do app.view = v
			}
		}
	}
}

// Cards.

Card_Drag :: struct {
	card: Note_Id,
}

// card draws a task's card. Under the title it says what's in it: subtasks
// done, and whether it's on Today.
@(private = "file")
card :: proc(nid: Note_Id, ghost: bool) -> Id {
	n := note(nid)
	sd, st := subtask_counts(nid)
	today := on_today(n) && !n.done
	has_note := n.body != ""
	if dui.box(
		ui,
		{
			dir = .Row,
			width = dui.grow(),
			padding = dui.all(10),
			gap = 11,
			radius = 9,
			fill = CARD,
			hover = {fill = CARD_HOVER},
			opacity = ghost ? 0.35 : n.done ? 0.55 : 1,
			clickable = true,
			cursor = .Pointer,
			role = .Button,
			label = untitled(n.title),
			key = u64(nid),
		},
	) {
		if dui.box(ui, {height = dui.fixed(14 * 1.4), justify = .Center}) {
			if checkbox(n.done) do set_done(nid, !n.done)
		}
		if dui.column(ui, {width = dui.grow(), gap = 6}) {
			txt(untitled(n.title), 14, n.done ? MUTED : TEXT, .Medium, 1.4, width = dui.grow(), wrap = true)
			if st > 0 || today || has_note {
				if dui.row(ui, {gap = 10, align = .Center}) {
					if today {
						if dui.row(ui, {gap = 4, align = .Center}) {
							icon(.Sun, 12, ACCENT, 2)
							txt("Today", 11.5, ACCENT, .Medium)
						}
					}
					if st > 0 {
						if dui.row(ui, {gap = 4, align = .Center}) {
							icon(.Subtasks, 12, MUTED)
							txt(fmt.tprintf("%d/%d", sd, st), 11.5, MUTED)
						}
					}
					if has_note do icon(.Note_Lines, 12, MUTED)
				}
			}
		}
	}
	cid := ui.last_id
	if !n.done do dui.drag_source(ui, Card_Drag{nid}, 6)
	if dui.interact(ui, cid).clicked do open_note(nid)
	note_menu(nid)
	return cid
}

// Columns.

// Where each card was drawn last frame, to find where a dragged one lands.
@(private = "file")
card_ids: map[Note_Id]Id

@(private = "file")
col_ids: map[Note_Id]Id

@(private = "file")
columns :: proc(b: Note_Id, lists: []Note_Id) {
	max_h := ui.size.y - TOP - HEAD_H - 4 - 22
	if dui.scroll(
		ui,
		{
			dir = .Row,
			width = dui.grow(),
			height = dui.grow(),
			padding = {20, 4, 20, 10},
			gap = COL_GAP,
			align = .Start,
			key = u64(b),
		},
		horizontal = true,
	) {
		res: dui.Reorder
		if dui.reorder(ui, &res, {dir = .Row, gap = COL_GAP, align = .Start}, {threshold = 6}) {
			for l, i in lists {
				if dui.reorder_item(ui, i, {width = dui.fixed(COL_W), key = u64(l)}) do column(l, max_h)
			}
		}
		if res.moved && res.from >= 0 && res.from < len(lists) do move_list(lists[res.from], b, res.to)

		// A list to add.
		if dui.row(
			ui,
			{
				width = dui.fixed(COL_W),
				height = dui.fixed(40),
				padding = {14, 0, 14, 0},
				gap = 8,
				align = .Center,
				radius = 12,
				fill = with_alpha(SURFACE, 0.5),
				hover = {fill = SURFACE},
				clickable = true,
				cursor = .Pointer,
				role = .Button,
				label = "Add a list",
			},
		) {
			c := dui.here(ui).hovered ? MUTED : FAINT
			icon(.Plus, 13, c)
			txt("Add a list", 13, c, lh = 1.45)
		}
		if dui.interact(ui, ui.last_id).clicked do add_list(b)
	}
}

// add_list makes a list at the end of board b, scrolls to it and names it.
add_list :: proc(b: Note_Id) {
	l := new_note(.List, b, "")
	note(l).tint = Tint((len(children(b, .List)) - 1) % 5)
	app.show_list = l
	focus_field(id("list-name", int(l)))
}

// column draws a list as a column of cards, at most max_h tall, its cards
// scrolling under its head. While a card is dragged over it, it makes room
// where the card would land.
@(private = "file")
column :: proc(l: Note_Id, max_h: f32) {
	n := note(l)
	open := list_tasks(l)
	drag, dragging := dui.dragging(ui, Card_Drag)
	prev_col, seen := col_ids[l]
	over := dragging && seen && dui.drag_over(ui, prev_col, Card_Drag)

	// Where a dragged card would go: before the first card whose middle is
	// below the pointer.
	target := -1
	if over {
		target = 0
		k := 0
		for t in open {
			if t == drag.card do continue
			if cid, ok := card_ids[t]; ok {
				r := dui.interact(ui, cid).rect
				if dui.pointer_pos(ui).y > r.y + r.h / 2 do target = k + 1
			}
			k += 1
		}
	}

	if dui.column(
		ui,
		{
			width = dui.grow(),
			height = dui.fit(0, max_h),
			radius = 12,
			fill = over ? hex(0x16171d) : SURFACE,
			clip = true,
		},
	) {
		// Head. Dragging it moves the list; clicking the name renames it.
		fid := id("list-name", int(l))
		if dui.row(
			ui,
			{
				width = dui.grow(),
				height = dui.fixed(40),
				padding = {14, 0, 14, 0},
				gap = 8,
				align = .Center,
				cursor = .Grab,
			},
		) {
			dui.leaf(ui, {width = dui.fixed(8), height = dui.fixed(8), radius = 3, fill = TINTS[n.tint]})
			if focused(fid) {
				f := edit_field(
					fid,
					n.title,
					{size = 13, color = TEXT, w = .Semibold, lh = 1.45, placeholder = "List name", width = dui.grow()},
				)
				if f.changed do set_text(&n.title, f.text)
				if f.submitted do blur_field()
			} else {
				if dui.box(ui, {clickable = true, cursor = .Text, role = .Button, label = "Rename list"}) {
					txt(
						untitled(n.title),
						13,
						n.title == "" ? FAINT : TEXT,
						.Semibold,
						1.45,
						width = dui.fit(0, COL_W - 100),
					)
				}
				if dui.interact(ui, ui.last_id).clicked do focus_field(fid, all = true)
				txt(fmt.tprintf("%d", len(open)), 13, FAINT, lh = 1.45)
				dui.spacer(ui)
			}
			if icon_button(.Plus, 14, 22, MUTED, "Add a card", radius = 5).clicked do start_adding(l)
		}
		note_menu(l)

		// Cards. A card dragged near the top or bottom edge scrolls the list.
		if dui.scroll(
			ui,
			{width = dui.grow(), height = dui.fit(0, max_h - 40), padding = {8, 0, 8, 8}, gap = 8, key = u64(l)},
		) {
			k := 0
			for t in open {
				if t != drag.card || !dragging {
					if k == target do placeholder(drag.card)
					k += 1
				}
				card_ids[t] = card(t, dragging && t == drag.card)
			}
			if target >= k do placeholder(drag.card)
			if app.adding == l do add_card(l)
			if dui.row(
				ui,
				{
					width = dui.grow(),
					padding = {6, 6, 6, 6},
					gap = 8,
					align = .Center,
					clickable = true,
					cursor = .Pointer,
					role = .Button,
					label = "Add a card",
				},
			) {
				c := dui.here(ui).hovered ? MUTED : FAINT
				icon(.Plus, 13, c)
				txt("Add a card", 13, c, lh = 1.45)
			}
			if dui.interact(ui, ui.last_id).clicked do start_adding(l)
		}
	}
	col_ids[l] = ui.last_id
	if c, ok := dui.drop_target(ui, Card_Drag); ok && target >= 0 do move_card(c.card, l, target)
	if app.show_list == l {
		dui.scroll_into_view(ui, ui.last_id)
		app.show_list = 0
	}
}

@(private = "file")
placeholder :: proc(nid: Note_Id) {
	h: f32 = 60
	if cid, ok := card_ids[nid]; ok do h = max(dui.interact(ui, cid).rect.h, 40)
	dui.leaf(
		ui,
		{
			width = dui.grow(),
			height = dui.fixed(h),
			radius = 9,
			fill = with_alpha(ACCENT, 0.08),
			border = with_alpha(ACCENT, 0.5),
			border_width = 1,
		},
	)
}

start_adding :: proc(l: Note_Id) {
	app.adding = l
	set_ui(&app.adding_text, "")
	focus_field(id("add-card", int(l)))
}

// add_card is the card being written: Enter adds it and starts the next.
@(private = "file")
add_card :: proc(l: Note_Id) {
	fid := id("add-card", int(l))
	if dui.box(
		ui,
		{
			width = dui.grow(),
			padding = {12, 10, 12, 10},
			radius = 9,
			fill = CARD,
			border = with_alpha(ACCENT, 0.6),
			border_width = 1,
		},
	) {
		f := edit_field(
			fid,
			app.adding_text,
			{size = 14, color = TEXT, w = .Medium, lh = 1.4, placeholder = "Name it, Enter adds it"},
		)
		if f.changed do set_ui(&app.adding_text, f.text)
		if f.submitted && app.adding_text != "" {
			new_note(.Task, l, app.adding_text)
			set_ui(&app.adding_text, "")
			edit_set(fid, "")
		}
		if f.cancelled || !focused(fid) do app.adding = 0
	}
}

// move_card puts a card into list l before its index-th open card.
move_card :: proc(nid: Note_Id, l: Note_Id, index: int) {
	others := make([dynamic]Note_Id, context.temp_allocator)
	for t in children(l, .Task) do if t != nid && !note(t).done do append(&others, t)
	n := note(nid)
	n.parent = l
	n.order = order_before(others[:], index)
	touch(n)
}

// move_list puts list l on board b before its index-th other list.
move_list :: proc(l: Note_Id, b: Note_Id, index: int) {
	others := make([dynamic]Note_Id, context.temp_allocator)
	for o in children(b, .List) do if o != l do append(&others, o)
	n := note(l)
	n.order = order_before(others[:], index)
	touch(n)
}

// The table: every card on the board, a row each. dui skips the rows off
// screen, so a board of thousands scrolls as fast as one of ten.

TABLE_ROW :: 38

@(private = "file")
table_view :: proc(lists: []Note_Id) {
	cols := [3]dui.Size{dui.grow(62), dui.grow(20), dui.grow(18)}
	if dui.column(ui, {width = dui.grow(), height = dui.grow(), padding = {20, 0, 20, 0}}) {
		if dui.row(ui, {width = dui.grow(), height = dui.fixed(31), padding = {10, 0, 10, 0}, align = .Center}) {
			for label, i in ([3]string{"Name", "List", "Status"}) {
				if dui.box(ui, {width = cols[i]}) do txt(label, 12.5, MUTED, .Medium, 1.45)
			}
		}
		dui.leaf(ui, {width = dui.grow(), height = dui.fixed(1), fill = LINE})
		if dui.scroll(ui, {width = dui.grow(), height = dui.grow(), padding = {0, 0, 0, 40}, key = u64(app.board)}) {
			for l in lists {
				for t in list_tasks(l) do table_row(t, l, cols)
			}
		}
	}
}

@(private = "file")
table_row :: proc(nid, l: Note_Id, cols: [3]dui.Size) {
	n := note(nid)
	if dui.row(
		ui,
		{
			width = dui.grow(),
			height = dui.fixed(TABLE_ROW),
			padding = {10, 0, 10, 0},
			align = .Center,
			radius = 7,
			hover = {fill = HOVER},
			opacity = n.done ? 0.55 : 1,
			clickable = true,
			cursor = .Pointer,
			role = .Row,
			label = untitled(n.title),
			key = u64(nid),
		},
	) {
		if dui.row(ui, {width = cols[0], gap = 10, align = .Center}) {
			if checkbox(n.done, .Small) do set_done(nid, !n.done)
			txt(untitled(n.title), 13, n.done ? MUTED : TEXT, .Medium, 1.45, width = dui.grow())
		}
		if dui.box(ui, {width = cols[1]}) do list_pill(note(l).title, note(l).tint)
		if dui.box(ui, {width = cols[2]}) {
			kind := Status_Kind.Open
			if n.done do kind = .Done
			else if on_today(n) do kind = .Today
			status(kind)
		}
	}
	if dui.interact(ui, ui.last_id).clicked do open_note(nid)
	note_menu(nid)
}

// An empty board offers to make its first list.

@(private = "file")
empty_board :: proc(b: Note_Id) {
	if dui.column(ui, {width = dui.grow(), padding = {0, 140, 0, 0}, align = .Center, gap = 8}) {
		txt("No lists yet", 16, TEXT, .Semibold, 1.45)
		if dui.box(ui, {width = dui.fixed(340)}) {
			dui.text(
				ui,
				"Lists are the columns cards go in, such as To do, Doing and Done.",
				{size = 13.5, color = MUTED, line_height = 13.5 * 1.55, align = .Center, width = dui.grow()},
			)
		}
		dui.gap(ui, 8)
		if dui.row(
			ui,
			{
				height = dui.fixed(32),
				padding = {12, 0, 12, 0},
				gap = 6,
				align = .Center,
				radius = 8,
				fill = ACCENT,
				hover = {fill = ACCENT_HOVER},
				clickable = true,
				cursor = .Pointer,
				role = .Button,
				label = "Add a list",
			},
		) {
			icon(.Plus, 14, BG, 2.25)
			txt("Add a list", 13, BG, .Semibold, 1.45)
		}
		if dui.interact(ui, ui.last_id).clicked do add_list(b)
	}
}
