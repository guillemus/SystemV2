package systemv2

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "libs:dui"

// A small Obsidian: a daily log, boards of tasks and a tree of notes, where
// everything is a note. Drawn with dui, immediate mode.

ui: ^dui.UI

main :: proc() {
	// --dui-* options go to dui's test harness (tools/shots.nu), not the CLI.
	if len(os.args) > 1 && !strings.has_prefix(os.args[1], "--dui-") do os.exit(cli_main(os.args[1:]))

	db.today = current_day()
	cli_serve_init()
	db_open()
	history_init()
	app.screen = .Today
	app.day_open[db.today - 1] = true

	config := dui.Config {
		title = "Notes",
		size = {1440, 900},
		min_size = {980, 560},
		styles = styles(),
		own_fonts = true,
		gpu_setup = load_fonts,
		custom_titlebar = true,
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
	db_save()
	cli_serve_stop()
	if code != 0 do os.exit(code)
}

frame :: proc(u: ^dui.UI) {
	ui = u
	if dui.quit_requested(ui) {
		db_save()
		dui.quit(ui)
	}
	cli_serve_frame()
	if d := current_day(); d != db.today do db.today = d
	dui.wake(ui, ui.time + 60)

	history_begin()
	global_keys()

	if dui.column(ui, {width = dui.grow(), height = dui.grow(), fill = BG}) {
		top_bar()
		if dui.row(ui, {width = dui.grow(), height = dui.grow()}) {
			sidebar()
			dui.leaf(ui, {width = dui.fixed(1), height = dui.grow(), fill = LINE})
			if dui.column(ui, {width = dui.grow(), height = dui.grow(), clip = true}) {
				switch app.screen {
				case .Today:
					today_screen()
				case .Board:
					board_screen()
				case .Page:
					page_screen()
				}
			}
		}
		list_menu()
		search_palette()
		draw_toast()
	}

	history_commit()
	edit_end_frame()

	if db.dirty {
		if ui.time - db.dirty_at > 0.5 do db_save()
		else do dui.wake(ui, db.dirty_at + 0.55)
	}
	free_all(context.temp_allocator)
}

// global_keys are the shortcuts that work anywhere, unless a field takes
// them.
global_keys :: proc() {
	editing := editing_id() != 0
	if dui.shortcut(ui, {.Cmd}, .K) ||
	   dui.app_command(ui, .Find) ||
	   (!editing && ui.focus == 0 && dui.key_pressed(ui, .Slash)) {
		if app.search do close_search()
		else do open_search()
	}
	if dui.app_command(ui, .New) do new_page(0)
	if !editing && ui.focus == 0 && dui.key_pressed(ui, .N) do new_page(0)
	if dui.shortcut(ui, {.Cmd}, .N1) do go_today()
	if dui.shortcut(ui, {.Cmd}, .Left) do go_back()
	if dui.shortcut(ui, {.Cmd}, .Right) do go_forward()
	history_keys()
	if !editing && !outline_selecting() && dui.key_pressed(ui, .Escape) {
		if app.search do close_search()
		else if app.list_menu != 0 do app.list_menu = 0
		else if app.screen == .Page do go_back()
	}
}

draw_toast :: proc() {
	age := ui.time - app.toast_t
	life := app.toast_undo ? 6.0 : 2.2
	visible := app.toast != "" && age < life
	if app.toast != "" && !visible {
		delete(app.toast)
		app.toast = ""
	}
	if visible do dui.wake(ui, app.toast_t + life + 0.01)
	if dui.box(
		ui,
		{
			position = .Absolute,
			anchor = {0, 1},
			pivot = {0, 1},
			offset = {SIDEBAR / 2, -28},
			width = dui.grow(),
			dir = .Row,
			justify = .Center,
		},
	) {
		if dui.presence(
			ui,
			visible,
			{
				from = {translate = {0, 8}, opacity = 0},
				timing = {duration = 0.18},
				dir = .Row,
				align = .Center,
				gap = 10,
				height = dui.fixed(36),
				padding = {14, 0, 6, 0},
				radius = 9,
				fill = CARD,
				border = LINE,
				border_width = 1,
				shadow = {color = {0, 0, 0, 100}, offset = {0, 10}, blur = 24},
				role = .Status,
			},
		) {
			txt(app.toast, 13, TEXT, .Medium)
			if app.toast_undo {
				if dui.box(
					ui,
					{
						height = dui.fixed(26),
						padding = {8, 0, 8, 0},
						align = .Center,
						radius = 6,
						hover = {fill = RAISED},
						clickable = true,
						cursor = .Pointer,
						role = .Button,
						label = "Undo",
					},
				) {
					txt("Undo", 13, ACCENT, .Semibold)
				}
				if dui.interact(ui, ui.last_id).clicked do undo_remove()
			} else {
				dui.gap(ui, 8)
			}
		}
	}
}

_ :: fmt
