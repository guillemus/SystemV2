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
	if len(os.args) > 1 do os.exit(cli_main(os.args[1:]))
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
	cli_serve_init()
	db_open()
	app.screen = .Today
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
		cli_serve_frame()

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
	cli_serve_stop()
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
	board_lifted()
	list_menu()
	context_menu()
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
	if ed.id == 0 && key(.Z, {.Cmd}) && len(undo_ids) > 0 do undo_remove()
	if ed.id == 0 && key(.Escape) {
		if app.search do close_search()
		else if app.list_menu != 0 do app.list_menu = 0
		else if app.screen == .Page do go_back()
	}
}

draw_toast :: proc() {
	if app.toast == "" do return
	age := ui.t - app.toast_t
	life := app.toast_undo ? 6.0 : 2.2
	if age > life {
		delete(app.toast)
		app.toast = ""
		return
	}
	wake_in(life - age + 0.01)
	st := style(.Medium, 13, TEXT)
	ust := style(.Semibold, 13, ACCENT)
	uw := app.toast_undo ? measure("Undo", ust) + 16 : 0
	w := measure(app.toast, st) + 28 + uw
	r := Rect{(SIDEBAR + plat.w - w) / 2, plat.h - 64, w, 36}
	shadow(r, 9, {0, 10}, 24, 0, {0, 0, 0, 100})
	rrect(r, 9, CARD)
	stroke(r, 9, 1, LINE)
	block(r)
	mid_text(r.x + 14, r.y + 18, app.toast, st)
	if app.toast_undo {
		ur := Rect{r.x + r.width - uw - 6, r.y + 5, uw, 26}
		uid := id("toast-undo")
		if clicked(uid, ur) do undo_remove()
		if ui.hot == uid do rrect(ur, 6, RAISED)
		mid_text(ur.x + 8, r.y + 18, "Undo", ust)
	}
}

_ :: fmt
_ :: mem
