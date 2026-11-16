package systemv2

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

// A scripted run, for checking screens against the designs and driving the
// app without a person: $SV2_DO holds steps, ; apart, run one a frame with a
// hidden window. Clicks arrive as real input would: the mouse moves there,
// then the button goes down, then up, a frame each.
//
//   shot:path.png   save this frame
//   go:today|board|task|note
//   view:board|table
//   click:x,y  dbl:x,y  move:x,y  down:x,y  up:x,y
//   type:text  key:enter|esc|tab|backspace|left|right|up|down|cmd+a|...
//   rclick:x,y  wheel:dy  hwheel:dx  swheel:dy  open:title  search:query
//   wait  idle
//   state  frames  mem  bench:N  quit (see control.odin)

Script :: struct {
	steps:   [dynamic]string,
	at:      int,
	pending: [dynamic]string, // the rest of a step that takes several frames
	on:      bool,
	idle:    f64, // waiting since then for nothing to move, 0 for not
	// bench:N draws N frames back to back and says how long they took.
	bench:     int,
	bench_n:   int,
	bench_sum: f64,
	bench_max: f64,
}

script: Script

script_init :: proc() {
	s := os.get_env("SV2_DO", context.temp_allocator)
	if s == "" do return
	script.on = true
	for part in strings.split(s, ";") {
		p := strings.trim_left_space(part)
		if strings.trim_space(p) != "" do append(&script.steps, strings.clone(p))
	}
}

script_running :: proc() -> bool {
	return script.on
}

@(private = "file")
point :: proc(s: string) -> Vec2 {
	i := strings.index_byte(s, ',')
	if i < 0 do return {}
	x, _ := strconv.parse_f32(s[:i])
	y, _ := strconv.parse_f32(s[i + 1:])
	return {x, y}
}

@(private = "file")
key_named :: proc(s: string) -> (Key, Mods) {
	m: Mods
	name := s
	for {
		i := strings.index_byte(name, '+')
		if i < 0 do break
		switch name[:i] {
		case "cmd":
			m += {.Cmd}
		case "shift":
			m += {.Shift}
		case "alt":
			m += {.Alt}
		case "ctrl":
			m += {.Ctrl}
		}
		name = name[i + 1:]
	}
	switch name {
	case "enter":
		return .Enter, m
	case "esc":
		return .Escape, m
	case "tab":
		return .Tab, m
	case "backspace":
		return .Backspace, m
	case "delete":
		return .Delete, m
	case "left":
		return .Left, m
	case "right":
		return .Right, m
	case "up":
		return .Up, m
	case "down":
		return .Down, m
	case "a":
		return .A, m
	case "b":
		return .B, m
	case "c":
		return .C, m
	case "d":
		return .D, m
	case "e":
		return .E, m
	case "f":
		return .F, m
	case "h":
		return .H, m
	case "i":
		return .I, m
	case "n":
		return .N, m
	case "p":
		return .P, m
	case "k":
		return .K, m
	case "v":
		return .V, m
	case "x":
		return .X, m
	case "z":
		return .Z, m
	}
	return .None, m
}

// script_step feeds this frame's part of the current step.
script_step :: proc() {
	if !script.on do return
	if script.bench > 0 do return
	if script.idle > 0 {
		if ui.busy && now() - script.idle < 5 do return
		script.idle = 0
	}
	if len(script.pending) > 0 {
		run(pop_front(&script.pending))
		return
	}
	if script.at >= len(script.steps) {
		if control.on do control_done()
		else do plat.quit = true
		return
	}
	s := script.steps[script.at]
	script.at += 1
	run(s)
}

@(private = "file")
run :: proc(s: string) {
	i := strings.index_byte(s, ':')
	cmd, arg := s, ""
	if i >= 0 do cmd, arg = s[:i], s[i + 1:]
	switch cmd {
	case "shot":
		gpu.shot = arg
	case "go":
		switch arg {
		case "today":
			go_today()
		case "board":
			if bs := of_kind(.Board); len(bs) > 0 do go_board(bs[0])
		case "task":
			open_note(find_by_title("Scrollbars everywhere"))
		case "note":
			open_note(find_by_title("SystemV2"))
		}
	case "view":
		switch arg {
		case "board":
			app.view = .Board
		case "table":
			app.view = .Table
		}
	case "open":
		open_note(find_by_title(arg))
	case "search":
		open_search()
		set_text(&app.query, arg)
	case "rclick":
		plat.mouse = point(arg)
		plat.rpressed = true
	case "move":
		plat.mouse = point(arg)
	case "down":
		plat.mouse = point(arg)
		plat.down, plat.pressed, plat.clicks = true, true, 1
	case "up":
		plat.mouse = point(arg)
		plat.down, plat.released = false, true
	case "click", "dbl", "triple":
		plat.mouse = point(arg)
		n := cmd == "click" ? 1 : cmd == "dbl" ? 2 : 3
		for k in 1 ..= n {
			append(&script.pending, fmt.aprintf("press:%s,%d", arg, k))
			append(&script.pending, fmt.aprintf("up:%s", arg))
		}
	case "press":
		parts := strings.split(arg, ",", context.temp_allocator)
		x, _ := strconv.parse_f32(parts[0])
		y, _ := strconv.parse_f32(parts[1])
		c, _ := strconv.parse_int(parts[2])
		plat.mouse = {x, y}
		plat.down, plat.pressed, plat.clicks = true, true, c
	case "type":
		append(&plat.events, Input_Event{kind = .Text, text = strings.clone(arg, context.temp_allocator)})
	case "key":
		k, m := key_named(arg)
		append(&plat.events, Input_Event{kind = .Key, key = k, mods = m})
		plat.mods = m
	case "wheel", "hwheel", "swheel":
		// swheel is a mouse wheel notch with Shift held.
		v, _ := strconv.parse_f32(arg)
		if cmd == "hwheel" do plat.wheel.x = v
		else do plat.wheel.y = v
		if cmd == "swheel" {
			plat.wheel_step = true
			plat.mods = {.Shift}
		}
	case "wait":
	case "idle":
		script.idle = now()
	case:
		if !control_step(cmd, arg) do say("unknown step %q", s)
	}
}
