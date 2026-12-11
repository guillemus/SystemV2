package main

import (
	"slices"
	"time"

	"github.com/egoist/mygo/ui"

	"systemv2/db"
)

// Keyboard navigation: H J K L move a selection, Enter goes a level deeper into it and Escape
// comes back out: boards, a board's lists, a list's cards, what's in a card, and typing. gg and
// G jump to the ends. On a board, o and O add below or above, yy and p copy and paste, and V
// selects (pick.go). dd deletes anywhere (delete.go), U undoes and Ctrl-R redoes.

type spotKind int

const (
	spotNone spotKind = iota
	spotBoard
	spotNewBoard
	spotArchived
	spotList
	spotAddList
	spotCard
	spotAddCard
	spotTitle
	spotLabels
	spotDescription
	spotCheck
	spotItemText
	spotAddItem
	spotAttach
	spotFile
	spotCommentBox
	spotComment
)

// spot is something the keys can select.
type spot struct {
	kind spotKind
	id   int64
}

// A selection, and where it was in its grid, to stand there if what it was on goes.
type cursor struct {
	spot     spot
	row, col int
}

const chordTime = time.Second

var nav struct {
	on     bool // the selection shows: from the first key until a click
	inside bool // among a list's cards rather than the board's lists
	boards cursor
	lists  map[BoardID]*cursor
	cards  map[ListID]*cursor // each list keeps its place
	sheet  cursor
	board  BoardID // the last seen, to tell arrivals
	card   CardID

	// What the pointer is on, for dd.
	hover, hoverList, hoverCard spot

	chord   ui.Key // the first of gg, yy or dd
	chorded time.Time
}

var (
	navShown  = ui.NewSignal(spot{}) // the selection, while it shows
	navMoves  = ui.NewSignal(1)      // so the selection scrolls into view again
	activator = map[spot]func(){}    // what Enter does where only the screen knows
)

func navReset() {
	nav.on, nav.inside = false, false
	nav.boards, nav.sheet = cursor{}, cursor{}
	nav.lists, nav.cards = map[BoardID]*cursor{}, map[ListID]*cursor{}
	nav.board, nav.card = 0, 0
	nav.hover, nav.hoverList, nav.hoverCard = spot{}, spot{}, spot{}
	nav.chord = 0
	navShown.Set(spot{})
}

func selected(s spot) func() bool {
	return func() bool { return navShown.Get() == s }
}

// reveal scrolls to el as the keys come to it.
func reveal(el ui.Element, on func() bool) {
	ui.Watch(func() int {
		if on() {
			return navMoves.Get()
		}
		return 0
	}, func(v, _ int) {
		if v != 0 {
			el.ScrollIntoView(ui.ScrollIntoViewOptions{})
		}
	})
}

func activateOn(s spot, fn func()) { activator[s] = fn }

// focusOn makes Enter on s start typing at the end of t.
func focusOn(s spot, t *ui.TextAreaElement, value *ui.Signal[string]) {
	activateOn(s, func() {
		n := len([]rune(value.Peek()))
		t.SetTextSelection(n, n)
		t.Focus()
	})
}

func hovering(s spot) func(bool) {
	return func(in bool) {
		p := &nav.hover
		switch s.kind {
		case spotList:
			p = &nav.hoverList
		case spotCard:
			p = &nav.hoverCard
		}
		if in {
			*p = s
		} else if *p == s {
			*p = spot{}
		}
	}
}

func navSync() {
	if !nav.on {
		navShown.Set(spot{})
		return
	}
	c, _ := current()
	navShown.Set(c.spot)
}

func navHide() {
	nav.on = false
	navSync()
}

// navArrive follows where the app went.
func navArrive(p Place) {
	var b BoardID
	if p.Screen == db.ScreenBoard {
		b = p.Board
	}
	if b != 0 && b != nav.board {
		nav.inside = false
		nav.boards.spot = spot{spotBoard, int64(b)}
	}
	// A card opened by any means is where the keys carry on from.
	if p.Card != 0 && p.Card != nav.card {
		l := card(p.Card).List
		nav.inside = true
		nav.lists[b] = &cursor{spot: spot{spotList, int64(l)}}
		nav.cards[l] = &cursor{spot: spot{spotCard, int64(p.Card)}}
		nav.sheet = cursor{}
	}
	nav.board, nav.card = b, p.Card
	navSync()
}

