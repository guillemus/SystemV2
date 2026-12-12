package systemv2

import "core:math"
import "libs:dui"

// The Boards screen: every board as a tile with a live miniature of its
// lists, dragged to reorder, and the way to what's archived.

TILE_W :: 360
TILE_GAP :: RELATED
PREVIEW_H :: 140
TILE_NAME_H :: 44
TILE_H :: PREVIEW_H + TILE_NAME_H

// tile_width narrows the tiles in a small window, where three still make a row.
@(private = "file")
tile_width :: proc() -> f32 {
	fit := math.floor((ui.size.x - 2 * INSET - 2 * TILE_GAP) / 3)
	return min(fit, TILE_W)
}

boards_screen :: proc() {
	top_bar()
	if dui.scroll(
		ui,
		{width = dui.grow(), height = dui.grow(), align = .Center, padding = {INSET, SECTION, INSET, SECTION}},
	) {
		if dui.column(ui, {width = dui.fixed(tile_width() * 3 + TILE_GAP * 2), gap = SECTION}) {
			bs := boards_live()
			res: dui.Reorder
			rows := f32(len(bs) / 3 + 1)
			if dui.reorder(
				ui,
				&res,
				{
					dir = .Row,
					width = dui.grow(),
					height = dui.fixed(rows * TILE_H + (rows - 1) * TILE_GAP),
					wrap = true,
					gap = TILE_GAP,
					row_gap = TILE_GAP,
				},
				{threshold = 6},
			) {
				for b, i in bs do board_tile(b, i)
				new_board_tile(len(bs))
			}
			board_ghost(bs)
			if res.moved && res.from >= 0 && res.from < len(bs) do move_board(bs[res.from], res.to)

			sel := selected(.Archived)
			if dui.row(
				ui,
				{
					padding = {TIGHT, 0, TIGHT, 0},
					translate = {-TIGHT, 0},
					radius = 7,
					border = sel ? RING : {},
					border_width = sel ? 1.5 : 0,
					gap = TIGHT,
					height = dui.fixed(30),
					align = .Center,
					clickable = true,
					cursor = .Pointer,
					role = .Link,
					label = "Archived",
				},
			) {
				c := hover_c(dui.here(ui).hovered)
				icon(.Archive, 14, c)
				txt("Archived", 13.5, c)
			}
			show_selected(sel)
			if dui.interact(ui, ui.last_id).clicked do go_archived()
		}
	}
}

@(private = "file")
board_tile :: proc(b: Board_Id, index: int) {
	n := board(b)
	renaming := app.renaming == b
	mid := id("board-menu", int(b))
	open := dui.menu_open(ui, mid)
	sel := selected(.Board, int(b))
	if dui.reorder_item(
		ui,
		index,
		{
			dir = .Column,
			width = dui.fixed(tile_width()),
			key = u64(b),
			transition = SLIDE,
			radius = 10,
			fill = CARD,
			border = sel ? RING : open ? INPUT : BORDER,
			border_width = sel ? 1.5 : 1,
			border_above = true,
			hover = {border = sel ? RING : INPUT},
			clip = true,
			clickable = !renaming,
			cursor = .Pointer,
			role = .Link,
			label = untitled(n.title),
		},
	) {
		hovered := dui.here(ui).hovered
		if hovered do nav_hover(.Board, int(b))
		tile_lists(b)
		if renaming {
			name_field(b)
		} else {
			if dui.row(
				ui,
				{
					width = dui.grow(),
					height = dui.fixed(TILE_NAME_H),
					padding = {RELATED, 0, TIGHT, 0},
					gap = TIGHT,
					align = .Center,
				},
			) {
				txt(untitled(n.title), 14, n.title == "" ? MUTED : FG, .Medium, width = dui.grow())
				if dui.presence(ui, hovered || open) {
					more := icon_button(.Dots, 24, "Board menu", fill = ACCENT)
					// context_menu places itself at a point and ignores open_menu's anchor.
					r := more.rect
					if more.clicked do dui.open_menu_at(ui, mid, {r.x, r.y + r.h})
				}
			}
		}
	}
	show_selected(sel)
	if dui.interact(ui, ui.last_id).clicked && !renaming do go_board(b)
	if dui.context_menu(ui, {id = mid}) {
		if dui.menu_item(ui, "Rename") {
			app.renaming = b
			focus_field(id("board-name", int(b)), all = true)
		}
		pin_label := "Pin"
		if n.pinned != 0 do pin_label = "Unpin"
		if dui.menu_item(ui, pin_label) do pin_toggle(b)
		if dui.menu_item(ui, "Copy reference") do reference_copy(board_reference(b))
		if dui.menu_item(ui, "Archive") do archive_board(b)
	}
}

