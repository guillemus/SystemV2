package systemv2

import "core:fmt"
import "core:strings"

// What's on screen, apart from the notes themselves: which screen, which
// board view, what's open over it. Per-note UI state sits in maps by id
// rather than on the notes.

Screen :: enum u8 {
	Today,
	Board,
	Page, // a task or a note, shown whole
}

View :: enum u8 {
	Board,
	Table,
}

Search_Scope :: enum u8 {
	All,
	Tasks,
	Notes,
	Days,
}

Place :: struct {
	screen: Screen,
	board:  Note_Id,
	page:   Note_Id,
}

App :: struct {
	screen:       Screen,
	board:        Note_Id,
	page:         Note_Id,
	view:         View,
	search:       bool,
	search_t:     f32,
	query:        string,
	scope:        Search_Scope,
	search_at:    int,
	day_open:     map[Day]bool,
	older:        int, // how many more earlier days are shown
	back:         [dynamic]Place,
	forward:      [dynamic]Place,
	adding:       Note_Id, // the list whose "Add a card" field is open
	adding_text:  string,
	composer:     string,
	log_text:     string,
	fresh:        Note_Id, // a subtask just made, deleted if left empty
	fresh_ctx:    int,
	board_x:      f32, // how far the columns are scrolled sideways
	board_x_to:   f32, // and where that is gliding to
	show_list:    Note_Id, // a list just made, scrolled into view
	drag:         Drag,
	drop:         Drop,
	tree_drag:    Tree_Drag,
	list_menu:    Note_Id, // the task whose "Move to list" menu is open
	list_at:      Vec2,
	list_frame:   u64,
	list_query:   string,
	menu:         Menu, // the right-click menu
	renaming:     Note_Id, // a sidebar row being renamed in place
	toast:        string,
	toast_t:      f64,
	toast_undo:   bool, // the toast offers to undo a delete
}

// A page dragged in the sidebar tree, and where it would land.
Tree_Drag :: struct {
	page:     Note_Id,
	parent:   Note_Id,
	index:    int,
	ok:       bool,
	mark:     Rect, // the line between rows, or the row it would go into
	into:     bool,
	hover:    Note_Id, // a closed row held over, opened after a moment
	hover_at: f64,
}

Drag :: struct {
	card:   Note_Id,
	col:    Note_Id, // or a whole list, dragged by its head
	grab:   Vec2, // where in the card it was taken
	size:   Vec2,
	list:   Note_Id, // the list it would drop into
	index:  int, // and before which card there
	active: bool,
	tilt:   f32, // degrees, leaning into the way it moves
	vx:     f32, // how fast it moves sideways, points a second
	last:   Vec2,
}

// A card or list let go, flying from the mouse to where it landed.
Drop :: struct {
	card, col: Note_Id,
	from, to:  Vec2,
	size:      Vec2,
	tilt:      f32,
	t:         f32, // 0 to 1
	seen:      bool, // its place was found this frame
}

app: App

place :: proc() -> Place {
	return {app.screen, app.board, app.page}
}

go :: proc(p: Place) {
	if p == place() do return
	append(&app.back, place())
	clear(&app.forward)
	set_place(p)
}

set_place :: proc(p: Place) {
	// A note made and left without a word in it goes again.
	if app.screen == .Page && app.page != p.page && app.page != 0 {
		n := note(app.page)
		if !n.deleted && n.kind == .Page && n.title == "" && n.body == "" && len(kids_of(app.page)) == 0 do drop_note(app.page)
	}
	app.screen, app.board, app.page = p.screen, p.board, p.page
	app.board_x, app.board_x_to = 0, 0
	app.adding = 0
	app.menu = {}
	outline_clear()
	blur()
	scroll_reset(id("main"))
}

go_back :: proc() {
	if len(app.back) == 0 do return
	append(&app.forward, place())
	set_place(pop(&app.back))
}

go_forward :: proc() {
	if len(app.forward) == 0 do return
	append(&app.back, place())
	set_place(pop(&app.forward))
}

go_today :: proc() {
	go({screen = .Today})
}

go_board :: proc(b: Note_Id) {
	go({screen = .Board, board = b})
}

// open_note shows a task or page whole; a board opens as a board.
open_note :: proc(nid: Note_Id) {
	n := note(nid)
	switch n.kind {
	case .Board:
		go_board(nid)
	case .List:
		go_board(n.parent)
	case .Page, .Task:
		go({screen = .Page, page = nid})
		// Its place in the tree shows.
		for p := n.parent; p != 0; p = note(p).parent do unshut(p)
	}
}

// follow_link goes where [[title]] points.
follow_link :: proc(title: string) {
	if title == "today" || title == "Today" {
		go_today()
		return
	}
	nid := find_by_title(title)
	if nid == 0 {
		// A link to nothing makes the note, as in Obsidian.
		nid = new_note(.Page, 0, title)
	}
	open_note(nid)
}

// unshut opens a note in the sidebar, to show what's inside it.
unshut :: proc(nid: Note_Id) {
	if !note(nid).shut do return
	note(nid).shut = false
	touch()
}

toast :: proc(s: string, undo := false) {
	// Callers pass temp strings, which die at the end of the frame.
	delete(app.toast)
	app.toast = strings.clone(s)
	app.toast_t = ui.t
	app.toast_undo = undo
}

// remove deletes a note for good, but says so with a way back.
remove :: proc(nid: Note_Id) {
	n := note(nid)
	title := n.title == "" ? "Untitled" : n.title
	delete_note(nid)
	toast(fmt.tprintf("Deleted “%s”", title), true)
}

undo_remove :: proc() {
	nid := undo_delete()
	delete(app.toast)
	app.toast = ""
	if nid == 0 do return
	toast(fmt.tprintf("Restored “%s”", note(nid).title == "" ? "Untitled" : note(nid).title))
}

// set_ui sets a string of the app's own state, which isn't saved.
set_ui :: proc(s: ^string, v: string) {
	if s^ == v do return
	old := s^
	s^ = strings.clone(v)
	delete(old)
}
