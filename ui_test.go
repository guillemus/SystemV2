package main

import (
	"image/png"
	"os"
	"path/filepath"
	"slices"
	"testing"
	"time"

	"github.com/egoist/mygo/ui"

	"systemv2/db"
)

// The screens driven headless: no window opens. $SV2_SHOTS=dir keeps pictures of them.

func start(t *testing.T, scenario string) *ui.Tester {
	t.Helper()
	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("SV2_DB", filepath.Join(home, "boards.db"))
	t.Setenv("SV2_NOW", "2026-12-11")
	pinNow()
	loadPicturesNow = true

	post, app.ctx, history.on = nil, nil, false
	at.Set(Place{})
	viewing.Set(0)
	searching.Set(false)
	searchQuery.Set("")
	commentDraft.Set("")
	renaming.Set(0)
	listRenaming.Set(0)
	cardComposer.Set(cardComposerState{})
	listComposer.Set(listComposerState{})
	draggingCard.Set(cardDragState{})
	closeCardEdits()
	pickClear()
	navReset()
	backStack, forwardStack = nil, nil
	yank.text, yank.cards, yank.list = "", nil, 0
	pictures, probed = map[imageKey]*picture{}, map[string]bool{}
	activator = map[spot]func(){}
	cardElements, listElements = map[CardID]ui.Element{}, map[ListID]ui.Element{}

	if err := storeOpen(0); err != nil {
		t.Fatal(err)
	}
	if !seed(scenario) {
		t.Fatal("no scenario", scenario)
	}
	restorePlace()
	historyStart()
	loadFonts()

	tt := ui.NewTester(view, 1440, 900)
	clipboardText = tt.Clipboard
	clipboardFiles = func() []string { return nil }
	clipboardImage = func() []byte { return nil }
	t.Cleanup(func() {
		for _, w := range tt.Untracked() {
			t.Error("untracked read:", w)
		}
		for _, w := range tt.OwnedWrites() {
			t.Error("write in a body:", w)
		}
		if err := base.TakeError(); err != nil {
			t.Error("database:", err)
		}
		tt.Close()
		post = nil
		base.Close()
	})
	return tt
}

func shot(t *testing.T, tt *ui.Tester, name string) {
	t.Helper()
	dir := os.Getenv("SV2_SHOTS")
	if dir == "" {
		return
	}
	for range 3 {
		tt.Advance(500e6)
	}
	f, err := os.Create(filepath.Join(dir, name+".png"))
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	if err := png.Encode(f, tt.Image()); err != nil {
		t.Fatal(err)
	}
}

func click(t *testing.T, tt *ui.Tester, label string) {
	t.Helper()
	if err := tt.Click(label); err != nil {
		t.Fatal(err)
	}
}

func press(tt *ui.Tester, keys ...ui.Key) {
	for _, k := range keys {
		tt.Key(0, k)
	}
}

func titles(l ListID) (out []string) {
	for _, c := range cardsOf(l) {
		out = append(out, card(c).Title)
	}
	return out
}

func cardNamed(t *testing.T, title string) CardID {
	t.Helper()
	for _, c := range allTexts().cards {
		if c.Title == title {
			return c.ID
		}
	}
	t.Fatal("no card", title)
	return 0
}

func work() (BoardID, []ListID) {
	b := liveBoards()[0]
	return b, listsOf(b)
}

func TestBoardsAndBoard(t *testing.T) {
	tt := start(t, "sample")
	shot(t, tt, "boards")

	click(t, tt, "New board")
	tt.Type("Garden")
	press(tt, ui.KeyEnter)
	if got := board(liveBoards()[len(liveBoards())-1]).Title; got != "Garden" {
		t.Errorf("new board is %q", got)
	}

	click(t, tt, "Work")
	shot(t, tt, "board")
	if at.Peek().Screen != db.ScreenBoard {
		t.Fatal("not on the board")
	}
	tt.Key(ui.Cmd, ui.KeyBracketLeft)
	if at.Peek().Screen != db.ScreenBoards {
		t.Error("⌘[ didn't go back")
	}
}

