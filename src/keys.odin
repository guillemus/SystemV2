package systemv2

import "core:slice"
import "libs:dui"

// Keyboard navigation: H J K L move a selection, Enter goes a level deeper
// into it and Escape comes back out: boards, a board's lists, a list's cards,
// what's in a card, and typing. Space marks a card or item done. gg and G jump
// to the ends. On a board, o and O add below or above, yy and p copy and
// paste, and V selects (pick.odin). dd deletes anywhere (delete.odin), U
// undoes and Ctrl-R redoes.

Spot_Kind :: enum u8 {
	None,
	Board,
	New_Board,
	Archived,
	List,
	Add_List,
	Card,
	Add_Card,
	Title,
	Labels,
	Description,
	Item_Text,
	Add_Item,
	Attach,
	File,
	Comment_Box,
	Comment,
}

// Spot is something the keys can select.
Spot :: struct {
	kind: Spot_Kind,
	id:   int,
}

// A selection, and where it was in its grid, to stand there if what it was
// on goes.
@(private = "file")
Cursor :: struct {
	spot:     Spot,
	row, col: int,
}

@(private = "file")
Grid :: [][]Spot

@(private = "file")
Nav :: struct {
	on:      bool, // the selection shows: from the first key until a click
	inside:  bool, // among a list's cards rather than the board's lists
	reveal:  bool, // scroll to the selection as it's drawn
	sel:     Spot,
	boards:  Cursor,
	lists:   map[Board_Id]Cursor,
	cards:   map[List_Id]Cursor, // each list keeps its place
	sheet:   Cursor,
	board:   Board_Id, // last frame's, to see arrivals
	card:    Card_Id,
	hover:   Spot, // what the pointer is on, where only drawing it can tell
	chord:   dui.Key, // the first of gg, yy or dd
	chorded: f64, // when it was pressed
}

@(private = "file")
CHORD_TIME :: 1.0

@(private = "file")
Act :: enum u8 {
	Left,
	Right,
	Up,
	Down,
	Enter,
	Toggle,
	First,
	Last,
	Pick,
	Add_Below,
	Add_Above,
	Copy,
	Paste,
	Delete,
}

@(private = "file")
nav: Nav

// Where the card's Labels button was drawn, for its picker to open at.
labels_button: Id

selected :: proc(kind: Spot_Kind, n: int = 0) -> bool {
	return nav.on && nav.sel == {kind, n}
}

// show_selected scrolls to the box just drawn when the keys have moved to it.
show_selected :: proc(on: bool) {
	if on && nav.reveal do dui.scroll_into_view(ui, ui.last_id)
}

// nav_begin follows what the mouse and the rest of the app did, before the
// screen is drawn.
nav_begin :: proc() {
	nav.hover = {}
	if ui.pointer.pressed[.Left] || ui.pointer.pressed[.Right] do nav.on = false
	b := app.screen == .Board ? app.board : 0
	if b != 0 && b != nav.board {
		nav.inside = false
		nav.boards.spot = {.Board, int(b)}
	}
	// A card opened by any means is where the keys carry on from.
	if app.card != 0 && app.card != nav.card {
		l := card(app.card).list
		nav.inside = true
		nav.lists[b] = {
			spot = {.List, int(l)},
		}
		nav.cards[l] = {
			spot = {.Card, int(app.card)},
		}
		nav.sheet = {}
	}
	nav.board, nav.card = b, app.card
	c, _ := current()
	nav.sel = c.spot
}

nav_spot :: proc() -> (Spot, bool) {
	return nav.sel, nav.on
}

nav_hover :: proc(kind: Spot_Kind, n: int) {
	nav.hover = {kind, n}
}

// nav_target is what the keys are on, or the pointer while they're not showing.
nav_target :: proc() -> Spot {
	if nav.on do return nav.sel

	if app.screen == .Board && app.card == 0 {
		if c := hovered_card(); c != 0 do return {.Card, int(c)}
		if l := hovered_list(); l != 0 do return {.List, int(l)}
		return {}
	}
	return nav.hover
}

