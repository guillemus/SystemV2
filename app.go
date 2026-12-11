package main

import (
	"time"

	"github.com/egoist/mygo"
	s "github.com/egoist/mygo/style"
	"github.com/egoist/mygo/ui"

	"systemv2/db"
)

// What's on screen and what's being edited in place. Of it only the place is saved.

var at = ui.NewSignal(Place{})

type cardComposerState struct {
	list   ListID
	index  int // where among the list's cards the new one goes
	opened int // so each opening of its composer is a new field
}

type listComposerState struct {
	open   bool
	index  int
	opened int
}

type labelsState struct {
	card CardID // whose label picker is open
}

var (
	viewing        = ui.NewSignal(int64(0)) // a file shown full size
	searching      = ui.NewSignal(false)
	renaming       = ui.NewSignal(BoardID(0))
	listRenaming   = ui.NewSignal(ListID(0))
	cardComposer   = ui.NewSignal(cardComposerState{})
	listComposer   = ui.NewSignal(listComposerState{})
	addingItem     = ui.NewSignal(false)
	itemEditing    = ui.NewSignal(int64(0))
	commentEditing = ui.NewSignal(int64(0))
	fileRenaming   = ui.NewSignal(int64(0))
	labelsOpen     = ui.NewSignal(labelsState{})
	labelEditing   = ui.NewSignal(LabelID(0))
)

var app struct {
	ctx      *ui.Context
	window   *mygo.Window
	newBoard BoardID // just made: gone again if left unnamed
}

// The platform, which tests replace.
var (
	clipboardText  = func() string { return mygo.Clipboard.ReadText() }
	clipboardFiles = func() []string { f, _ := mygo.Clipboard.ReadFiles(); return f }
	clipboardImage = func() []byte { return mygo.Clipboard.ReadImage() }
	chooseFiles    = chooseWithDialog
)

// Back and forward go through the places visited, as in a browser.
var backStack, forwardStack []Place

func rememberPlace() {
	if len(backStack) >= 200 {
		backStack = backStack[1:]
	}
	backStack = append(backStack, at.Peek())
	forwardStack = nil
}

func stepPlace(from, to *[]Place) {
	for n := len(*from); n > 0; n = len(*from) {
		p := (*from)[n-1]
		*from = (*from)[:n-1]
		if p.Board != 0 && boardGone(p.Board) || p == at.Peek() {
			continue
		}
		*to = append(*to, at.Peek())
		setPlace(p, false)
		return
	}
}

func goBack()    { stepPlace(&backStack, &forwardStack) }
func goForward() { stepPlace(&forwardStack, &backStack) }

func setPlace(p Place, remember bool) {
	if remember && p != at.Peek() {
		rememberPlace()
	}
	if p.Card != 0 && cardGone(p.Card) {
		p.Card = 0
	}
	if p.Board != 0 && boardGone(p.Board) {
		p = Place{}
	}
	pickDrop()
	viewing.Set(0)
	cardComposer.Set(cardComposerState{})
	listComposer.Set(listComposerState{})
	listRenaming.Set(0)
	endNaming()
	closeCardEdits()
	blur()
	moved(p)
}

// moved changes the place and keeps it for the next launch.
func moved(p Place) {
	at.Set(p)
	base.SetPlace(p)
	historyMoved()
	navArrive(p)
}

// restorePlace goes back to where the app was left, as far as that's still there.
func restorePlace() {
	p := base.Place()
	if p.Board != 0 && boardGone(p.Board) || p.Screen == db.ScreenBoard && p.Board == 0 {
		p = Place{}
	}
	if p.Card != 0 && (cardGone(p.Card) || boardOf(p.Card) != p.Board) {
		p.Card = 0
	}
	at.Set(p)
	navReset()
	navArrive(p)
}

func goBoards()         { setPlace(Place{Screen: db.ScreenBoards}, true) }
func goArchived()       { setPlace(Place{Screen: db.ScreenArchived}, true) }
func goBoard(b BoardID) { setPlace(Place{Screen: db.ScreenBoard, Board: b}, true) }

func openCard(c CardID) {
	setPlace(Place{Screen: db.ScreenBoard, Board: boardOf(c), Card: c}, true)
	setCardOpened(c)
}

func closeCard() {
	p := at.Peek()
	if p.Card != 0 {
		rememberPlace()
	}
	p.Card = 0
	viewing.Set(0)
	closeCardEdits()
	blur()
	moved(p)
}

func closeCardEdits() {
	addingItem.Set(false)
	itemEditing.Set(0)
	commentEditing.Set(0)
	fileRenaming.Set(0)
	labelsOpen.Set(labelsState{})
	labelEditing.Set(0)
}