// navTarget is what the keys are on, or the pointer while they're not showing.
func navTarget() spot {
	if nav.on {
		c, _ := current()
		return c.spot
	}
	p := at.Peek()
	if p.Screen == db.ScreenBoard && p.Card == 0 {
		if c := CardID(nav.hoverCard.id); c != 0 && !cardGone(c) && boardOf(c) == p.Board {
			return nav.hoverCard
		}
		if l := ListID(nav.hoverList.id); l != 0 && slices.Contains(listsOf(p.Board), l) {
			return nav.hoverList
		}
		return spot{}
	}
	return nav.hover
}

// navToList and navToCard put the keys on something that was just moved or made.
func navToList(l ListID) {
	nav.on, nav.inside = true, false
	nav.lists[at.Peek().Board] = &cursor{spot: spot{spotList, int64(l)}}
	navMoved()
}

func navToCard(c CardID) {
	l := card(c).List
	nav.on, nav.inside = true, true
	nav.lists[at.Peek().Board] = &cursor{spot: spot{spotList, int64(l)}}
	nav.cards[l] = &cursor{spot: spot{spotCard, int64(c)}}
	navMoved()
}

func navMoved() {
	navSync()
	navMoves.Set(navMoves.Peek() + 1)
}

// chord is true on the second press of a key pressed twice.
func chord(key ui.Key) bool {
	if nav.chord == key && time.Since(nav.chorded) < chordTime {
		nav.chord = 0
		return true
	}
	nav.chord, nav.chorded = key, time.Now()
	return false
}

type act int

const (
	actLeft act = iota
	actRight
	actUp
	actDown
	actEnter
	actFirst
	actLast
	actPick
	actAddBelow
	actAddAbove
	actCopy
	actPaste
	actDelete
)

// What was last clicked would otherwise take Enter.
func navGrab() {
	if focusSink.Valid() {
		focusSink.Focus(ui.FocusOptions{PreventScroll: true})
	}
}

func navKey(a act) {
	p := at.Peek()
	if searching.Peek() || labelsOpen.Peek().card != 0 {
		return
	}
	if viewing.Peek() != 0 {
		switch a {
		case actLeft:
			viewerStep(-1)
		case actRight:
			viewerStep(1)
		case actDelete:
			deletePressed()
		}
		return
	}
	onBoard := p.Screen == db.ScreenBoard && p.Card == 0
	if !onBoard && a >= actPick && a <= actPaste {
		return
	}

	// Another key in between breaks a pair.
	nav.chord = 0
	navGrab()

	if pickMoving() {
		switch a {
		case actLeft:
			pickStep(-1, 0)
		case actRight:
			pickStep(1, 0)
		case actUp:
			pickStep(0, -1)
		case actDown:
			pickStep(0, 1)
		case actEnter:
			pickDrop()
		}
		return
	}

	// Before the cursor shows, as dd also works on what's under the pointer.
	if a == actDelete {
		deletePressed()
		navSync()
		return
	}

	// Cards picked with the mouse move on Enter, wherever the keys are.
	if a == actEnter && pickActive() {
		pickMoveStart()
		return
	}

	// The first key only shows where you are.
	if !nav.on {
		nav.on = true
		navMoved()
		return
	}

	c, grid := current()
	dx, dy := 0, 0
	switch a {
	case actLeft:
		dx = -1
	case actRight:
		dx = 1
	case actUp:
		dy = -1
	case actDown:
		dy = 1
	case actEnter:
		activate(c.spot)
		navMoved()
		return
	case actFirst, actLast:
		jump(c, grid, a == actLast)
		navMoved()
		return
	case actPick:
		switch c.spot.kind {
		case spotCard:
			pickToggle(CardID(c.spot.id))
		case spotList:
			pickListStart(ListID(c.spot.id))
		}
		return
	case actAddBelow:
		addAt(c.spot, 1)
		return
	case actAddAbove:
		addAt(c.spot, 0)
		return
	case actCopy:
		clipCopy()
		return
	case actPaste:
		clipPaste()
		return
	}

	if onBoard && nav.inside && dx != 0 {
		// Across the lists, to where each was left.
		move(listCursor(p.Board), listsGrid(p.Board, false), dx, 0)
	} else {
		move(c, grid, dx, dy)
	}
	navMoved()
}