// nav_to_list and nav_to_card put the keys on something that was just moved or made.
nav_to_list :: proc(l: List_Id) {
	nav.on = true
	nav.reveal = true
	nav.inside = false
	nav.lists[app.board] = {
		spot = {.List, int(l)},
	}
	nav.sel = {.List, int(l)}
	dui.wake(ui, ui.time + 0.01)
}

nav_to_card :: proc(c: Card_Id) {
	l := card(c).list
	nav_to_list(l)
	nav.inside = true
	nav.cards[l] = {
		spot = {.Card, int(c)},
	}
	nav.sel = {.Card, int(c)}
}

// chord is true on the second press of a key pressed twice.
@(private = "file")
chord :: proc(key: dui.Key) -> bool {
	if nav.chord == key && ui.time - nav.chorded < CHORD_TIME {
		nav.chord = {}
		return true
	}
	nav.chord = key
	nav.chorded = ui.time
	return false
}

@(private = "file")
read_act :: proc() -> (act: Act, ok: bool) {
	on_board := app.screen == .Board && app.card == 0

	switch {
	case dui.key_pressed(ui, .H):
		return .Left, true
	case dui.key_pressed(ui, .L):
		return .Right, true
	case dui.key_pressed(ui, .K):
		return .Up, true
	case dui.key_pressed(ui, .J):
		return .Down, true
	case dui.key_pressed(ui, .Enter):
		return .Enter, true
	case dui.key_pressed(ui, .Space):
		return .Toggle, true
	case dui.key_pressed(ui, .G, {.Shift}):
		return .Last, true
	case dui.key_pressed(ui, .G):
		return .First, chord(.G)
	case dui.key_pressed(ui, .D):
		return .Delete, chord(.D)
	case !on_board:
		return {}, false
	case dui.key_pressed(ui, .V), dui.key_pressed(ui, .V, {.Shift}):
		return .Pick, true
	case dui.key_pressed(ui, .O):
		return .Add_Below, true
	case dui.key_pressed(ui, .O, {.Shift}):
		return .Add_Above, true
	case dui.key_pressed(ui, .Y):
		return .Copy, chord(.Y)
	case dui.key_pressed(ui, .P):
		return .Paste, true
	}
	return {}, false
}

// nav_keys runs last, so an open menu or field takes its keys first.
nav_keys :: proc() {
	nav.reveal = false
	if editing_id() != 0 || app.moving.list != 0 do return

	if dui.key_pressed(ui, .Escape) {
		step_out()
		return
	}

	if app.search || app.labels_for != 0 do return

	for layer in ui.open_layers {
		if layer.menu do return
	}

	if dui.key_pressed(ui, .U) {
		history_undo()
		dui.wake(ui, ui.time + 0.01)
		return
	}
	if dui.key_pressed(ui, .R, {.Ctrl}) {
		history_redo()
		dui.wake(ui, ui.time + 0.01)
		return
	}

	if app.viewer != 0 {
		if dui.key_pressed(ui, .D) && chord(.D) {
			delete_pressed()
			dui.wake(ui, ui.time + 0.01)
		}
		return
	}

	// Selected text on a card is copied as text.
	if .Copy not_in dui.edit_commands(ui) && dui.key_pressed(ui, .C, {.Cmd}) {
		clip_copy()
		return
	}
	if app.card == 0 && dui.key_pressed(ui, .V, {.Cmd}) {
		clip_paste()
		return
	}

	act, ok := read_act()
	if !ok do return

	// Another key in between breaks a pair.
	nav.chord = {}

	// What was last clicked would otherwise take Enter.
	dui.blur(ui)
	dui.wake(ui, ui.time + 0.01)
	nav.reveal = true

	if pick_moving() {
		#partial switch act {
		case .Left:
			pick_step(-1, 0)
		case .Right:
			pick_step(1, 0)
		case .Up:
			pick_step(0, -1)
		case .Down:
			pick_step(0, 1)
		case .Enter:
			pick_drop()
		}
		return
	}

	// Before the cursor shows, as dd also works on what's under the pointer.
	if act == .Delete {
		nav.reveal = nav.on
		delete_pressed()
		return
	}

	// Like dd, Space also works on what's under the pointer.
	if act == .Toggle {
		nav.reveal = nav.on
		toggle_done(nav_target())
		return
	}

	// Cards picked with the mouse move on Enter, wherever the keys are.
	if act == .Enter && pick_active() {
		pick_move_start()
		return
	}

	// The first key only shows where you are.
	if !nav.on {
		nav.on = true
		return
	}

	c, grid := current()
	dx, dy: int
	switch act {
	case .Left:
		dx = -1
	case .Right:
		dx = 1
	case .Up:
		dy = -1
	case .Down:
		dy = 1
	case .Enter:
		activate(c.spot)
		return
	case .Toggle:
		return
	case .First:
		jump(c, grid, last = false)
		return
	case .Last:
		jump(c, grid, last = true)
		return
	case .Pick:
		if c.spot.kind == .Card do pick_toggle(Card_Id(c.spot.id))
		if c.spot.kind == .List do pick_list_start(List_Id(c.spot.id))
		return
	case .Add_Below:
		add_at(c.spot, 1)
		return
	case .Add_Above:
		add_at(c.spot, 0)
		return
	case .Copy:
		clip_copy()
		return
	case .Paste:
		clip_paste()
		return
	case .Delete:
		return
	}

	if app.card == 0 && app.screen == .Board && nav.inside && dx != 0 {
		// Across the lists, to where each was left.
		l := &nav.lists[app.board]
		move(l, lists_grid(app.board, add = false), dx, 0)
	} else {
		move(c, grid, dx, dy)
	}
}

