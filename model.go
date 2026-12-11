package main

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/egoist/mygo/ui"

	"systemv2/db"
)

// One person's boards. Boards hold lists, lists hold cards, and a card has labels, a
// description, a checklist, files and comments. Rows live in the database (db/); what's on
// screen is read through a cache that every change empties. A row that isn't there reads as
// zero, with ID 0. Archived rows show on the Archived screen until restored or deleted.

type (
	BoardID = db.BoardID
	ListID  = db.ListID
	CardID  = db.CardID
	LabelID = db.LabelID
	Board   = db.Board
	List    = db.List
	Card    = db.Card
	Label   = db.Label
	Item    = db.Item
	Event   = db.Event
	File    = db.File
	Place   = db.Place
)

var base *db.DB

// rev moves with every change, so whatever reads a row follows it.
var rev = ui.NewSignal(0)

type texts struct {
	cards    []db.CardText
	comments []db.CommentText
	files    []db.FileText
}

type cacheMaps struct {
	boards   map[BoardID]Board
	lists    map[ListID]List
	cards    map[CardID]Card
	labels   map[LabelID]Label
	items    map[int64]Item
	events   map[int64]Event
	files    map[int64]File
	listsOf  map[BoardID][]ListID
	cardsOf  map[ListID][]CardID
	labelsOf map[BoardID][]LabelID
	itemsOf  map[CardID][]int64
	eventsOf map[CardID][]int64
	filesOf  map[CardID][]int64
	live     map[struct{}][]BoardID
	archive  map[struct{}][]db.Archived
	texts    map[struct{}]texts
}

func emptyCache() cacheMaps {
	return cacheMaps{
		map[BoardID]Board{}, map[ListID]List{}, map[CardID]Card{}, map[LabelID]Label{},
		map[int64]Item{}, map[int64]Event{}, map[int64]File{},
		map[BoardID][]ListID{}, map[ListID][]CardID{}, map[BoardID][]LabelID{},
		map[CardID][]int64{}, map[CardID][]int64{}, map[CardID][]int64{},
		map[struct{}][]BoardID{}, map[struct{}][]db.Archived{}, map[struct{}]texts{},
	}
}

var cache = emptyCache()

func changed() {
	cache = emptyCache()
	rev.Set(rev.Peek() + 1)
	historyPend()
}

func once[K comparable, V any](m map[K]V, key K, get func() V) V {
	rev.Get()
	if v, ok := m[key]; ok {
		return v
	}
	v := get()
	m[key] = v
	return v
}

func row[K comparable, V any](m map[K]V, id K, get func(K) (V, bool)) V {
	return once(m, id, func() V {
		v, _ := get(id)
		return v
	})
}

// keep holds on to the rows a query read and returns their IDs.
func keep[K comparable, V any](m map[K]V, rows []V, id func(V) K) []K {
	ids := make([]K, len(rows))
	for i, r := range rows {
		ids[i] = id(r)
		m[ids[i]] = r
	}
	return ids
}

func board(id BoardID) Board { return row(cache.boards, id, base.Board) }
func list(id ListID) List    { return row(cache.lists, id, base.List) }
func card(id CardID) Card    { return row(cache.cards, id, base.Card) }
func label(id LabelID) Label { return row(cache.labels, id, base.Label) }
func item(id int64) Item     { return row(cache.items, id, base.Item) }
func event(id int64) Event   { return row(cache.events, id, base.Event) }
func file(id int64) File     { return row(cache.files, id, base.File) }

func liveBoards() []BoardID {
	return once(cache.live, struct{}{}, func() []BoardID {
		return keep(cache.boards, base.Boards(), func(b Board) BoardID { return b.ID })
	})
}

func listsOf(b BoardID) []ListID {
	return once(cache.listsOf, b, func() []ListID {
		return keep(cache.lists, base.Lists(b), func(l List) ListID { return l.ID })
	})
}

func cardsOf(l ListID) []CardID {
	return once(cache.cardsOf, l, func() []CardID {
		return keep(cache.cards, base.Cards(l), func(c Card) CardID { return c.ID })
	})
}

func labelsOf(b BoardID) []LabelID {
	return once(cache.labelsOf, b, func() []LabelID {
		return keep(cache.labels, base.Labels(b), func(l Label) LabelID { return l.ID })
	})
}

func itemsOf(c CardID) []int64 {
	return once(cache.itemsOf, c, func() []int64 {
		return keep(cache.items, base.Items(c), func(i Item) int64 { return i.ID })
	})
}

// eventsOf are a card's comments and what happened to it, newest first.
func eventsOf(c CardID) []int64 {
	return once(cache.eventsOf, c, func() []int64 {
		return keep(cache.events, base.Events(c), func(e Event) int64 { return e.ID })
	})
}