// jump goes to the first or last thing, passing over the buttons that add more.
func jump(c *cursor, grid [][]spot, last bool) {
	for _, row := range grid {
		for _, s := range row {
			if s.kind == spotAddList || s.kind == spotAddCard {
				continue
			}
			c.spot = s
			if !last {
				settle(c, grid)
				return
			}
		}
	}
	settle(c, grid)
}

// addAt starts a new card or list next to the selected one: after is 1, before is 0.
func addAt(s spot, after int) {
	b := at.Peek().Board
	switch s.kind {
	case spotCard:
		l := card(CardID(s.id)).List
		startCard(l, max(slices.Index(cardsOf(l), CardID(s.id)), 0)+after)
	case spotAddCard:
		startCard(ListID(s.id), -1)
	case spotList:
		startList(max(slices.Index(listsOf(b), ListID(s.id)), 0) + after)
	case spotAddList:
		startList(len(listsOf(b)))
	}
}

func stepOut() {
	p := at.Peek()
	switch {
	case searching.Peek():
		closeSearch()
	case labelsOpen.Peek().card != 0:
		closeLabels()
	case viewing.Peek() != 0:
		viewing.Set(0)
	case pickActive():
		pickCancel()
	case p.Card != 0:
		closeCard()
	case cardComposer.Peek().list != 0 || listComposer.Peek().open:
		cardComposer.Set(cardComposerState{})
		listComposer.Set(listComposerState{})
		blur()
	case p.Screen == db.ScreenBoard:
		if nav.inside {
			nav.inside = false
		} else {
			goBoards()
		}
	case p.Screen == db.ScreenArchived:
		goBoards()
	default:
		return
	}
	nav.on = true
	navMoved()
}

func activate(s spot) {
	switch s.kind {
	case spotBoard:
		goBoard(BoardID(s.id))
	case spotNewBoard:
		startBoard()
	case spotArchived:
		goArchived()
	case spotList:
		nav.inside = true
	case spotAddList:
		startList(len(listsOf(at.Peek().Board)))
	case spotCard:
		openCard(CardID(s.id))
	case spotAddCard:
		startCard(ListID(s.id), -1)
	case spotCheck:
		setItemDone(s.id, !item(s.id).Done)
	case spotItemText:
		editItem(s.id)
	case spotAddItem:
		startItem()
	case spotAttach:
		showAttachPanel()
	case spotFile:
		openFile(s.id)
	case spotComment:
		commentEditing.Set(s.id)
	default:
		if fn := activator[s]; fn != nil {
			fn()
		}
	}
}

func listCursor(b BoardID) *cursor {
	if nav.lists[b] == nil {
		nav.lists[b] = &cursor{}
	}
	return nav.lists[b]
}

// current is the cursor the keys move now and what it moves over.
func current() (c *cursor, grid [][]spot) {
	p := at.Peek()
	switch {
	case p.Card != 0:
		c, grid = &nav.sheet, sheetGrid(p.Card)
	case p.Screen == db.ScreenBoard:
		c, grid = listCursor(p.Board), listsGrid(p.Board, true)
		settle(c, grid)
		if c.spot.kind != spotList {
			nav.inside = false
		}
		if nav.inside {
			l := ListID(c.spot.id)
			if nav.cards[l] == nil {
				nav.cards[l] = &cursor{}
			}
			c, grid = nav.cards[l], cardsGrid(l)
		}
	default:
		c, grid = &nav.boards, boardsGrid()
	}
	settle(c, grid)
	return c, grid
}