// board_ghost is the dragged tile under the pointer. dui drops a dragged
// item's own clipping when it lifts it, so the tile is drawn again here.
@(private = "file")
board_ghost :: proc(bs: []Board_Id) {
	held, dragging := dui.dragging(ui, dui.Reorder_Drag)
	if !dragging || held.index < 0 || held.index >= len(bs) do return
	preview := dui.Drag_Preview {
		box = {
			dir = .Column,
			radius = 10,
			fill = CARD,
			border = INPUT,
			border_width = 1,
			border_above = true,
			clip = true,
		},
		lift = LIFT,
	}
	// Tiles are wide, so half the tilt reads the same.
	preview.lift.transform.rotate = TILT / 2
	if dui.drag_preview(ui, preview) {
		tile_lists(bs[held.index])
		if dui.row(
			ui,
			{width = dui.grow(), height = dui.fixed(TILE_NAME_H), padding = {RELATED, 0, TIGHT, 0}, align = .Center},
		) {
			tile_title(bs[held.index])
		}
	}
}

// The miniature: a board's first lists, with their first cards. mini_list is
// drawn to scale, off the spacing scale.
@(private = "file")
tile_lists :: proc(b: Board_Id) {
	if dui.row(
		ui,
		{
			width = dui.grow(),
			height = dui.fixed(PREVIEW_H),
			padding = {TIGHT, TIGHT, TIGHT, 0},
			gap = TIGHT,
			align = .Start,
			fill = MUTED_BG,
			clip = true,
			border = BORDER,
			border_width = 1,
			border_sides = {0, 0, 0, 1},
		},
	) {
		for l, i in lists_of(b) {
			if i >= 4 do break
			mini_list(l)
		}
	}
}

@(private = "file")
tile_title :: proc(b: Board_Id) {
	t := board(b).title
	txt(untitled(t), 14, t == "" ? MUTED : FG, .Medium, width = dui.grow())
}

// name_field names a board in place of its name; Enter keeps it. A new
// board left without a name goes again.
@(private = "file")
name_field :: proc(b: Board_Id) {
	fid := id("board-name", int(b))
	if dui.box(ui, {width = dui.grow(), height = dui.fixed(TILE_NAME_H), padding = dui.all(FUSED)}) {
		if dui.box(
			ui,
			{
				width = dui.grow(),
				height = dui.grow(),
				padding = {TIGHT, 0, TIGHT, 0},
				justify = .Center,
				radius = 7,
				fill = CARD,
				border = RING,
				border_width = 1.5,
			},
		) {
			f := edit_field(fid, board(b).title, {size = 14, color = FG, w = .Medium})
			if f.changed do set_board_title(b, f.text)
			if f.submitted || f.cancelled || !focused(fid) do end_naming(b)
		}
	}
}

@(private = "file")
end_naming :: proc(b: Board_Id) {
	if app.new_board == b && board(b).title == "" {
		delete_board(b)
	}
	app.new_board, app.renaming = 0, 0
	blur_field()
}