// jump goes to the first or last thing, passing over the buttons that add more.
@(private = "file")
jump :: proc(c: ^Cursor, grid: Grid, last: bool) {
	for row in grid {
		for spot in row {
			if spot.kind == .Add_List || spot.kind == .Add_Card do continue

			c.spot = spot
			if !last {
				settle(c, grid)
				return
			}
		}
	}
	settle(c, grid)
}

// add_at starts a new card or list next to the selected one: after is 1, before is 0.
@(private = "file")
add_at :: proc(spot: Spot, after: int) {
	#partial switch spot.kind {
	case .Card:
		l := card(Card_Id(spot.id)).list
		at := slice.linear_search(cards_of(l), Card_Id(spot.id)) or_else 0
		start_card(l, at + after)
	case .Add_Card:
		start_card(List_Id(spot.id))
	case .List:
		at := slice.linear_search(lists_of(app.board), List_Id(spot.id)) or_else 0
		start_list(at + after)
	case .Add_List:
		start_list(len(lists_of(app.board)))
	}
}

@(private = "file")
step_out :: proc() {
	switch {
	case app.search:
		close_search()
	case app.labels_for != 0:
		app.labels_for = 0
	case app.viewer != 0:
		app.viewer = 0
	case pick_active():
		pick_cancel()
	case app.card != 0:
		close_card()
	case app.adding_card != 0 || app.adding_list:
		app.adding_card, app.adding_list = 0, false
	case app.screen == .Board:
		if nav.inside do nav.inside = false
		else do go_boards()
	case app.screen == .Archived:
		go_boards()
	case:
		return
	}
	nav.on, nav.reveal = true, true
	dui.wake(ui, ui.time + 0.01)
}

@(private = "file")
activate :: proc(s: Spot) {
	switch s.kind {
	case .None:
	case .Board:
		go_board(Board_Id(s.id))
	case .New_Board:
		start_board()
	case .Archived:
		go_archived()
	case .List:
		nav.inside = true
	case .Add_List:
		start_list(len(lists_of(app.board)))
	case .Card:
		open_card(Card_Id(s.id))
	case .Add_Card:
		start_card(List_Id(s.id))
	case .Title:
		focus_field(id("card-title", s.id))
	case .Labels:
		open_labels(app.card, dui.interact(ui, labels_button).rect)
	case .Description:
		focus_field(id("card-desc", s.id))
	case .Item_Text:
		edit_item(s.id)
	case .Add_Item:
		start_item(Card_Id(s.id))
	case .Attach:
		show_attach_panel()
	case .File:
		open_file(s.id)
	case .Comment_Box:
		focus_field(id("comment", s.id))
	case .Comment:
		edit_comment(s.id)
	}
}