func settle(c *cursor, grid [][]spot) {
	for y, row := range grid {
		for x, s := range row {
			if s == c.spot {
				c.row, c.col = y, x
				return
			}
		}
	}
	c.row = min(max(c.row, 0), len(grid)-1)
	c.col = min(max(c.col, 0), len(grid[c.row])-1)
	c.spot = grid[c.row][c.col]
}

func move(c *cursor, grid [][]spot, dx, dy int) {
	settle(c, grid)
	y := min(max(c.row+dy, 0), len(grid)-1)
	x := min(max(c.col+dx, 0), len(grid[y])-1)
	*c = cursor{grid[y][x], y, x}
}

// Three tiles a row, as the Boards screen lays them out.
func boardsGrid() [][]spot {
	var tiles []spot
	for _, b := range liveBoards() {
		tiles = append(tiles, spot{spotBoard, int64(b)})
	}
	tiles = append(tiles, spot{kind: spotNewBoard})
	grid := slices.Collect(slices.Chunk(tiles, 3))
	return append(grid, []spot{{kind: spotArchived}})
}

func listsGrid(b BoardID, add bool) [][]spot {
	var row []spot
	for _, l := range listsOf(b) {
		row = append(row, spot{spotList, int64(l)})
	}
	if add || len(row) == 0 {
		row = append(row, spot{kind: spotAddList})
	}
	return [][]spot{row}
}

func cardsGrid(l ListID) [][]spot {
	var grid [][]spot
	for _, c := range cardsOf(l) {
		grid = append(grid, []spot{{spotCard, int64(c)}})
	}
	return append(grid, []spot{{spotAddCard, int64(l)}})
}

// The card sheet's rows, top to bottom.
func sheetGrid(c CardID) [][]spot {
	n := int64(c)
	grid := [][]spot{{{spotTitle, n}}, {{spotLabels, n}}, {{spotDescription, n}}}
	for _, it := range itemsOf(c) {
		grid = append(grid, []spot{{spotCheck, it}, {spotItemText, it}})
	}
	grid = append(grid, []spot{{spotAddItem, n}}, []spot{{spotAttach, n}})
	for _, f := range filesOf(c) {
		grid = append(grid, []spot{{spotFile, f}})
	}
	grid = append(grid, []spot{{spotCommentBox, n}})
	for _, e := range eventsOf(c) {
		if event(e).Kind == db.Comment {
			grid = append(grid, []spot{{spotComment, e}})
		}
	}
	return grid
}

// navShortcuts are the plain keys, which a field being typed in takes first.
func navShortcuts() {
	on := func(mods ui.Modifiers, key ui.Key, a act) {
		ui.Shortcut(mods, key, func() { navKey(a) })
	}
	twice := func(key ui.Key, a act) {
		ui.Shortcut(0, key, func() {
			if chord(key) {
				navKey(a)
			}
		})
	}
	on(0, ui.KeyH, actLeft)
	on(0, ui.KeyL, actRight)
	on(0, ui.KeyK, actUp)
	on(0, ui.KeyJ, actDown)
	on(0, ui.KeyEnter, actEnter)
	on(ui.Shift, ui.KeyG, actLast)
	twice(ui.KeyG, actFirst)
	twice(ui.KeyD, actDelete)
	twice(ui.KeyY, actCopy)
	on(0, ui.KeyV, actPick)
	on(ui.Shift, ui.KeyV, actPick)
	on(0, ui.KeyO, actAddBelow)
	on(ui.Shift, ui.KeyO, actAddAbove)
	on(0, ui.KeyP, actPaste)
	ui.Shortcut(0, ui.KeyLeft, func() {
		if viewing.Peek() != 0 {
			viewerStep(-1)
		}
	})
	ui.Shortcut(0, ui.KeyRight, func() {
		if viewing.Peek() != 0 {
			viewerStep(1)
		}
	})
	ui.Shortcut(0, ui.KeyEscape, stepOut)
	ui.Shortcut(0, ui.KeyU, func() {
		if !searching.Peek() && labelsOpen.Peek().card == 0 {
			undo()
		}
	})
	ui.Shortcut(ui.Ctrl, ui.KeyR, func() {
		if !searching.Peek() && labelsOpen.Peek().card == 0 {
			redo()
		}
	})
}