func toast(message string, d time.Duration) {
	if app.ctx != nil {
		app.ctx.AddToast(ui.Toast{ID: "app", Title: message, Timeout: d})
	}
}

func writeClipboard(text string) {
	if app.ctx != nil {
		app.ctx.WriteClipboard(text)
	}
}

func chooseWithDialog(done func(paths []string)) {
	window := app.window
	go func() {
		paths, err := mygo.Dialog.Open(mygo.OpenDialogOptions{Parent: window, Multiple: true})
		if err == nil && len(paths) > 0 {
			window.Update(func() { done(paths) })
		}
	}()
}

// attachPasted attaches what's on the clipboard to the open card: files copied in Finder, else
// an image. It reports whether there was either.
func attachPasted(images bool) bool {
	c := at.Peek().Card
	if c == 0 || searching.Peek() || viewing.Peek() != 0 {
		return false
	}
	paths := clipboardFiles()
	var data []byte
	if len(paths) == 0 {
		if !images {
			return false
		}
		if data = clipboardImage(); len(data) == 0 {
			return false
		}
	}
	// A step of its own, not part of what was being typed.
	commit("")
	for _, p := range paths {
		attach(c, p)
	}
	if len(paths) == 0 {
		pasteImage(c, data, "png", time.Now().UnixNano())
	}
	commit("")
	return true
}

// shortcuts work anywhere a field doesn't take them.
func shortcuts() {
	ui.Shortcut(ui.Cmd, ui.KeyK, toggleSearch)
	ui.Shortcut(ui.Cmd, ui.KeyF, toggleSearch)
	ui.Shortcut(ui.Cmd, ui.KeyZ, func() {
		if !searching.Peek() {
			undo()
		}
	})
	for _, k := range []struct {
		mods ui.Modifiers
		key  ui.Key
	}{{ui.Cmd | ui.Shift, ui.KeyZ}, {ui.Cmd, ui.KeyY}} {
		ui.Shortcut(k.mods, k.key, func() {
			if !searching.Peek() {
				redo()
			}
		})
	}
	ui.Shortcut(ui.Cmd, ui.KeyBracketLeft, goBack)
	ui.Shortcut(ui.Cmd, ui.KeyBracketRight, goForward)
	ui.Shortcut(0, ui.KeyBack, goBack)
	ui.Shortcut(0, ui.KeyForward, goForward)
	ui.Shortcut(ui.Cmd, ui.KeyLeft, func() {
		if !searching.Peek() {
			goBack()
		}
	})
	ui.Shortcut(ui.Cmd, ui.KeyRight, func() {
		if !searching.Peek() {
			goForward()
		}
	})
	ui.Shortcut(ui.Cmd, ui.KeyV, func() {
		if !attachPasted(true) {
			clipPaste()
		}
	})
	ui.Shortcut(ui.Cmd, ui.KeyC, clipCopy)
	navShortcuts()
}

func view() {
	rootStyles := s.Of(s.Width(s.Fill), s.Height(s.Fill), s.LineHeight(1.3), s.TextColor(fg))

	app.ctx = ui.Current()
	app.ctx.SetTheme(theme())
	app.ctx.SetMenuPresentation(ui.PopoverMenus)
	post = app.ctx.Post

	// What's open may go from under the app: archived from the menu, undone, or by the CLI.
	ui.Watch(func() Place {
		p := at.Get()
		if p.Screen == db.ScreenBoard && boardGone(p.Board) {
			return Place{}
		}
		if p.Card != 0 && cardGone(p.Card) {
			p.Card = 0
		}
		return p
	}, func(p, _ Place) {
		if p != at.Peek() {
			closeCardEdits()
			viewing.Set(0)
			moved(p)
		}
	})

	// The selection stays on something as the data changes under it.
	ui.Watch(rev.Get, func(int, int) {
		pickSettle()
		navSync()
	})

	ui.Column().Style(rootStyles).
		Children(func() {
			makeFocusSink()
			// Being of no size, every press is outside it.
			focusSink.OnPressOutside(func() {
				navHide()
				pickClickAway()
			})
			ui.DynamicOn(func() Place {
				p := at.Get()
				p.Card = 0
				return p
			}, func(p Place) {
				switch p.Screen {
				case db.ScreenBoards:
					boardsScreen()
				case db.ScreenBoard:
					boardScreen(p.Board)
				case db.ScreenArchived:
					archivedScreen()
				}
			})
			cardSheet()
			viewerOverlay()
			labelPicker()
			searchPalette()
			pickHint()
		})
	shortcuts()
}
