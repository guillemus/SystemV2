package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"systemv2/db"
)

// Made-up stores for development, dated from now back. "sample" is the boards in the designs;
// "big" is enough cards to be slow; "edge" is text that's awkward to lay out. Production starts
// empty.

var scenarios = []string{"sample", "empty", "big", "edge"}

const (
	hour = int64(3600)
	day  = 24 * hour
)

func seed(scenario string) bool {
	var fill func()
	switch scenario {
	case "sample":
		fill = seedSample
	case "empty":
		fill = func() {}
	case "big":
		fill = seedBig
	case "edge":
		fill = seedEdge
	default:
		return false
	}
	base.Tx(func() error {
		fill()
		return nil
	})
	changed()
	return true
}

type seedCard struct {
	title    string
	labels   []string
	body     string
	items    []string // done ones start with "x "
	comments int
	files    int
}

var sources = []string{"board.go", "card.go", "look.go", "model.go", "search.go", "main.go"}

func repoDir() string {
	dir, _ := os.Getwd()
	return dir
}

func putCard(l ListID, s seedCard, age int64) CardID {
	c := newCard(l, s.title, -1)
	created := now() - age
	base.SetCardCreated(c, created)
	for _, e := range eventsOf(c) {
		base.SetEventAt(e, created)
	}
	changed()
	setCardBody(c, s.body)
	b := list(l).Board
	for _, name := range s.labels {
		var found LabelID
		for _, lb := range labelsOf(b) {
			if label(lb).Name == name {
				found = lb
			}
		}
		if found == 0 {
			found = newLabel(b, name)
		}
		toggleLabel(c, found)
	}
	for _, t := range s.items {
		text, done := strings.CutPrefix(t, "x ")
		setItemDone(addItem(c, text), done)
	}
	for i := range s.comments {
		commentAt(c, fmt.Sprintf("Note %d on this.", i+1), now()-int64(i+1)*5*hour)
	}
	for i := range s.files {
		fileAt(c, filepath.Join(repoDir(), sources[i%len(sources)]), "", now()-int64(i+2)*hour)
	}
	return c
}

func commentAt(c CardID, text string, when int64) {
	base.CreateEvent(c, db.Comment, text, when)
	changed()
}

func fileAt(c CardID, path, name string, when int64) int64 {
	i := attach(c, path)
	if i == 0 {
		return 0
	}
	base.SetFileAdded(i, when)
	changed()
	if name != "" {
		setFileName(i, name)
	}
	return i
}

func newLists(b BoardID, names ...string) []ListID {
	out := make([]ListID, len(names))
	for i, n := range names {
		out[i] = newList(b, n, -1)
	}
	return out
}

func archiveAt(c CardID, when int64) {
	base.SetCardArchived(c, when)
	changed()
}

