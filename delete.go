package main

import (
	"fmt"
	"time"
)

// dd deletes what the keys, or else the pointer, are on. Boards, lists and cards go to the
// archive; checklist items, comments, files and descriptions are removed. U takes it back.

func deletePressed() {
	if viewing.Peek() != 0 {
		viewerDelete()
		deleteSay("Deleted file")
		return
	}

	if pickActive() {
		cards := pickedInOrder()
		for _, c := range cards {
			archiveCard(c)
		}
		pickClear()
		what := "Archived card"
		if len(cards) > 1 {
			what = fmt.Sprintf("Archived %d cards", len(cards))
		}
		deleteSay(what)
		return
	}

	target := navTarget()
	switch target.kind {
	case spotBoard:
		archiveBoard(BoardID(target.id))
		deleteSay("Archived board")
	case spotList:
		archiveList(ListID(target.id))
		deleteSay("Archived list")
	case spotCard:
		archiveCard(CardID(target.id))
		deleteSay("Archived card")
	case spotTitle:
		archiveCard(CardID(target.id))
		closeCard()
		deleteSay("Archived card")
	case spotDescription:
		c := CardID(target.id)
		if card(c).Body == "" {
			return
		}
		setCardBody(c, "")
		deleteSay("Deleted description")
	case spotCheck, spotItemText:
		if item(target.id).ID != 0 {
			deleteItem(target.id)
			deleteSay("Deleted item")
		}
	case spotFile:
		if file(target.id).ID != 0 {
			deleteFile(target.id)
			deleteSay("Deleted file")
		}
	case spotComment:
		if event(target.id).ID != 0 {
			deleteEvent(target.id)
			deleteSay("Deleted comment")
		}
	}
}

func deleteSay(what string) {
	toast(what+". Press u to undo.", 3*time.Second)
}