func TestAddCardAndUndo(t *testing.T) {
	tt := start(t, "sample")
	click(t, tt, "Work")
	_, lists := work()
	before := titles(lists[0])

	click(t, tt, "Add a card")
	tt.Type("Water the plants")
	press(tt, ui.KeyEnter)
	tt.Type("Second")
	press(tt, ui.KeyEnter)
	shot(t, tt, "composer")
	if got, want := titles(lists[0]), append(slices.Clone(before), "Water the plants", "Second"); !slices.Equal(got, want) {
		t.Fatalf("cards %v, want %v", got, want)
	}
	press(tt, ui.KeyEscape)
	press(tt, ui.KeyU, ui.KeyU)
	if got := titles(lists[0]); !slices.Equal(got, before) {
		t.Errorf("after undo %v, want %v", got, before)
	}
	tt.Key(ui.Ctrl, ui.KeyR)
	if got := titles(lists[0]); len(got) != len(before)+1 {
		t.Errorf("after redo %v", got)
	}
}

func TestCardSheet(t *testing.T) {
	tt := start(t, "sample")
	click(t, tt, "Work")
	click(t, tt, "Scrollbars everywhere")
	c := cardNamed(t, "Scrollbars everywhere")
	if at.Peek().Card != c {
		t.Fatal("card not open")
	}
	shot(t, tt, "card")

	click(t, tt, "Add an item")
	tt.Type("Check on Windows")
	press(tt, ui.KeyEnter)
	if card(c).Items != 3 {
		t.Errorf("%d items", card(c).Items)
	}
	press(tt, ui.KeyEscape)
	if at.Peek().Card != c {
		t.Fatal("Escape in the item field closed the card")
	}

	click(t, tt, "Title")
	tt.Key(ui.Cmd, ui.KeyA)
	tt.Type("Scrollbars")
	press(tt, ui.KeyEnter)
	if card(c).Title != "Scrollbars" {
		t.Errorf("title %q", card(c).Title)
	}
	tt.Key(ui.Cmd, ui.KeyZ)
	if card(c).Title != "Scrollbars everywhere" {
		t.Errorf("typing should undo as one step, got %q", card(c).Title)
	}

	if err := tt.Focus("Comment"); err != nil {
		t.Fatal(err)
	}
	tt.Type("Looks good")
	press(tt, ui.KeyEnter)
	if card(c).Comments != 4 {
		t.Errorf("%d comments", card(c).Comments)
	}
	press(tt, ui.KeyEscape)

	click(t, tt, "Labels")
	tt.Type("Urgent")
	press(tt, ui.KeyEnter)
	shot(t, tt, "labels")
	if n := len(cardLabels(c)); n != 3 {
		t.Errorf("%d labels", n)
	}
	press(tt, ui.KeyEscape)
	if labelsOpen.Peek().card != 0 {
		t.Error("picker still open")
	}
	press(tt, ui.KeyEscape)
	if at.Peek().Card != 0 {
		t.Error("card still open")
	}
}

func TestViewer(t *testing.T) {
	tt := start(t, "sample")
	click(t, tt, "Work")
	click(t, tt, "Scrollbars everywhere")
	click(t, tt, "board-scrollbar.png")
	if viewing.Peek() == 0 {
		t.Fatal("viewer not open")
	}
	shot(t, tt, "viewer")
	press(tt, ui.KeyEscape)
	if viewing.Peek() != 0 || at.Peek().Card == 0 {
		t.Error("Escape should close only the viewer")
	}
}

func TestKeys(t *testing.T) {
	tt := start(t, "sample")
	click(t, tt, "Work")
	_, lists := work()
	first := cardsOf(lists[0])[0]

	press(tt, ui.KeyJ, ui.KeyEnter) // show, go into the list
	press(tt, ui.KeyEnter)
	if at.Peek().Card != first {
		t.Fatalf("open %d, want %d", at.Peek().Card, first)
	}
	press(tt, ui.KeyJ, ui.KeyJ)
	shot(t, tt, "card-keys")
	press(tt, ui.KeyEscape)

	n := len(cardsOf(lists[0]))
	press(tt, ui.KeyD, ui.KeyD)
	if len(cardsOf(lists[0])) != n-1 {
		t.Fatal("dd didn't archive")
	}
	shot(t, tt, "deleted")
	press(tt, ui.KeyU)
	if len(cardsOf(lists[0])) != n {
		t.Error("u didn't bring it back")
	}

	press(tt, ui.KeyY, ui.KeyY, ui.KeyP)
	// The keys stayed on the card they came to as the deleted one came back above it.
	if got := titles(lists[0]); len(got) != n+1 || got[1] != got[2] {
		t.Errorf("after yy p: %v", got)
	}

	press(tt, ui.KeyO)
	tt.Type("Below")
	press(tt, ui.KeyEnter, ui.KeyEscape)
	if got := titles(lists[0]); got[3] != "Below" {
		t.Errorf("after o: %v", got)
	}
}

