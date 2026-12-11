package main

import (
	"fmt"
	"slices"

	s "github.com/egoist/mygo/style"
	"github.com/egoist/mygo/ui"

	"systemv2/db"
)

// Selecting several cards, with V or Shift-click, and moving them with H J K L. A list moves the
// same way. Changes show at once; Enter keeps them, Escape takes them back, and either way a
// whole move is one undo step.

type pickMode int

const (
	pickOff pickMode = iota
	pickSelect
	pickMove
)

var pick struct {
	mode   pickMode
	board  BoardID
	cards  []CardID
	from   []ListID // where each card was when the move began
	list   ListID   // the list being moved, instead of cards
	anchor CardID   // the card the selection stays on
	to     ListID
	index  int
	moves  int
	run    string // makes the changes of one move one undo step
}

var pickRev = ui.NewSignal(0)

func pickChanged() { pickRev.Set(pickRev.Peek() + 1) }

func pickActive() bool { return pick.mode != pickOff }

func pickMoving() bool { return pick.mode == pickMove }

func pickRun() string { return pick.run }

func picked(c CardID) bool {
	pickRev.Get()
	return slices.Contains(pick.cards, c)
}

func pickMovingList(l ListID) bool {
	pickRev.Get()
	return pick.mode == pickMove && pick.list == l
}

func pickClear() {
	if pick.mode == pickOff {
		return
	}
	pick.mode, pick.list, pick.run = pickOff, 0, ""
	pick.cards, pick.from = nil, nil
	pickChanged()
}

func pickToggle(c CardID) {
	if pick.mode == pickOff {
		pick.mode, pick.board = pickSelect, at.Peek().Board
	}
	if i := slices.Index(pick.cards, c); i >= 0 {
		pick.cards = slices.Delete(pick.cards, i, i+1)
	} else {
		pick.cards = append(pick.cards, c)
	}
	if len(pick.cards) == 0 {
		pickClear()
	}
	pickChanged()
}

// pickedInOrder is the selected cards as they read on the board, list by list.
func pickedInOrder() []CardID {
	pickRev.Get()
	var ordered []CardID
	if len(pick.cards) == 0 {
		return nil
	}
	for _, l := range listsOf(pick.board) {
		for _, c := range cardsOf(l) {
			if slices.Contains(pick.cards, c) {
				ordered = append(ordered, c)
			}
		}
	}
	return ordered
}

// How many of list l's cards that aren't selected come before card c, or in all for 0.
func unpickedBefore(l ListID, c CardID) (n int) {
	for _, other := range cardsOf(l) {
		if other == c {
			break
		}
		if !slices.Contains(pick.cards, other) {
			n++
		}
	}
	return n
}

func moveBegin() {
	commit("")
	pick.mode = pickMove
	pick.moves++
	pick.run = fmt.Sprintf("pick-%d", pick.moves)
	pickChanged()
}

func pickMoveStart() {
	ordered := pickedInOrder()
	if len(ordered) == 0 {
		return
	}
	pick.cards, pick.from = ordered, nil
	for _, c := range ordered {
		pick.from = append(pick.from, card(c).List)
	}

	pick.anchor = ordered[0]
	if s := navShown.Peek(); s.kind == spotCard && slices.Contains(ordered, CardID(s.id)) {
		pick.anchor = CardID(s.id)
	}
	pick.to = card(pick.anchor).List
	pick.index = unpickedBefore(pick.to, pick.anchor)
	moveBegin()
	moveCards(pick.cards, pick.to, pick.index)
	navToCard(pick.anchor)
}

func pickListStart(l ListID) {
	pickClear()
	pick.board, pick.list = at.Peek().Board, l
	moveBegin()
}