func filesOf(c CardID) []int64 {
	return once(cache.filesOf, c, func() []int64 {
		return keep(cache.files, base.Files(c), func(f File) int64 { return f.ID })
	})
}

// archived is what's archived, the latest first.
func archived() []db.Archived {
	return once(cache.archive, struct{}{}, base.Archive)
}

// allTexts is everything search looks through.
func allTexts() texts {
	return once(cache.texts, struct{}{}, func() texts {
		return texts{base.CardTexts(), base.CommentTexts(), base.FileTexts()}
	})
}

func boardOf(c CardID) BoardID {
	return list(card(c).List).Board
}

// cardLabels are the labels on a card, in the board's order.
func cardLabels(c CardID) []LabelID {
	var out []LabelID
	set := card(c).Labels
	for _, l := range labelsOf(boardOf(c)) {
		if set&(1<<label(l).Slot) != 0 {
			out = append(out, l)
		}
	}
	return out
}

func boardGone(b BoardID) bool { x := board(b); return x.ID == 0 || x.Archived != 0 }
func cardGone(c CardID) bool   { x := card(c); return x.ID == 0 || x.Archived != 0 }

// posBefore is a position that sorts before the index-th of positions.
func posBefore(ps []float64, index int) float64 {
	switch {
	case len(ps) == 0:
		return 1
	case index <= 0:
		return ps[0] - 1
	case index >= len(ps):
		return ps[len(ps)-1] + 1
	}
	return (ps[index-1] + ps[index]) / 2
}

func positions[ID comparable](ids []ID, skip ID, pos func(ID) float64) []float64 {
	var ps []float64
	for _, id := range ids {
		if id != skip {
			ps = append(ps, pos(id))
		}
	}
	return ps
}

func boardPos(b BoardID) float64 { return board(b).Pos }
func listPos(l ListID) float64   { return list(l).Pos }
func cardPos(c CardID) float64   { return card(c).Pos }
func itemPos(i int64) float64    { return item(i).Pos }

func newBoard(title string) BoardID {
	b := base.CreateBoard(title, base.BoardPosEnd())
	changed()
	return b
}

func moveBoard(b BoardID, index int) {
	base.SetBoardPos(b, posBefore(positions(liveBoards(), b, boardPos), index))
	changed()
}

// newList adds a list before the index-th one, or at the end for -1.
func newList(b BoardID, title string, index int) ListID {
	pos := base.ListPosEnd(b)
	if ps := positions(listsOf(b), 0, listPos); index >= 0 && index < len(ps) {
		pos = posBefore(ps, index)
	}
	l := base.CreateList(b, title, pos)
	changed()
	return l
}

func moveList(l ListID, index int) {
	base.SetListPos(l, posBefore(positions(listsOf(list(l).Board), l, listPos), index))
	changed()
}

// newCard adds a card before the index-th of list l, or at its end for -1.
func newCard(l ListID, title string, index int) CardID {
	pos := base.CardPosEnd(l)
	if index >= 0 {
		pos = posBefore(positions(cardsOf(l), 0, cardPos), index)
	}
	var c CardID
	base.Tx(func() error {
		c = base.CreateCard(l, title, pos, now())
		changed()
		activity(c, "Added to "+untitled(list(l).Title))
		return nil
	})
	return c
}

// moveCard puts a card into list l before its index-th other card.
func moveCard(c CardID, l ListID, index int) {
	from := card(c).List
	pos := posBefore(positions(cardsOf(l), c, cardPos), index)
	base.Tx(func() error {
		base.SetCardPlace(c, l, pos)
		changed()
		noteCardMoved(c, from)
		return nil
	})
}

func noteCardMoved(c CardID, from ListID) {
	if to := card(c).List; from != to {
		activity(c, fmt.Sprintf("Moved from %s to %s", untitled(list(from).Title), untitled(list(to).Title)))
	}
}

// moveCards puts cards together, in the order given, into list l before its index-th other
// card. It leaves no note of the move, and writes nothing when they're already there.
func moveCards(cards []CardID, l ListID, index int) {
	var rest []CardID
	for _, c := range cardsOf(l) {
		if !slices.Contains(cards, c) {
			rest = append(rest, c)
		}
	}
	at := min(max(index, 0), len(rest))
	wanted := slices.Concat(rest[:at], cards, rest[at:])
	if slices.Equal(wanted, cardsOf(l)) {
		return
	}

	room := float64(len(cards) + 1)
	low := 0.0
	if at > 0 {
		low = card(rest[at-1]).Pos
	} else if len(rest) > 0 {
		low = card(rest[0]).Pos - room
	}
	high := low + room
	if at < len(rest) {
		high = card(rest[at]).Pos
	}

	base.Tx(func() error {
		for i, c := range cards {
			base.SetCardPlace(c, l, low+(high-low)*float64(i+1)/room)
		}
		return nil
	})
	changed()
}

