package systemv2

import "app:db"
import "core:slice"
import "libs:dui"

// Up to five boards pinned to the top bar, dragged to reorder. Cmd+1 to Cmd+5 open them.

PIN_LIMIT :: 5

@(private = "file")
PIN_MAX_W :: 160

// Narrower than this, a chip's star only shows under the pointer, so the name fits.
@(private = "file")
PIN_ROOMY_W :: 110

// The pins drawn, which keeps one that was just taken off until it has shrunk away.
@(private = "file")
shown: [dynamic]Board_Id

@(private = "file")
pinned_boards :: proc() -> []Board_Id {
	pinned := make([dynamic]Board_Id, context.temp_allocator)
	for b in boards_live() {
		if board(b).pinned != 0 do append(&pinned, b)
	}
	slice.sort_by(pinned[:], proc(a, b: Board_Id) -> bool {return board(a).pinned < board(b).pinned})
	return pinned[:]
}

pin_toggle :: proc(b: Board_Id) {
	if board(b).pinned != 0 {
		set_board_pinned(b, 0)
		return
	}

	if len(pinned_boards()) >= PIN_LIMIT {
		dui.toast(ui, "5 boards are pinned. Unpin one first.", {duration = 3})
		return
	}

	end, err := db.board_pinned_end()
	check(err)
	set_board_pinned(b, end)
}

pins_bar :: proc(room: f32) {
	pinned := pinned_boards()

	drawn := make([dynamic]Board_Id, context.temp_allocator)
	append(&drawn, ..pinned)
	for b, i in shown {
		if !slice.contains(pinned, b) do inject_at(&drawn, min(i, len(drawn)), b)
	}
	clear(&shown)

	width := min(room / PIN_LIMIT, PIN_MAX_W)
	res: dui.Reorder
	if dui.reorder(ui, &res, {dir = .Row, align = .Center}, {threshold = 6}) {
		for b, i in drawn {
			on := slice.contains(pinned, b)
			amount := dui.presence_value(ui, id("pin", int(b)), on, {duration = 0.18, ease = dui.EASE_OUT})
			if !on && amount <= 0 do continue

			append(&shown, b)
			pin_chip(b, i, width, amount)
		}
	}
	if res.dragging >= 0 && !ui.drag.dropped do pin_ghost(drawn[res.dragging], width)
	if res.moved do pins_reorder(drawn, res)
}

// pin_keys opens the nth pinned board on Cmd+n.
pin_keys :: proc() {
	keys := [PIN_LIMIT]dui.Key{.N1, .N2, .N3, .N4, .N5}
	pinned := pinned_boards()
	for key, i in keys {
		if i < len(pinned) && dui.key_pressed(ui, key, {.Cmd}) do go_board(pinned[i])
	}
}

// pins_reorder numbers the pinned boards again in the order they're drawn after a drag.
@(private = "file")
pins_reorder :: proc(drawn: [dynamic]Board_Id, res: dui.Reorder) {
	order := drawn
	dui.reorder_apply(&order, res)

	check(db.begin())
	place: i64 = 0
	for b in order {
		if board(b).pinned == 0 do continue

		place += 1
		set_board_pinned(b, place)
	}
	check(db.commit())
}

@(private = "file")
pin_chip :: proc(b: Board_Id, index: int, width, amount: f32) {
	slot := dui.Box {
		width = dui.fixed(width * amount),
		padding = {FUSED, 0, 0, 0},
		opacity = max(amount, dui.MIN_OPACITY),
		clip = true,
		key = u64(b),
		transition = {properties = {.Position}, position = {duration = 0.09}},
		clickable = true,
		cursor = .Pointer,
		role = .Link,
		label = board(b).title,
	}
	if dui.reorder_item(ui, index, slot) {
		pin_face(b, width, dui.here(ui).hovered)
	}
	if dui.interact(ui, ui.last_id).clicked do go_board(b)
}

// pin_ghost is the dragged chip under the pointer.
@(private = "file")
pin_ghost :: proc(b: Board_Id, width: f32) {
	if dui.drag_preview(ui, lifted({padding = {FUSED, 0, 0, 0}}, TILT / 2)) {
		pin_face(b, width, true)
	}
}

@(private = "file")
pin_face :: proc(b: Board_Id, width: f32, hovered: bool) {
	fill: Color
	color := MUTED
	if hovered do fill = SECONDARY
	if app.screen == .Board && app.board == b {
		fill = SECONDARY
		color = FG
	}

	chip := dui.Box {
		width        = dui.fixed(width - FUSED),
		height       = dui.fixed(30),
		padding      = {TIGHT, 0, FUSED, 0},
		gap          = FUSED,
		align        = .Center,
		radius       = 8,
		fill         = fill,
		border       = BORDER,
		border_width = 1,
	}
	if dui.row(ui, chip) {
		txt(untitled(board(b).title), 13, color, .Medium, width = dui.grow())
		if width >= PIN_ROOMY_W || hovered {
			if icon_button(.Star_Filled, 22, "Unpin", size = 12).clicked do pin_toggle(b)
		}
	}
}
