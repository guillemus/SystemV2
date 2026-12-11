package systemv2

import "core:fmt"
import "core:slice"
import "libs:dui"

// Selecting several cards, with V or Shift-click, and moving them with H J K L. A list moves the
// same way. Changes show at once; Enter keeps them, Escape takes them back, and either way a
// whole move is one undo step.

@(private = "file")
Pick_Mode :: enum u8 {
	Off,
	Select,
	Move,
}

@(private = "file")
Pick :: struct {
	mode:   Pick_Mode,
	board:  Board_Id,
	cards:  [dynamic]Card_Id,
	from:   [dynamic]List_Id, // where each card was when the move began
	list:   List_Id, // the list being moved, instead of cards
	anchor: Card_Id, // the card the selection stays on
	to:     List_Id,
	index:  int,
	moves:  int,
	run:    Id, // makes the changes of one move one undo step
}

@(private = "file")
pick: Pick

pick_active :: proc() -> bool {
	return pick.mode != .Off
}

pick_moving :: proc() -> bool {
	return pick.mode == .Move
}

pick_run :: proc() -> Id {
	return pick.run
}

picked :: proc(c: Card_Id) -> bool {
	return slice.contains(pick.cards[:], c)
}

pick_moving_list :: proc(l: List_Id) -> bool {
	return pick.mode == .Move && pick.list == l
}

pick_clear :: proc() {
	pick.mode = .Off
	pick.list = 0
	clear(&pick.cards)
	clear(&pick.from)
}

pick_toggle :: proc(c: Card_Id) {
	if pick.mode == .Off {
		pick.mode = .Select
		pick.board = app.board
	}

	if at, found := slice.linear_search(pick.cards[:], c); found {
		ordered_remove(&pick.cards, at)
	} else {
		append(&pick.cards, c)
	}

	if len(pick.cards) == 0 do pick_clear()
}

// pick_ordered is the selected cards as they read on the board, list by list.
pick_ordered :: proc() -> []Card_Id {
	ordered := make([dynamic]Card_Id, context.temp_allocator)
	for l in lists_of(pick.board) {
		for c in cards_of(l) {
			if picked(c) do append(&ordered, c)
		}
	}
	return ordered[:]
}

// How many of list l's cards that aren't selected come before card c, or in all.
@(private = "file")
unpicked_before :: proc(l: List_Id, c: Card_Id = 0) -> int {
	count := 0
	for other in cards_of(l) {
		if other == c do break

		if !picked(other) do count += 1
	}
	return count
}

@(private = "file")
move_begin :: proc() {
	pick.mode = .Move
	pick.moves += 1
	pick.run = id("pick-run", pick.moves)
}

pick_move_start :: proc() {
	ordered := pick_ordered()
	if len(ordered) == 0 do return

	clear(&pick.cards)
	clear(&pick.from)
	for c in ordered {
		append(&pick.cards, c)
		append(&pick.from, card(c).list)
	}

	pick.anchor = ordered[0]
	spot, on := nav_spot()
	if on && spot.kind == .Card && picked(Card_Id(spot.id)) {
		pick.anchor = Card_Id(spot.id)
	}

	pick.to = card(pick.anchor).list
	pick.index = unpicked_before(pick.to, pick.anchor)
	move_begin()
	move_cards(pick.cards[:], pick.to, pick.index)
	nav_to_card(pick.anchor)
}

pick_list_start :: proc(l: List_Id) {
	pick_clear()
	pick.board = app.board
	pick.list = l
	move_begin()
}

pick_step :: proc(dx, dy: int) {
	lists := lists_of(pick.board)

	if pick.list != 0 {
		at := slice.linear_search(lists, pick.list) or_else 0
		target := clamp(at + dx, 0, len(lists) - 1)
		if target != at do move_list(pick.list, target)
		nav_to_list(pick.list)
		return
	}

	if dx != 0 {
		at := slice.linear_search(lists, pick.to) or_else 0
		pick.to = lists[clamp(at + dx, 0, len(lists) - 1)]
	}
	pick.index = clamp(pick.index + dy, 0, unpicked_before(pick.to))

	move_cards(pick.cards[:], pick.to, pick.index)
	nav_to_card(pick.anchor)
}

// pick_drop ends a move where it is, or a selection.
pick_drop :: proc() {
	if pick.mode == .Move {
		for from, i in pick.from {
			note_card_moved(pick.cards[i], from)
		}
	}
	pick_clear()
}

pick_cancel :: proc() {
	if pick.mode != .Move {
		pick_clear()
		return
	}

	history_cancel(pick.run)
	pick.run = 0
	if pick.list != 0 {
		nav_to_list(pick.list)
	} else {
		nav_to_card(pick.anchor)
	}
	pick_clear()
}

// pick_drag_drop puts a dragged card, and the rest of the selection it's part of, into list l.
pick_drag_drop :: proc(dragged: Card_Id, l: List_Id, index: int) {
	if !picked(dragged) {
		move_card(dragged, l, index)
		return
	}

	cards := pick_ordered()
	from := make([]List_Id, len(cards), context.temp_allocator)
	for c, i in cards {
		from[i] = card(c).list
	}

	move_cards(cards, l, index)
	for c, i in cards {
		note_card_moved(c, from[i])
	}
	pick_clear()
}

// pick_begin follows what the mouse and the rest of the app did, before the screen is drawn.
pick_begin :: proc() {
	if pick.mode == .Off do return

	if app.screen != .Board || app.board != pick.board || app.card != 0 {
		pick_drop()
		return
	}

	if pick.mode == .Select {
		#reverse for c, i in pick.cards {
			if card_gone(c) || board_of(c) != pick.board do ordered_remove(&pick.cards, i)
		}
		if len(pick.cards) == 0 do pick_clear()
	}

	if !ui.pointer.pressed[.Left] do return

	if pick.mode == .Move {
		pick_drop()
		return
	}

	// A press on a selected card may start dragging them all.
	if .Shift in ui.mods || .Cmd in ui.mods || picked(hovered_card()) do return

	for layer in ui.open_layers {
		if layer.menu do return
	}
	pick_clear()
}

pick_end_frame :: proc() {
	if pick.mode != .Move do pick.run = 0
}

// pick_hint says what the keys do while cards are selected or moving.
pick_hint :: proc() {
	if pick.mode == .Off do return

	what := "list"
	if pick.list == 0 {
		count := len(pick.cards)
		what = fmt.tprintf("%d card%s", count, count == 1 ? "" : "s")
	}

	title := fmt.tprintf("%s selected", what)
	keys := "V select  ·  Enter move  ·  Esc cancel"
	if pick.mode == .Move {
		title = fmt.tprintf("Moving %s", what)
		keys = "H J K L move  ·  Enter drop  ·  Esc cancel"
	}

	bar := dui.Box {
		position     = .Absolute,
		anchor       = {0.5, 1},
		pivot        = {0.5, 1},
		offset       = {0, -SECTION},
		height       = dui.fixed(40),
		padding      = {INSET, 0, INSET, 0},
		gap          = INSET,
		align        = .Center,
		radius       = 10,
		fill         = POPOVER,
		border       = INPUT,
		border_width = 1,
		shadow       = POP_SHADOW,
	}
	if dui.row(ui, bar) {
		txt(title, 13, FG, .Semibold)
		txt(keys, 12.5, MUTED)
	}
}