// Placed by hand in the slot after the last board: as a flowing child, dui
// would relink a tile dragged to the end after it and flicker between slots.
@(private = "file")
new_board_tile :: proc(slot: int) {
	sel := selected(.New_Board)
	if dui.row(
		ui,
		{
			position = .Absolute,
			offset = {f32(slot % 3) * (tile_width() + TILE_GAP), f32(slot / 3) * (TILE_H + TILE_GAP)},
			width = dui.fixed(tile_width()),
			height = dui.fixed(TILE_H),
			gap = TIGHT,
			align = .Center,
			justify = .Center,
			radius = 10,
			border = sel ? RING : INPUT,
			border_width = sel ? 1.5 : 1,
			border_style = .Dashed,
			hover = {fill = MUTED_BG},
			clickable = true,
			cursor = .Pointer,
			role = .Button,
			label = "New board",
		},
	) {
		c := hover_c(dui.here(ui).hovered)
		icon(.Plus, 16, c)
		txt("New board", 15, c)
	}
	show_selected(sel)
	if dui.interact(ui, ui.last_id).clicked do start_board()
}

start_board :: proc() {
	b := new_board("")
	app.new_board, app.renaming = b, b
	focus_field(id("board-name", int(b)))
}

@(private = "file")
mini_list :: proc(l: List_Id) {
	if dui.column(
		ui,
		{width = dui.fixed(78), padding = {4, 5, 4, 5}, gap = 4, radius = 5, fill = SECONDARY, key = u64(l)},
	) {
		if dui.box(ui, {padding = {1, 0, 1, 0}}) do txt(untitled(list(l).title), 7.5, FG, .Semibold, 1.2, width = dui.fixed(68))
		for c, i in cards_of(l) {
			if i >= 4 do break
			if dui.column(
				ui,
				{
					width = dui.grow(),
					padding = {5, 4, 5, 4},
					gap = 3,
					radius = 3,
					fill = CARD,
					border = BORDER,
					border_width = 1,
					key = u64(c),
				},
			) {
				ls := card_labels(c)
				if len(ls) > 0 {
					if dui.row(ui, {gap = 2}) {
						for lb in ls do dui.leaf(ui, {width = dui.fixed(14), height = dui.fixed(3), radius = 2, fill = TINTS[label(lb).tint], key = u64(lb)})
					}
				}
				txt(untitled(card(c).title), 7, FG, .Medium, 1.25, width = dui.grow(), wrap = true)
			}
		}
	}
}

// The Archived screen: boards, lists and cards put away, each with a way
// back or out for good.

archived_screen :: proc() {
	top_bar("Archived")
	items := archived()
	if dui.scroll(
		ui,
		{width = dui.grow(), height = dui.grow(), align = .Center, padding = {INSET, SECTION, INSET, SECTION}},
	) {
		if len(items) == 0 {
			txt("Nothing archived", 13.5, MUTED)
			return
		}
		if dui.column(
			ui,
			{width = dui.fixed(760), radius = 10, fill = CARD, border = BORDER, border_width = 1, clip = true},
		) {
			for a, i in items {
				if dui.row(
					ui,
					{
						width = dui.grow(),
						height = dui.fixed(56),
						padding = {INSET, 0, RELATED, 0},
						gap = RELATED,
						align = .Center,
						border = BORDER,
						border_width = i < len(items) - 1 ? 1 : 0,
						border_sides = {0, 0, 0, 1},
						key = u64(a.kind) << 32 | u64(a.id),
					},
				) {
					title, where_ := archived_names(a)
					icon(a.kind == .Card ? .Text : .Board, 14, MUTED)
					if dui.column(ui, {width = dui.grow(), gap = FUSED}) {
						txt(untitled(title), 13.5, FG, .Medium, width = dui.grow())
						txt(where_, 12, MUTED, width = dui.grow())
					}
					if button("Restore", Icon.Restore).clicked do restore(a)
					if icon_button(.Trash, 30, "Delete for good", radius = 7).clicked do delete_for_good(a)
				}
			}
		}
	}
}

@(private = "file")
archived_names :: proc(a: Archived) -> (title, where_: string) {
	switch a.kind {
	case .Board:
		return board(Board_Id(a.id)).title, "Board"
	case .List:
		l := list(List_Id(a.id))
		return l.title, untitled(board(l.board).title)
	case .Card:
		return card(Card_Id(a.id)).title, card_path(Card_Id(a.id))
	}
	return
}
