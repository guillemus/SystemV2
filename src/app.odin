package systemv2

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
	List,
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
	screen:        Screen,
	board:         Note_Id,
	page:          Note_Id,
	view:          View,
	peek:          Note_Id,
	peek_t:        f32, // how far the peek panel has slid in, 0 to 1
	peek_shown:    Note_Id, // what the panel shows while it slides out
	search:        bool,
	search_t:      f32,
	query:         string,
	scope:         Search_Scope,
	search_at:     int,
	filter:        bool,
	filter_tags:   Tag_Set,
	hide_done:     bool,
	tree_open:     map[Note_Id]bool,
	day_open:      map[Day]bool,
	earlier_open:  map[Note_Id]bool, // a Today task's subtasks done on earlier days
	older:         int, // how many more earlier days are shown
	back:          [dynamic]Place,
	forward:       [dynamic]Place,
	adding:        Note_Id, // the list whose "Add a note" field is open
	adding_text:   string,
	composer:      string,
	log_text:      string,
	subtask_text:  string,
	adding_sub:    Note_Id,
	fresh:         Note_Id, // a subtask just made, deleted if left empty
	fresh_ctx:     int,
	tag_menu:      Note_Id, // the note whose tag menu is open
	tag_at:        Vec2,
	tag_frame:     u64,
	tag_query:     string,
	more_log:      bool, // the peek shows its whole log
	only_list:     Note_Id, // the board shows just this list
	board_x:       f32, // how far the columns are scrolled sideways
	board_menu:    Board_Menu,
	board_menu_at: Vec2,
	board_menu_frame: u64,
	drag:          Drag,
	menu:          Note_Id, // a note whose ⋯ menu is open
	toast:         string,
	toast_t:       f64,
}

Drag :: struct {
	card:   Note_Id,
	grab:   Vec2, // where in the card it was taken
	size:   Vec2,
	list:   Note_Id, // the list it would drop into
	index:  int, // and before which card there
	active: bool,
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
	app.screen, app.board, app.page = p.screen, p.board, p.page
	app.filter = false
	app.board_menu = .None
	app.board_x = 0
	app.adding = 0
	app.menu = 0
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
	app.peek = 0
	switch n.kind {
	case .Board:
		go_board(nid)
	case .List:
		go_board(n.parent)
	case .Page, .Task:
		go({screen = .Page, page = nid})
		// Its place in the tree shows.
		for p := n.parent; p != 0; p = note(p).parent do app.tree_open[p] = true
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
	if note(nid).kind == .Task && app.screen != .Page do open_peek(nid)
	else do open_note(nid)
}

toast :: proc(s: string) {
	app.toast = s
	app.toast_t = ui.t
}

// set_ui sets a string of the app's own state, which isn't saved.
set_ui :: proc(s: ^string, v: string) {
	if s^ == v do return
	old := s^
	s^ = strings.clone(v)
	delete(old)
}