func TestPickMove(t *testing.T) {
	tt := start(t, "sample")
	click(t, tt, "Work")
	_, lists := work()
	before, beside := titles(lists[0]), titles(lists[1])

	press(tt, ui.KeyJ, ui.KeyEnter, ui.KeyV, ui.KeyJ, ui.KeyV)
	if len(pickedInOrder()) != 2 {
		t.Fatalf("%d picked", len(pickedInOrder()))
	}
	shot(t, tt, "picked")
	press(tt, ui.KeyEnter, ui.KeyL)
	shot(t, tt, "moving")
	press(tt, ui.KeyEnter)
	if got := len(titles(lists[1])); got != len(beside)+2 {
		t.Fatalf("moved: %v", titles(lists[1]))
	}
	press(tt, ui.KeyU)
	if !slices.Equal(titles(lists[0]), before) || !slices.Equal(titles(lists[1]), beside) {
		t.Errorf("a move is one undo step: %v %v", titles(lists[0]), titles(lists[1]))
	}

	// Escape takes a move back.
	press(tt, ui.KeyV, ui.KeyEnter, ui.KeyL, ui.KeyEscape)
	if !slices.Equal(titles(lists[0]), before) {
		t.Errorf("cancel: %v", titles(lists[0]))
	}
}

func TestDrag(t *testing.T) {
	tt := start(t, "sample")
	click(t, tt, "Work")
	_, lists := work()
	moving := cardNamed(t, "Light theme")

	from, ok := tt.Find("Light theme")
	to, ok2 := tt.Find("Right-click menu on cards")
	if !ok || !ok2 {
		t.Fatal("cards not found")
	}
	tt.Drag(ui.Point{X: from.X + 20, Y: from.Y + 5}, ui.Point{X: to.X + 20, Y: to.Y + to.H + 20})
	if card(moving).List != lists[1] {
		t.Errorf("in list %d, want %d: %v", card(moving).List, lists[1], titles(lists[1]))
	}
}

func TestSearch(t *testing.T) {
	tt := start(t, "sample")
	tt.Key(ui.Cmd, ui.KeyK)
	shot(t, tt, "search-empty")
	tt.Type("scroll")
	shot(t, tt, "search")
	press(tt, ui.KeyDown, ui.KeyUp, ui.KeyEnter)
	if searching.Peek() || at.Peek().Card != cardNamed(t, "Scrollbars everywhere") {
		t.Errorf("searching %v, at %+v", searching.Peek(), at.Peek())
	}
}

func TestOtherScreens(t *testing.T) {
	tt := start(t, "sample")
	click(t, tt, "Archived")
	shot(t, tt, "archived")
	n := len(archived())
	click(t, tt, "Restore")
	if len(archived()) != n-1 {
		t.Error("not restored")
	}
}

func TestEdges(t *testing.T) {
	tt := start(t, "edge")
	shot(t, tt, "edge-boards")
	b := liveBoards()[0]
	goBoard(b)
	tt.Frame()
	shot(t, tt, "edge-board")
	openCard(cardsOf(listsOf(b)[0])[0])
	tt.Frame()
	shot(t, tt, "edge-card")
}

func rect(t *testing.T, tt *ui.Tester, label string) ui.Rect {
	t.Helper()
	r, ok := tt.Find(label)
	if !ok {
		t.Fatal("nothing labelled", label)
	}
	return r
}

func middle(r ui.Rect) ui.Point { return ui.Point{X: r.X + r.W/2, Y: r.Y + r.H/2} }

func menu(t *testing.T, tt *ui.Tester, item string) {
	t.Helper()
	click(t, tt, item)
}

func doubleClick(tt *ui.Tester, p ui.Point) {
	tt.ClickCount(p, 1)
	tt.ClickCount(p, 2)
}

