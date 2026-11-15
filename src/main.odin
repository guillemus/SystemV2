package systemv2

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:strings"

// A small Obsidian: a daily log, boards of tasks and a tree of notes, where
// everything is a note. Drawn immediate mode with SDL3's GPU API.

main :: proc() {
	if len(os.args) > 1 && os.args[1] == "ctl" do os.exit(ctl_main())
	w, h: i32 = 1440, 900
	if s := os.get_env("SV2_SIZE", context.temp_allocator); s != "" {
		if i := strings.index_byte(s, 'x'); i > 0 {
			ww, _ := strconv.parse_int(s[:i])
			hh, _ := strconv.parse_int(s[i + 1:])
			w, h = i32(ww), i32(hh)
		}
	}
	script_init()
	platform_init(w, h, (script_running() || control_wanted()) && os.get_env("SV2_SHOW", context.temp_allocator) == "")
	gpu_init()
	atlas_init()
	font_init()
	icons_init()

	db.today = current_day()
	db_open()
	app.screen = .Today
	app.tree_open[find_by_title("projects")] = true
	app.tree_open[find_by_title("notes app")] = true
	app.day_open[db.today - 1] = true
	control_init()

	density := plat.density
	// A click acts partway through a frame, after what's above it was drawn,
	// and what's under the mouse is known only once a frame is done; so input
	// is followed by two more frames, for the screen to catch up with it.
	settle := 0
	for !plat.quit {
		// Sleep until something happens, unless something is moving.
		wait := !ui.busy && !script_running() && settle == 0 && script.bench == 0
		if settle > 0 do settle -= 1
		timeout: f64 = -1
		if ui.wake_at > 0 do timeout = max(ui.wake_at - now(), 0)
		if db.dirty do timeout = timeout < 0 ? 0.6 : min(timeout, 0.6)
		platform_poll(wait, timeout)
		if plat.input do settle = 2
		if plat.density != density {
			density = plat.density
			atlas_reset()
		}
		script_step()

		// The day turns over while the app is open.
		if d := current_day(); d != db.today do db.today = d

		t0 := now()
		frame()
		work := (now() - t0) * 1000
		control_frame(work)
		if script.bench > 0 {
			script.bench_n += 1
			script.bench_sum += work
			script.bench_max = max(script.bench_max, work)
			script.bench -= 1
			if script.bench == 0 do say("bench: %d frames, %.2f ms of work a frame on average, slowest %.2f ms", script.bench_n, script.bench_sum / f64(script.bench_n), script.bench_max)
		}

		if db.dirty && now() - db.dirty_at > 0.5 do db_save()
		free_all(context.temp_allocator)
	}
	db_save()
}

frame :: proc() {
	ui_begin()
	edit_begin()
	draw_begin()
	if atlas.full do atlas_reset()

	global_keys()

	main_rect := Rect{SIDEBAR, TOP, plat.w - SIDEBAR, plat.h - TOP}
	switch app.screen {
	case .Today:
		today_screen(main_rect)
	case .Board:
		board_screen(main_rect)
	case .Page:
		page_screen(main_rect)
	}
	sidebar()
	top_bar()
	peek_panel()
	tag_menu()
	link_suggest_draw()
	search_palette()
	draw_toast()

	edit_end()
	ui_end()
	atlas_flush()
	platform_show()
	gpu_frame(BG)
}

// global_keys are the shortcuts that work anywhere, unless a field took them.
global_keys :: proc() {
	if key(.K, {.Cmd}) || (ed.id == 0 && key(.Slash)) {
		if app.search do close_search()
		else do open_search()
	}
	if key(.N, {.Cmd}) do new_page(0)
	if key(.F, {.Cmd, .Ctrl}) do toggle_fullscreen()
	if key(.Num1, {.Cmd}) do go_today()
	if key(.Left, {.Cmd}) && ed.id == 0 do go_back()
	if key(.Right, {.Cmd}) && ed.id == 0 do go_forward()
	if ed.id == 0 && key(.N) do new_page(0)
	if ed.id == 0 && key(.Escape) {
		if app.search do close_search()
		else if app.tag_menu != 0 do app.tag_menu = 0
		else if app.board_menu != .None do app.board_menu = .None
		else if app.peek != 0 do app.peek = 0
		else if app.screen == .Page do go_back()
	}
}

draw_toast :: proc() {
	if app.toast == "" do return
	age := ui.t - app.toast_t
	if age > 2.2 {
		app.toast = ""
		return
	}
	wake_in(2.2 - age + 0.01)
	st := style(.Medium, 13, TEXT)
	w := measure(app.toast, st) + 28
	r := Rect{(SIDEBAR + plat.w - w) / 2, plat.h - 64, w, 36}
	shadow(r, 9, {0, 10}, 24, 0, {0, 0, 0, 100})
	rrect(r, 9, CARD)
	stroke(r, 9, 1, LINE)
	mid_text(r.x + 14, r.y + 18, app.toast, st)
}

_ :: fmt
_ :: mem