// duplicateCard copies a card, all but its comments and history, before the index-th card of l.
func duplicateCard(source CardID, l ListID, index int) CardID {
	original := card(source)
	sourceBoard := boardOf(source)
	targetBoard := list(l).Board
	sourceLabels := cardLabels(source)

	var made CardID
	base.Tx(func() error {
		made = newCard(l, original.Title, index)
		setCardBody(made, original.Body)

		for _, from := range sourceLabels {
			wanted := label(from)
			target := from
			if sourceBoard != targetBoard {
				target = 0
				for _, other := range labelsOf(targetBoard) {
					if label(other).Name == wanted.Name {
						target = other
					}
				}
				if target == 0 {
					target = newLabel(targetBoard, wanted.Name)
					setLabelTint(target, wanted.Tint)
				}
			}
			toggleLabel(made, target)
		}

		for _, i := range itemsOf(source) {
			from := item(i)
			setItemDone(addItem(made, from.Text), from.Done)
		}

		for _, f := range filesOf(source) {
			attached := file(f)
			attached.Card = made
			id := base.CreateFile(attached)
			changed()
			if f == original.Cover {
				setCardCover(made, id)
			}
		}
		return nil
	})
	return made
}

func activity(c CardID, text string) {
	base.CreateEvent(c, db.Activity, text, now())
	changed()
}

func addComment(c CardID, text string) int64 {
	e := base.CreateEvent(c, db.Comment, text, now())
	changed()
	return e
}

func addItem(c CardID, text string) int64 {
	i := base.CreateItem(c, text, base.ItemPosEnd(c))
	changed()
	return i
}

func moveItem(it int64, index int) {
	base.SetItemPos(it, posBefore(positions(itemsOf(item(it).Card), it, itemPos), index))
	changed()
}

func setBoardTitle(b BoardID, v string) {
	if board(b).Title != v {
		base.SetBoardTitle(b, v)
		changed()
	}
}

func setListTitle(l ListID, v string) {
	if list(l).Title != v {
		base.SetListTitle(l, v)
		changed()
	}
}

func setCardTitle(c CardID, v string) {
	if card(c).Title != v {
		base.SetCardTitle(c, v)
		changed()
	}
}

func setCardBody(c CardID, v string) {
	if card(c).Body != v {
		base.SetCardBody(c, v)
		changed()
	}
}

func setCardCover(c CardID, f int64) { base.SetCardCover(c, f); changed() }
func setCardOpened(c CardID)         { base.SetCardOpened(c, now()); changed() }

func setItemText(i int64, v string) {
	if item(i).Text != v {
		base.SetItemText(i, v)
		changed()
	}
}

func setItemDone(i int64, done bool) { base.SetItemDone(i, done); changed() }
func deleteItem(i int64)             { base.DeleteItem(i); changed() }

func setEventText(e int64, v string) {
	if event(e).Text != v {
		base.SetEventText(e, v)
		changed()
	}
}

func deleteEvent(e int64) { base.DeleteEvent(e); changed() }

func setFileName(f int64, v string) {
	if file(f).Name != v {
		base.SetFileName(f, v)
		changed()
	}
}

func setFilePixels(f int64, w, h int)              { base.SetFilePixels(f, w, h); changed() }
func setFileCount(f int64, path string, count int) { base.SetFileCount(f, path, count); changed() }
func deleteFile(f int64)                           { base.DeleteFile(f); changed() }

// newLabel makes a label on board b in the next free slot and colour.
func newLabel(b BoardID, name string) LabelID {
	var used int64
	n := 0
	for _, l := range labelsOf(b) {
		used |= 1 << label(l).Slot
		n++
	}
	slot := 0
	for slot < 63 && used&(1<<slot) != 0 {
		slot++
	}
	tints := []db.Tint{db.Sky, db.Amber, db.Green, db.Pink, db.Red, db.Gray}
	l := base.CreateLabel(b, slot, name, tints[n%len(tints)])
	changed()
	return l
}

func setLabelName(l LabelID, v string) {
	if label(l).Name != v {
		base.SetLabelName(l, v)
		changed()
	}
}

func setLabelTint(l LabelID, t db.Tint) { base.SetLabelTint(l, t); changed() }
func deleteLabel(l LabelID)             { base.DeleteLabel(l); changed() }

