package systemv2

import "app:db"
import "core:slice"
import "libs:dui"

// Up to five boards pinned to the top bar, in the order they were pinned.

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
	for b in drawn {
		on := slice.contains(pinned, b)
		amount := dui.presence_value(ui, id("pin", int(b)), on, {duration = 0.18, ease = dui.EASE_OUT})
		if !on && amount <= 0 do continue

		append(&shown, b)
		pin_chip(b, width, amount)
	}
}

@(private = "file")
pin_chip :: proc(b: Board_Id, width, amount: f32) {
	slot := dui.Box {
		width   = dui.fixed(width * amount),
		padding = {FUSED, 0, 0, 0},
		opacity = max(amount, dui.MIN_OPACITY),
		clip    = true,
		key     = u64(b),
	}
	if dui.box(ui, slot) {
		current := app.screen == .Board && app.board == b
		fill: Color
		color := MUTED
		if current {
			fill = SECONDARY
			color = FG
		}

		chip := dui.Box {
			width = dui.fixed(width - FUSED),
			height = dui.fixed(30),
			padding = {TIGHT, 0, FUSED, 0},
			gap = FUSED,
			align = .Center,
			radius = 8,
			fill = fill,
			border = BORDER,
			border_width = 1,
			hover = {fill = SECONDARY},
			clickable = true,
			cursor = .Pointer,
			role = .Link,
			label = board(b).title,
		}
		if dui.row(ui, chip) {
			chip_id := dui.current_id(ui)
			txt(untitled(board(b).title), 13, color, .Medium, width = dui.grow())
			if width >= PIN_ROOMY_W || dui.here(ui).hovered {
				if icon_button(.Star_Filled, 22, "Unpin", size = 12).clicked do pin_toggle(b)
			}
			if dui.interact(ui, chip_id).clicked do go_board(b)
		}
	}
}
