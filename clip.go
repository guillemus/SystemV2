package main

import (
	"fmt"
	"slices"
	"strings"
	"time"

	"systemv2/db"
)

// Copying. What goes on the clipboard is a reference to paste to a coding agent, which the
// `systemv2` CLI understands. Copied cards and lists can also be pasted back into the app, for
// as long as the clipboard still holds their references.

const quoteLimit = 80

var yank struct {
	text  string
	cards []CardID
	list  ListID
}

func quoted(s string) string {
	line := strings.ReplaceAll(untitled(s), "\n", " ")
	if r := []rune(line); len(r) > quoteLimit {
		line = string(r[:quoteLimit]) + "…"
	}
	return `"` + line + `"`
}

func boardReference(b BoardID) string {
	return fmt.Sprintf("SystemV2 board b%d %s", b, quoted(board(b).Title))
}

func listReference(l ListID) string {
	return fmt.Sprintf("SystemV2 list l%d %s", l, quoted(list(l).Title))
}

func cardReference(c CardID) string {
	return fmt.Sprintf("SystemV2 card c%d %s", c, quoted(card(c).Title))
}

func itemReference(i int64) string {
	x := item(i)
	return fmt.Sprintf("SystemV2 checklist item i%d %s on card c%d %s", i, quoted(x.Text), x.Card, quoted(card(x.Card).Title))
}

func commentReference(e int64) string {
	x := event(e)
	return fmt.Sprintf("SystemV2 comment e%d %s on card c%d %s", e, quoted(x.Text), x.Card, quoted(card(x.Card).Title))
}

func clipboardWrite(text, message string) {
	writeClipboard(text)
	toast(message, 2*time.Second)
}

func copyReference(text string) { clipboardWrite(text, "Copied reference") }

func yankSet(text, message string) {
	yank.text, yank.list, yank.cards = text, 0, nil
	clipboardWrite(text, message)
}

func copyCards(cards []CardID) {
	if len(cards) == 0 {
		return
	}
	var lines []string
	for _, c := range cards {
		lines = append(lines, cardReference(c))
	}
	message := "Copied card"
	if len(cards) > 1 {
		message = fmt.Sprintf("Copied %d cards", len(cards))
	}
	yankSet(strings.Join(lines, "\n"), message)
	yank.cards = slices.Clone(cards)
}

func copyList(l ListID) {
	yankSet(listReference(l), "Copied list")
	yank.list = l
}

// What the keys or else the pointer are on, which copy and paste act on.
func clipTarget() (CardID, ListID) {
	switch s := navTarget(); s.kind {
	case spotCard:
		return CardID(s.id), card(CardID(s.id)).List
	case spotList, spotAddCard:
		return 0, ListID(s.id)
	}
	return 0, 0
}

// clipCopy copies the open card, the selected cards, or what's under the keys or the pointer.
func clipCopy() {
	if searching.Peek() || viewing.Peek() != 0 {
		return
	}
	if c := at.Peek().Card; c != 0 {
		copyCards([]CardID{c})
		return
	}
	if pickActive() && len(pick.cards) > 0 {
		copyCards(pickedInOrder())
		return
	}
	if c, l := clipTarget(); c != 0 {
		copyCards([]CardID{c})
	} else if l != 0 {
		copyList(l)
	}
}

// clipPaste puts a copy of what was copied after the card or list the keys or pointer are on.
func clipPaste() {
	p := at.Peek()
	if p.Screen != db.ScreenBoard || p.Card != 0 || searching.Peek() {
		return
	}
	if yank.text == "" || clipboardText() != yank.text {
		return
	}
	atCard, atList := clipTarget()
	if yank.list != 0 {
		pasteList(p.Board, yank.list, atList)
		return
	}
	if atList == 0 {
		return
	}
	index := len(cardsOf(atList))
	if i := slices.Index(cardsOf(atList), atCard); atCard != 0 && i >= 0 {
		index = i + 1
	}
	var pasted CardID
	for _, source := range yank.cards {
		if card(source).ID == 0 {
			continue
		}
		pasted = duplicateCard(source, atList, index)
		index++
	}
	if pasted != 0 {
		navToCard(pasted)
	}
}

func pasteList(b BoardID, source, after ListID) {
	if list(source).ID == 0 {
		return
	}
	lists := listsOf(b)
	index := len(lists)
	if i := slices.Index(lists, after); after != 0 && i >= 0 {
		index = i + 1
	}
	pasted := newList(b, list(source).Title, index)
	for i, c := range cardsOf(source) {
		duplicateCard(c, pasted, i)
	}
	navToList(pasted)
}