func seedSample() {
	repo := repoDir()

	work := newBoard("Work")
	wl := newLists(work, "Next", "Doing", "Waiting", "Done")
	putCard(wl[0], seedCard{
		title:  "Export a day as markdown",
		labels: []string{"Feature"},
		body:   "One file a day, in the folder picked.",
		items:  []string{"Pick the folder", "Write the file", "Open it after"},
	}, 6*day)
	putCard(wl[0], seedCard{title: "Quick capture window", labels: []string{"Feature", "Design"}, comments: 2}, 9*day)
	putCard(wl[0], seedCard{title: "Light theme", labels: []string{"Design"}, files: 4}, 12*day)

	sb := putCard(wl[1], seedCard{
		title:  "Scrollbars everywhere",
		labels: []string{"Bug", "Scrolling"},
		body:   "Every scrolling surface gets the same thin bar: the board sideways, lists, the card modal and search results. It shows while scrolling and on hover, then fades.\nShift and the wheel scroll the board sideways.",
		items:  []string{"x Horizontal bar on the board", "Vertical bar in lists and the card modal"},
	}, 25*day)
	for _, e := range eventsOf(sb) {
		setEventText(e, "Added to Next")
	}
	base.CreateEvent(sb, db.Activity, "Moved from Next to Doing", now()-3*day)
	changed()
	commentAt(sb, "Shift and the wheel went left instead of right. Fixed.", now()-day-2*hour)
	commentAt(sb, "Board one is done. Lists next, then the modal.", now()-2*hour)
	commentAt(sb, "Checked on a trackpad too.", now()-3*hour)
	fileAt(sb, filepath.Join(repo, "resources/icon.png"), "board-scrollbar.png", now()-2*hour)
	fileAt(sb, filepath.Join(repo, "look.go"), "scrollbar.go", now()-2*hour)
	fileAt(sb, filepath.Join(repo, "assets"), "screens", now()-2*hour)
	putCard(wl[1], seedCard{title: "Right-click menu on cards", labels: []string{"Feature"}, body: "Labels and archive."}, 2*day)

	putCard(wl[2], seedCard{title: "Invoice for October", labels: []string{"Admin"}, files: 1}, 4*day)
	putCard(wl[2], seedCard{title: "Feedback on the onboarding copy", labels: []string{"Design"}, comments: 5}, 2*day)

	mark := putCard(wl[3], seedCard{title: "App icon mark", labels: []string{"Design"}, comments: 4, files: 5}, 20*day)
	if cover := fileAt(mark, filepath.Join(repo, "resources/icon.png"), "icon.png", now()-5*day); cover > 0 {
		setCardCover(mark, cover)
	}
	putCard(wl[3], seedCard{
		title:  "Undo and redo history",
		labels: []string{"Feature"},
		items:  []string{"x Every change", "x Typing as one step", "x Redo", "x After a move"},
	}, 30*day)
	archiveAt(putCard(wl[3], seedCard{title: "Old landing page"}, 60*day), now()-4*day)

	reading := newBoard("Reading")
	rl := newLists(reading, "To read", "Reading", "Done")
	for _, t := range []string{"Scroll physics on the web", "The Pragmatic Programmer", "Designing Data-Intensive Apps"} {
		putCard(rl[0], seedCard{title: t}, 20*day)
	}
	putCard(rl[1], seedCard{title: "Go by example", labels: []string{"Language"}}, 10*day)
	for _, t := range []string{"Crafting Interpreters", "A Philosophy of Software Design"} {
		putCard(rl[2], seedCard{title: t}, 40*day)
	}

	home := newBoard("Home")
	hl := newLists(home, "Next", "Recipes", "Done")
	putCard(hl[0], seedCard{title: "Fix the bathroom tap", labels: []string{"Repair"}}, 5*day)
	putCard(hl[0], seedCard{title: "Book the boiler check"}, 3*day)
	archiveAt(putCard(hl[0], seedCard{title: "Try the new oat recipe"}, 8*day), now()-6*day)
	putCard(hl[1], seedCard{
		title:  "Pasta al limone",
		labels: []string{"Recipe"},
		body:   "200g spaghetti, one lemon, butter, parmesan, black pepper.",
	}, 15*day)
	putCard(hl[1], seedCard{title: "Oat cookies", labels: []string{"Recipe"}}, 15*day)
	putCard(hl[2], seedCard{title: "Hang the shelves"}, 30*day)

	errands := newBoard("Errands")
	el := newLists(errands, "Today", "This week", "Done")
	putCard(el[0], seedCard{title: "Post office"}, day)
	putCard(el[0], seedCard{title: "Pharmacy"}, day)
	putCard(el[1], seedCard{title: "Renew ID", labels: []string{"Admin"}}, 4*day)
	putCard(el[1], seedCard{title: "Return the lamp"}, 4*day)
	putCard(el[2], seedCard{title: "Groceries"}, 2*day)
	archiveAt(putCard(el[2], seedCard{title: "Renew passport"}, 50*day), now()-2*day)

	trip := newBoard("Bike trip")
	tl := newLists(trip, "Gear", "Route", "Bookings", "Done")
	putCard(tl[0], seedCard{title: "Rain jacket"}, 7*day)
	putCard(tl[0], seedCard{title: "Spare tube", labels: []string{"Buy"}}, 7*day)
	putCard(tl[1], seedCard{title: "Day 1 · Girona → Olot", labels: []string{"Route"}}, 7*day)
	putCard(tl[2], seedCard{title: "Hostel in Olot", labels: []string{"Booked"}}, 7*day)
	putCard(tl[3], seedCard{title: "Service the bike"}, 9*day)

	last := newBoard("Bike trip 2025")
	putCard(newList(last, "Done", -1), seedCard{title: "Pyrenees loop"}, 300*day)
	base.SetBoardArchived(last, now()-3*day)
	changed()

	// Label colours as in the designs.
	tint := func(b BoardID, name string, t db.Tint) {
		for _, l := range labelsOf(b) {
			if label(l).Name == name {
				setLabelTint(l, t)
			}
		}
	}
	tint(work, "Feature", db.Sky)
	tint(work, "Design", db.Gray)
	tint(work, "Bug", db.Red)
	tint(work, "Admin", db.Amber)
	tint(work, "Scrolling", db.Sky)
	tint(reading, "Language", db.Sky)
	tint(home, "Repair", db.Amber)
	tint(home, "Recipe", db.Green)
	tint(errands, "Admin", db.Amber)
	tint(trip, "Buy", db.Pink)
	tint(trip, "Route", db.Sky)
	tint(trip, "Booked", db.Amber)

	base.SetCardOpened(sb, now()-hour)
	changed()
}

// Thousands of cards, for timing and for scrolling far.
func seedBig() {
	for bi := range 6 {
		b := newBoard(fmt.Sprintf("Board %d", bi+1))
		for li := range 8 {
			l := newList(b, fmt.Sprintf("List %d.%d", bi+1, li+1), -1)
			for ti := range 120 {
				s := seedCard{title: fmt.Sprintf("card %d.%d.%d with a title of ordinary length", bi+1, li+1, ti+1)}
				if ti%3 == 0 {
					s.labels = []string{"Feature"}
				}
				if ti%5 == 0 {
					s.items = []string{"x one", "two"}
				}
				putCard(l, s, int64(ti)*hour)
			}
		}
	}
}

// Text and shapes that are awkward to lay out.
func seedEdge() {
	b := newBoard("A board whose name goes on and on well past where its tile ends")
	l := newList(b, "A list with a very long name that won't fit its header", -1)
	newList(b, "", -1)
	newBoard("")
	putCard(l, seedCard{
		title:  "A card whose title is long enough to wrap over three lines, and then keeps going a little more just to be sure",
		labels: []string{"A long label name", "Bug", "Feature", "Design", "Admin"},
	}, day)
	putCard(l, seedCard{title: ""}, day)
	putCard(l, seedCard{title: "émojis 🎉 and accents: ñandú, Größe, 日本語のテキスト"}, day)
	var many []string
	for i := range 40 {
		many = append(many, fmt.Sprintf("step %d", i+1))
	}
	putCard(l, seedCard{title: "forty items", items: many}, day)
	putCard(l, seedCard{title: "averyveryveryveryveryveryveryveryveryveryverylongwordthatcannotwrap"}, day)
}