@(private = "file")
toggle_done :: proc(s: Spot) {
	#partial switch s.kind {
	case .Card:
		c := Card_Id(s.id)
		set_card_completed(c, card(c).completed == 0)
	case .Item_Text:
		set_item_done(s.id, !item(s.id).done)
	}
}

// current is the cursor the keys move now and what it moves over.
@(private = "file")
current :: proc() -> (c: ^Cursor, grid: Grid) {
	switch {
	case app.card != 0:
		c, grid = &nav.sheet, sheet_grid(app.card)
	case app.screen == .Board:
		b := app.board
		if b not_in nav.lists do nav.lists[b] = {}
		c, grid = &nav.lists[b], lists_grid(b, add = true)
		settle(c, grid)
		if c.spot.kind != .List do nav.inside = false
		if nav.inside {
			l := List_Id(c.spot.id)
			if l not_in nav.cards do nav.cards[l] = {}
			c, grid = &nav.cards[l], cards_grid(l)
		}
	case:
		c, grid = &nav.boards, boards_grid()
	}
	settle(c, grid)
	return
}

@(private = "file")
settle :: proc(c: ^Cursor, grid: Grid) {
	for r, y in grid do for s, x in r {
		if s == c.spot {
			c.row, c.col = y, x
			return
		}
	}
	c.row = clamp(c.row, 0, len(grid) - 1)
	c.col = clamp(c.col, 0, len(grid[c.row]) - 1)
	c.spot = grid[c.row][c.col]
}

@(private = "file")
move :: proc(c: ^Cursor, grid: Grid, dx, dy: int) {
	settle(c, grid)
	y := clamp(c.row + dy, 0, len(grid) - 1)
	x := clamp(c.col + dx, 0, len(grid[y]) - 1)
	c^ = {grid[y][x], y, x}
}

@(private = "file")
spots :: proc(s: ..Spot) -> []Spot {
	return slice.clone(s, context.temp_allocator)
}

// Three tiles a row, as the Boards screen lays them out.
@(private = "file")
boards_grid :: proc() -> Grid {
	tiles := make([dynamic]Spot, context.temp_allocator)
	for b in boards_live() do append(&tiles, Spot{.Board, int(b)})
	append(&tiles, Spot{.New_Board, 0})
	grid := make([dynamic][]Spot, context.temp_allocator)
	for i := 0; i < len(tiles); i += 3 do append(&grid, tiles[i:min(i + 3, len(tiles))])
	append(&grid, spots({.Archived, 0}))
	return grid[:]
}

@(private = "file")
lists_grid :: proc(b: Board_Id, add: bool) -> Grid {
	row := make([dynamic]Spot, context.temp_allocator)
	for l in lists_of(b) do append(&row, Spot{.List, int(l)})
	if add || len(row) == 0 do append(&row, Spot{.Add_List, 0})
	return slice.clone([][]Spot{row[:]}, context.temp_allocator)
}

@(private = "file")
cards_grid :: proc(l: List_Id) -> Grid {
	grid := make([dynamic][]Spot, context.temp_allocator)
	for c in cards_of(l) do append(&grid, spots({.Card, int(c)}))
	append(&grid, spots({.Add_Card, int(l)}))
	return grid[:]
}

// The card sheet's rows, top to bottom.
@(private = "file")
sheet_grid :: proc(c: Card_Id) -> Grid {
	n := int(c)
	grid := make([dynamic][]Spot, context.temp_allocator)
	append(&grid, spots({.Title, n}), spots({.Labels, n}), spots({.Description, n}))
	for it in items_of(c) do append(&grid, spots({.Item_Text, it}))
	append(&grid, spots({.Add_Item, n}), spots({.Attach, n}))
	for f in files_of(c) do append(&grid, spots({.File, f}))
	append(&grid, spots({.Comment_Box, n}))
	for e in events_of(c) do if event(e).kind == .Comment do append(&grid, spots({.Comment, e}))
	return grid[:]
}