func TestMenusAndPins(t *testing.T) {
	tt := start(t, "sample")
	b, lists := work()
	click(t, tt, "Work")

	click(t, tt, "Pin board")
	if board(b).Pinned == 0 || len(pinnedBoards()) != 1 {
		t.Error("not pinned")
	}
	shot(t, tt, "pinned")

	c := cardNamed(t, "Light theme")
	if err := tt.RightClick("Light theme"); err != nil {
		t.Fatal(err)
	}
	menu(t, tt, "Copy reference")
	if want := cardReference(c); tt.Clipboard() != want {
		t.Errorf("clipboard %q, want %q", tt.Clipboard(), want)
	}
	if err := tt.RightClick("Light theme"); err != nil {
		t.Fatal(err)
	}
	menu(t, tt, "Labels")
	if labelsOpen.Peek().card != c || !tt.HasText("LABELS") {
		t.Error("no label picker on the board")
	}
	press(tt, ui.KeyEscape)
	if err := tt.RightClick("Light theme"); err != nil {
		t.Fatal(err)
	}
	menu(t, tt, "Archive")
	if !cardGone(c) {
		t.Error("not archived")
	}

	click(t, tt, "List menu")
	menu(t, tt, "Rename list")
	tt.Type("Later")
	press(tt, ui.KeyEnter)
	if list(lists[0]).Title != "Later" {
		t.Errorf("list %q", list(lists[0]).Title)
	}

	r := rect(t, tt, "List Doing")
	doubleClick(tt, ui.Point{X: r.X + 30, Y: r.Y + 20})
	tt.Type("Now")
	press(tt, ui.KeyEnter)
	if list(lists[1]).Title != "Now" {
		t.Errorf("double click rename gave %q", list(lists[1]).Title)
	}

	n := len(listsOf(b))
	doubleClick(tt, ui.Point{X: 700, Y: 800})
	tt.Type("Between")
	press(tt, ui.KeyEnter, ui.KeyEscape)
	if len(listsOf(b)) != n+1 {
		t.Error("no list from a double click on the board")
	}
}

func TestPointerPick(t *testing.T) {
	tt := start(t, "sample")
	click(t, tt, "Work")
	_, lists := work()

	tt.HoldModifiers(ui.Shift)
	click(t, tt, "Export a day as markdown")
	click(t, tt, "Light theme")
	tt.HoldModifiers(0)
	if len(pickedInOrder()) != 2 || at.Peek().Card != 0 {
		t.Fatalf("picked %v", pickedInOrder())
	}

	// Dragging one takes both.
	from := rect(t, tt, "Light theme")
	to := rect(t, tt, "List Waiting")
	tt.Drag(middle(from), ui.Point{X: to.X + to.W/2, Y: to.Y + to.H - 10})
	if n := len(cardsOf(lists[2])); n != 4 {
		t.Errorf("dropped %v", titles(lists[2]))
	}
	if pickActive() {
		t.Error("still picked")
	}

	tt.HoldModifiers(ui.Cmd)
	click(t, tt, "Light theme")
	tt.HoldModifiers(0)
	tt.ClickAt(ui.Point{X: 700, Y: 800})
	if pickActive() {
		t.Error("a click away should clear")
	}
}

func TestReorder(t *testing.T) {
	tt := start(t, "sample")
	boards := slices.Clone(liveBoards())
	tt.Drag(middle(rect(t, tt, "Reading")), middle(rect(t, tt, "Work")))
	if liveBoards()[0] != boards[1] {
		t.Errorf("boards %v, was %v", liveBoards(), boards)
	}

	goBoard(boards[0])
	tt.Frame()
	lists := slices.Clone(listsOf(boards[0]))
	r, to := rect(t, tt, "List Doing"), rect(t, tt, "List Next")
	tt.Drag(ui.Point{X: r.X + 40, Y: r.Y + 20}, ui.Point{X: to.X + 40, Y: to.Y + 20})
	if listsOf(boards[0])[0] != lists[1] {
		t.Errorf("lists %v, was %v", listsOf(boards[0]), lists)
	}

	c := cardNamed(t, "Export a day as markdown")
	openCard(c)
	tt.Frame()
	items := slices.Clone(itemsOf(c))
	tt.Drag(middle(rect(t, tt, "Open it after")), middle(rect(t, tt, "Pick the folder")))
	if itemsOf(c)[0] != items[2] {
		t.Errorf("items %v, was %v", itemsOf(c), items)
	}
}