func pickStep(dx, dy int) {
	lists := listsOf(pick.board)

	if pick.list != 0 {
		i := max(slices.Index(lists, pick.list), 0)
		if target := min(max(i+dx, 0), len(lists)-1); target != i {
			moveList(pick.list, target)
		}
		navToList(pick.list)
		return
	}

	if dx != 0 {
		i := max(slices.Index(lists, pick.to), 0)
		pick.to = lists[min(max(i+dx, 0), len(lists)-1)]
	}
	pick.index = min(max(pick.index+dy, 0), unpickedBefore(pick.to, 0))
	moveCards(pick.cards, pick.to, pick.index)
	navToCard(pick.anchor)
}

// pickDrop ends a move where it is, or a selection.
func pickDrop() {
	if pick.mode == pickMove {
		run := pick.run
		for i, from := range pick.from {
			noteCardMoved(pick.cards[i], from)
		}
		commit(run)
	}
	pickClear()
}

func pickCancel() {
	if pick.mode != pickMove {
		pickClear()
		return
	}
	cancelRun(pick.run)
	if pick.list != 0 {
		navToList(pick.list)
	} else {
		navToCard(pick.anchor)
	}
	pickClear()
}

// dropCard puts a dragged card, and the rest of the selection it's part of, into list l.
func dropCard(dragged CardID, l ListID, index int) {
	draggingCard.Set(cardDragState{})
	if !slices.Contains(pick.cards, dragged) {
		moveCard(dragged, l, index)
		return
	}
	cards := pickedInOrder()
	var from []ListID
	for _, c := range cards {
		from = append(from, card(c).List)
	}
	moveCards(cards, l, index)
	for i, c := range cards {
		noteCardMoved(c, from[i])
	}
	pickClear()
}

// pickClickAway follows a press of the pointer anywhere.
func pickClickAway() {
	switch pick.mode {
	case pickMove:
		pickDrop()
	case pickSelect:
		// A press on a selected card may start dragging them all.
		held := app.ctx.Modifiers()&(ui.Shift|ui.Cmd) != 0
		if !held && !slices.Contains(pick.cards, CardID(nav.hoverCard.id)) {
			pickClear()
		}
	}
}

// pickSettle lets go of cards that went from under the selection.
func pickSettle() {
	if pick.mode != pickSelect {
		return
	}
	n := len(pick.cards)
	pick.cards = slices.DeleteFunc(pick.cards, func(c CardID) bool { return cardGone(c) || boardOf(c) != pick.board })
	if len(pick.cards) == 0 {
		pickClear()
	} else if len(pick.cards) != n {
		pickChanged()
	}
}

// pickHint says what the keys do while cards are selected or moving.
func pickHint() {
	hintStyles := s.Of(s.Position(s.Absolute), s.Left(0), s.Right(0), s.Bottom(section), s.Align(s.Center))
	barStyles := s.Of(
		s.Height(40), s.Padding(0, inset), s.Gap(inset), s.Align(s.Center), s.Radius(10),
		s.Background(popoverBG), s.BorderWidth(1), s.BorderColor(inputColor), s.Shadow(popShadow),
	)

	showing := func() bool {
		pickRev.Get()
		p := at.Get()
		return pick.mode != pickOff && p.Screen == db.ScreenBoard && p.Card == 0
	}
	what := func() string {
		pickRev.Get()
		if pick.list != 0 {
			return "list"
		}
		if len(pick.cards) == 1 {
			return "1 card"
		}
		return fmt.Sprintf("%d cards", len(pick.cards))
	}
	moving := func() bool {
		pickRev.Get()
		return pick.mode == pickMove
	}
	ui.Show(showing, func() {
		ui.Box().PassThrough(true).Style(hintStyles).
			Children(func() {
				ui.Row().Style(barStyles).Children(func() {
					ui.Text(func() string {
						if moving() {
							return "Moving " + what()
						}
						return what() + " selected"
					}).Style(font(13, fg), s.FontWeight(s.Semibold))
					ui.Text(func() string {
						if moving() {
							return "H J K L move  ·  Enter drop  ·  Esc cancel"
						}
						return "V select  ·  Enter move  ·  Esc cancel"
					}).Style(font(12.5, muted))
				})
			})
	})
}
