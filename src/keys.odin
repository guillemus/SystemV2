package systemv2

import "core:slice"
import "libs:dui"

// Keyboard navigation: H J K L move a selection, Enter goes a level deeper
// into it and Escape comes back out: boards, a board's lists, a list's cards,
// what's in a card, and typing.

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
	Check,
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
	on:     bool, // the selection shows: from the first key until a click
	inside: bool, // among a list's cards rather than the board's lists
	reveal: bool, // scroll to the selection as it's drawn
	sel:    Spot,
	boards: Cursor,
	lists:  map[Board_Id]Cursor,
	cards:  map[List_Id]Cursor, // each list keeps its place
	sheet:  Cursor,
	board:  Board_Id, // last frame's, to see arrivals
	card:   Card_Id,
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

// nav_keys runs last, so an open menu or field takes its keys first.
nav_keys :: proc() {
	nav.reveal = false
	if editing_id() != 0 do return
	if dui.key_pressed(ui, .Escape) {
		step_out()
		return
	}
	if app.search || app.labels_for != 0 || app.viewer != 0 do return
	for layer in ui.open_layers do if layer.menu do return

	dx, dy: int
	enter := false
	switch {
	case dui.key_pressed(ui, .H):
		dx = -1
	case dui.key_pressed(ui, .L):
		dx = 1
	case dui.key_pressed(ui, .K):
		dy = -1
	case dui.key_pressed(ui, .J):
		dy = 1
	case dui.key_pressed(ui, .Enter):
		enter = true
	case:
		return
	}
	// What was last clicked would otherwise take Enter.
	dui.blur(ui)
	dui.wake(ui, ui.time + 0.01)
	nav.reveal = true
	// The first key only shows where you are.
	if !nav.on {
		nav.on = true
		return
	}
	c, grid := current()
	switch {
	case enter:
		activate(c.spot)
	case app.card == 0 && app.screen == .Board && nav.inside && dx != 0:
		// Across the lists, to where each was left.
		l := &nav.lists[app.board]
		move(l, lists_grid(app.board, add = false), dx, 0)
	case:
		move(c, grid, dx, dy)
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
	case .Check:
		set_item_done(s.id, !item(s.id).done)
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
	for it in items_of(c) do append(&grid, spots({.Check, it}, {.Item_Text, it}))
	append(&grid, spots({.Add_Item, n}), spots({.Attach, n}))
	for f in files_of(c) do append(&grid, spots({.File, f}))
	append(&grid, spots({.Comment_Box, n}))
	for e in events_of(c) do if event(e).kind == .Comment do append(&grid, spots({.Comment, e}))
	return grid[:]
}