func TestEditInPlace(t *testing.T) {
	tt := start(t, "sample")
	click(t, tt, "Work")
	c := cardNamed(t, "Scrollbars everywhere")
	click(t, tt, "Scrollbars everywhere")

	it := itemsOf(c)[0]
	click(t, tt, "Horizontal bar on the board")
	tt.Type("!")
	press(tt, ui.KeyEnter)
	if got := item(it).Text; got != "Horizontal bar on the board!" || itemEditing.Peek() != 0 {
		t.Errorf("item %q", got)
	}
	tt.Advance(time.Second)
	click(t, tt, "Vertical bar in lists and the card modal")
	tt.Key(ui.Cmd, ui.KeyA)
	tt.Type("Changed")
	press(tt, ui.KeyEscape)
	if got := item(itemsOf(c)[1]).Text; got != "Vertical bar in lists and the card modal" {
		t.Errorf("cancel kept %q", got)
	}

	click(t, tt, "Add an item")
	click(t, tt, "Description")
	if addingItem.Peek() {
		t.Error("a press outside should close the item field")
	}

	tt.Scroll(ui.Point{X: 700, Y: 700}, 0, 2000)
	tt.Advance(time.Second)
	e := eventsOf(c)
	var comment int64
	for _, i := range e {
		if event(i).Text == "Checked on a trackpad too." {
			comment = i
		}
	}
	click(t, tt, "Checked on a trackpad too.")
	tt.Type(" Twice.")
	press(tt, ui.KeyEnter)
	if got := event(comment).Text; got != "Checked on a trackpad too. Twice." {
		t.Errorf("comment %q", got)
	}
	shot(t, tt, "comments")

	click(t, tt, "File menu")
	menu(t, tt, "Rename")
	tt.Type("shot.png")
	press(tt, ui.KeyEnter)
	if got := file(filesOf(c)[0]).Name; got != "shot.png" {
		t.Errorf("file %q", got)
	}

	tt.ClickAt(ui.Point{X: 700, Y: 400})
	if at.Peek().Card != c {
		t.Error("a click on the sheet closed it")
	}
	tt.ClickAt(ui.Point{X: 100, Y: 500})
	if at.Peek().Card != 0 {
		t.Error("a click beside the sheet should close it")
	}
}

func TestDropAndPaste(t *testing.T) {
	tt := start(t, "sample")
	click(t, tt, "Work")
	c := cardNamed(t, "Quick capture window")
	click(t, tt, "Quick capture window")

	here, _ := filepath.Abs("main.go")
	tt.DropFiles(ui.Point{X: 700, Y: 300}, here)
	if card(c).Files != 1 {
		t.Fatalf("%d files after a drop", card(c).Files)
	}
	clipboardFiles = func() []string { return []string{here} }
	tt.Key(ui.Cmd, ui.KeyV)
	if card(c).Files != 2 {
		t.Errorf("%d files after ⌘V", card(c).Files)
	}
	if err := tt.Focus("Comment"); err != nil {
		t.Fatal(err)
	}
	tt.SetClipboard("main.go")
	tt.Command("paste")
	if card(c).Files != 3 || commentDraft.Peek() != "" {
		t.Errorf("%d files, draft %q after pasting a file while typing", card(c).Files, commentDraft.Peek())
	}
	clipboardFiles = func() []string { return nil }
	clipboardImage = func() []byte { return []byte("not really a PNG") }
	tt.SetClipboard("")
	tt.Command("paste")
	if card(c).Files != 4 {
		t.Errorf("%d files after pasting an image while typing", card(c).Files)
	}
	clipboardImage = func() []byte { return nil }
	press(tt, ui.KeyEscape, ui.KeyEscape)

	// Cards copy and paste through the Edit menu's commands too.
	n := len(cardsOf(listsOf(at.Peek().Board)[0]))
	press(tt, ui.KeyJ)
	tt.Command("copy")
	tt.Command("paste")
	if got := len(cardsOf(listsOf(at.Peek().Board)[0])); got != n+1 {
		t.Errorf("%d cards after copy and paste, were %d", got, n)
	}
}

// The smallest window still shows every tile whole.
func TestNarrowWindow(t *testing.T) {
	tt := start(t, "sample")
	tt.Resize(900, 560)
	tt.Frame()
	shot(t, tt, "narrow")
	for _, name := range []string{"Work", "New board"} {
		if r := rect(t, tt, name); r.X < 0 || r.X+r.W > 900 {
			t.Errorf("%s is cut off: %+v", name, r)
		}
	}
}

// A command sent to the running app shows at once and is one undo step.
func TestCommandWhileOpen(t *testing.T) {
	tt := start(t, "sample")
	click(t, tt, "Work")
	stop, err := serve(func(fn func()) { fn() })
	if err != nil {
		t.Fatal(err)
	}
	defer stop()

	_, lists := work()
	before := len(cardsOf(lists[0]))
	out, code, ok := cliSend([]string{"add", "card", "l1", "From the shell"}, "")
	if !ok || code != 0 {
		t.Fatal(ok, code, out)
	}
	tt.Frame()
	shot(t, tt, "cli")
	if !tt.HasText("From the shell") {
		t.Error("not on screen")
	}
	press(tt, ui.KeyU)
	if len(cardsOf(lists[0])) != before {
		t.Error("not undone")
	}
	if _, err := serve(func(fn func()) { fn() }); err == nil {
		t.Error("a second app should refuse to listen")
	}
}
