package systemv2

import "app:db"
import "core:log"
import "core:os"
import "core:strconv"
import "core:strings"
import "libs:dui"

// SystemV2: one person's Trello-style boards. Boards of lists of cards, a
// card opening over its board, search over everything. Drawn with dui,
// immediate mode, and kept in one SQLite file.

ui: ^dui.UI

Screen :: db.Screen

Place :: struct {
	screen: Screen,
	board:  Board_Id,
	card:   Card_Id, // open over its board
}

// What's on screen and what's being edited in place. None of it is saved.
App :: struct {
	using at:     Place,
	viewer:       int, // a file shown full size
	search:       bool,
	query:        string,
	search_at:    int,
	new_board:    Board_Id, // just made: gone again if left unnamed
	renaming:     Board_Id,
	list_rename:  List_Id,
	adding_card:  List_Id,
	adding_list:  bool,
	list_at:      int, // where among the lists the new one goes
	list_opened:  int, // so each opening of its composer fades in again
	draft:        string, // what's typed in the open composer
	adding_item:  bool,
	item_editing: int,
	comment:      string,
	comment_edit: int,
	comment_sent: int, // still on its way from the composer
	file_rename:  int,
	labels_for:   Card_Id, // whose label picker is open
	labels_at:    Rect,
	label_query:  string,
	label_edit:   Label_Id,
}

app: App

place :: proc() -> Place {
	return app.at
}

// Back and forward go through the places visited, as in a browser.
@(private = "file")
back_stack: [dynamic]Place
@(private = "file")
forward_stack: [dynamic]Place

remember_place :: proc() {
	if len(back_stack) >= 200 do ordered_remove(&back_stack, 0)
	append(&back_stack, app.at)
	clear(&forward_stack)
}

go_back :: proc() {step_place(&back_stack, &forward_stack)}
go_forward :: proc() {step_place(&forward_stack, &back_stack)}

@(private = "file")
step_place :: proc(from, to: ^[dynamic]Place) {
	for len(from) > 0 {
		p := pop(from)
		if p.board != 0 && board_gone(p.board) do continue
		if p == app.at do continue
		append(to, app.at)
		set_place(p, remember = false)
		return
	}
}

set_place :: proc(p: Place, remember := true) {
	if remember && p != app.at do remember_place()
	app.at = p
	if p.card != 0 && card_gone(p.card) do app.card = 0
	if p.board != 0 && board_gone(p.board) do app.at = {}
	app.viewer = 0
	app.adding_card, app.adding_list, app.list_rename, app.renaming = 0, false, 0, 0
	close_card_edits()
	blur_field()
}

board_gone :: proc(b: Board_Id) -> bool {return board(b).id == 0 || board(b).archived != 0}
card_gone :: proc(c: Card_Id) -> bool {return card(c).id == 0 || card(c).archived != 0}

// The place as the database last had it.
@(private = "file")
saved: Place

// restore_place goes back to where the app was left, as far as that's still there.
@(private = "file")
restore_place :: proc() {
	row, err := db.place_get()
	check(err)
	p := Place{row.screen, row.board, row.card}
	saved = p
	if p.board != 0 && board_gone(p.board) do p = {}
	if p.screen == .Board && p.board == 0 do p = {}
	if p.card != 0 && (card_gone(p.card) || board_of(p.card) != p.board) do p.card = 0
	app.at = p
}

@(private = "file")
save_place :: proc() {
	if app.at == saved do return
	saved = app.at
	check(db.place_set(saved.screen, saved.board, saved.card))
}

go_boards :: proc() {set_place({screen = .Boards})}
go_archived :: proc() {set_place({screen = .Archived})}
go_board :: proc(b: Board_Id) {set_place({screen = .Board, board = b})}

open_card :: proc(c: Card_Id) {
	set_place({screen = .Board, board = board_of(c), card = c})
	set_card_opened(c)
}