func hasLabel(c CardID, l LabelID) bool {
	return card(c).Labels&(1<<label(l).Slot) != 0
}

func toggleLabel(c CardID, l LabelID) {
	base.SetCardLabels(c, card(c).Labels^(1<<label(l).Slot))
	changed()
}

func archiveBoard(b BoardID) {
	if board(b).Pinned != 0 {
		setBoardPinned(b, 0)
	}
	base.SetBoardArchived(b, now())
	changed()
}

func setBoardPinned(b BoardID, pinned int64) { base.SetBoardPinned(b, pinned); changed() }
func archiveList(l ListID)                   { base.SetListArchived(l, now()); changed() }
func archiveCard(c CardID)                   { base.SetCardArchived(c, now()); changed() }

func restore(a db.Archived) {
	base.Tx(func() error {
		switch a.Kind {
		case db.ArchivedBoard:
			base.SetBoardArchived(BoardID(a.ID), 0)
		case db.ArchivedList:
			base.SetListArchived(ListID(a.ID), 0)
		case db.ArchivedCard:
			c := CardID(a.ID)
			l, b := card(c).List, boardOf(c)
			base.SetCardArchived(c, 0)
			// Its list may be archived too: it comes back with the card.
			base.SetListArchived(l, 0)
			base.SetBoardArchived(b, 0)
		}
		return nil
	})
	changed()
}

func deleteBoard(b BoardID) { base.DeleteBoard(b); changed() }

// deleteForGood drops a row and what's in it.
func deleteForGood(a db.Archived) {
	switch a.Kind {
	case db.ArchivedBoard:
		base.DeleteBoard(BoardID(a.ID))
	case db.ArchivedList:
		base.DeleteList(ListID(a.ID))
	case db.ArchivedCard:
		base.DeleteCard(CardID(a.ID))
	}
	changed()
}

func untitled(s string) string {
	if s == "" {
		return "Untitled"
	}
	return s
}

// cardPath is where a card is: "Work › Doing".
func cardPath(c CardID) string {
	l := list(card(c).List)
	return fmt.Sprintf("%s › %s", untitled(board(l.Board).Title), untitled(l.Title))
}

func containsFold(s, q string) bool {
	return q != "" && strings.Contains(strings.ToLower(s), strings.ToLower(q))
}

// storeOpen opens the database, and seeds it on a first run with $SV2_SEED.
func storeOpen(busy time.Duration) error {
	path := db.Path()
	_, err := os.Stat(path)
	fresh := path == ":memory:" || errors.Is(err, fs.ErrNotExist)
	d, err := db.Open(path, busy)
	if err != nil {
		return err
	}
	base = d
	cache = emptyCache()
	if fresh {
		if sc := os.Getenv("SV2_SEED"); sc != "" {
			if !seed(sc) {
				fmt.Fprintf(os.Stderr, "systemv2: no scenario %q, one of %v\n", sc, scenarios)
			}
		} else if os.Getenv("SV2_DB") == "" {
			importNotes(filepath.Join(db.AppDir(), "notes.db"))
		}
	}
	return nil
}

// importNotes brings the boards over from the notes app this was, once: its lists and open
// tasks become cards, subtasks a checklist, the task's notes its description and its log
// lines comments. Done tasks come over archived. The old file stays as it was.
func importNotes(path string) {
	if _, err := os.Stat(path); err != nil {
		return
	}
	notes, logs, err := base.ReadNotes(path)
	if err != nil {
		return
	}

	boards := map[int64]BoardID{}
	lists := map[int64]ListID{}
	cards := map[int64]CardID{}
	t := now()

	base.Tx(func() error {
		for _, n := range notes {
			switch n.Kind {
			case 1:
				boards[n.ID] = newBoard(n.Title)
			case 2:
				if b, ok := boards[n.Parent]; ok {
					lists[n.ID] = newList(b, n.Title, -1)
				}
			case 3:
				if l, ok := lists[n.Parent]; ok {
					// Days since 1970, to noon that day.
					c := base.CreateCard(l, n.Title, base.CardPosEnd(l), n.Created*86400+43200)
					changed()
					setCardBody(c, n.Body)
					if n.Done {
						base.SetCardArchived(c, t)
					}
					cards[n.ID] = c
				} else if c, ok := cards[n.Parent]; ok {
					setItemDone(addItem(c, n.Title), n.Done)
				}
			}
		}
		for _, log := range logs {
			if c, ok := cards[log.Note]; ok {
				base.CreateEvent(c, db.Comment, log.Text, log.Day*86400+log.Minute*60)
			}
		}
		return nil
	})
	changed()
}