close_card :: proc() {
	if app.card != 0 do remember_place()
	app.card = 0
	app.viewer = 0
	close_card_edits()
	blur_field()
}

close_card_edits :: proc() {
	app.adding_item, app.item_editing, app.comment_edit, app.file_rename, app.comment_sent = false, 0, 0, 0, 0
	app.labels_for, app.label_edit = 0, 0
}

// set_ui sets one of the app's own strings.
set_ui :: proc(s: ^string, v: string) {
	if s^ == v do return
	delete(s^)
	s^ = strings.clone(v)
}

main :: proc() {
	context.logger = log.create_console_logger(.Warning, {.Level})
	pin_now()
	// --dui-* options go to dui's test harness (tools/shots.nu), not the CLI.
	if len(os.args) > 1 && !strings.has_prefix(os.args[1], "--dui-") do os.exit(cli_main(os.args[1:]))

	cli_serve_init()
	store_open()
	restore_place()
	history_init()

	config := dui.Config {
		title = "SystemV2",
		size = {1440, 900},
		min_size = {900, 560},
		styles = styles(),
		own_fonts = true,
		gpu_setup = load_fonts,
		custom_titlebar = true,
		drawn_menus = true,
		maximize = true,
		poll = proc(_: ^dui.UI, _: rawptr) -> bool {return cli_serve_waiting()},
		poll_every = 1,
	}
	if s := os.get_env("SV2_SIZE", context.temp_allocator); s != "" {
		if i := strings.index_byte(s, 'x'); i > 0 {
			w, _ := strconv.parse_int(s[:i])
			h, _ := strconv.parse_int(s[i + 1:])
			config.size = {i32(w), i32(h)}
			config.maximize = false
		}
	}
	code := dui.run(config, frame)
	cli_serve_stop()
	db.close()
	if code != 0 do os.exit(code)
}

frame :: proc(u: ^dui.UI) {
	ui = u
	if dui.quit_requested(ui) do dui.quit(ui)
	cache_frame()
	cli_serve_frame()
	probe_take()
	history_begin()
	global_keys()

	if dui.column(ui, {width = dui.grow(), height = dui.grow(), fill = BG}) {
		switch app.screen {
		case .Boards:
			boards_screen()
		case .Board:
			board_screen()
		case .Archived:
			archived_screen()
		}
	}
	card_modal()
	viewer()
	label_picker()
	search_palette()
	escape_keys()

	history_commit()
	edit_end_frame()

	save_place()
	// What changed after it was drawn shows on the next frame.
	if cache_changed() do dui.wake(ui, ui.time + 0.01)
	free_all(context.temp_allocator)
}

// global_keys work anywhere a field doesn't take them.
global_keys :: proc() {
	if dui.key_pressed(ui, .K, {.Cmd}) || dui.app_command(ui, .Find) {
		if app.search do close_search()
		else do open_search()
	}
	history_keys()
	nav := dui.navigated(ui)
	if dui.key_pressed(ui, .Left_Bracket, {.Cmd}) do nav = -1
	if dui.key_pressed(ui, .Right_Bracket, {.Cmd}) do nav = 1
	if editing_id() == 0 && !app.search {
		if dui.key_pressed(ui, .Left, {.Cmd}) do nav = -1
		if dui.key_pressed(ui, .Right, {.Cmd}) do nav = 1
	}
	if nav < 0 do go_back()
	if nav > 0 do go_forward()
}

// escape_keys run last, so an open menu or field takes Escape first.
escape_keys :: proc() {
	open := app.search || app.labels_for != 0 || app.viewer != 0 || app.card != 0
	if !open || editing_id() != 0 || !dui.key_pressed(ui, .Escape) do return
	switch {
	case app.search:
		close_search()
	case app.labels_for != 0:
		app.labels_for = 0
	case app.viewer != 0:
		app.viewer = 0
	case app.card != 0:
		close_card()
	}
}
