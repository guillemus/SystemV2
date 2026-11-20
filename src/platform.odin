package systemv2

import "base:intrinsics"
import "base:runtime"
import "core:c"
import "core:fmt"
import "core:image/png"
import "core:os"
import "core:strings"
import "core:sync"
import sdl "vendor:sdl3"

// The window, the clock and the real keyboard and mouse, through SDL3. Input
// is gathered once a frame into a still picture plus an ordered queue of key
// and text events, so typing fast never reorders keys and characters.

Key :: enum u8 {
	None,
	Left,
	Right,
	Up,
	Down,
	Home,
	End,
	Page_Up,
	Page_Down,
	Backspace,
	Delete,
	Enter,
	Tab,
	Escape,
	Space,
	A,
	B,
	C,
	D,
	E,
	F,
	H,
	I,
	K,
	N,
	P,
	V,
	X,
	Y,
	Z,
	Slash,
	Num1,
	Num2,
	Num3,
}

Mods :: bit_set[enum u8 {
	Shift,
	Ctrl,
	Alt,
	Cmd,
}]

Input_Kind :: enum u8 {
	Key,
	Text,
}

Input_Event :: struct {
	kind:   Input_Kind,
	key:    Key,
	mods:   Mods,
	repeat: bool,
	text:   string, // for Text, in the frame's temp memory
	used:   bool, // a widget acted on it, so nothing after it should
}

Cursor :: enum u8 {
	Default,
	Text,
	Pointer,
	Grab,
	Grabbing,
	Resize_EW,
}

Platform :: struct {
	window:     ^sdl.Window,
	shown:      bool,
	quit:       bool,
	w, h:       f32, // window size in points
	density:    f32, // pixels per point
	mouse:      Vec2,
	down:       bool,
	pressed:    bool,
	released:   bool,
	clicks:     int, // 1, 2 or 3 on the press that made them
	rpressed:   bool,
	wheel:      Vec2,
	wheel_step: bool, // the wheel came from a mouse's notches, not a trackpad
	mods:       Mods,
	events:     [dynamic]Input_Event,
	// The input method's text being composed, shown in place until committed.
	ime:        string,
	ime_caret:  int,
	cursors:    [Cursor]^sdl.Cursor,
	cursor:     Cursor,
	input:      bool, // anything came in for this frame
	hidden:     bool, // a scripted run never shows its window
	dropped:    [dynamic]string, // files dropped on the window or picked, this frame
	full:       bool, // the window is full screen, with no traffic lights to make room for
	no_drag:    [4]Rect, // what in the top bar takes clicks instead of moving the window
}

// Files picked in the open dialog arrive on whatever thread the system
// calls back on; they wait here for the next frame.
picked: struct {
	lock:  sync.Mutex,
	paths: [dynamic]string,
}

pick_files :: proc() {
	cb :: proc "c" (userdata: rawptr, list: [^]cstring, filter: c.int) {
		context = runtime.default_context()
		if list == nil do return
		sync.lock(&picked.lock)
		defer sync.unlock(&picked.lock)
		for i := 0; list[i] != nil; i += 1 do append(&picked.paths, strings.clone(string(list[i])))
		e: sdl.Event
		e.type = .USER
		_ = sdl.PushEvent(&e)
	}
	sdl.ShowOpenFileDialog(cb, nil, plat.window, nil, 0, nil, true)
}

plat: Platform

die :: proc(what: string) -> ! {
	fmt.eprintfln("systemv2: %s failed: %s", what, sdl.GetError())
	os.exit(1)
}

// window_icon gives the Dock an icon when run as a bare binary; the .app
// bundle (mise run app) has its own.
@(private = "file")
window_icon :: proc() {
	img, err := png.load_from_bytes(#load("../assets/icon.png"), {.alpha_add_if_missing}, context.temp_allocator)
	if err != nil || img.depth != 8 do return
	surf := sdl.CreateSurfaceFrom(i32(img.width), i32(img.height), .RGBA32, raw_data(img.pixels), i32(img.width * 4))
	if surf == nil do return
	_ = sdl.SetWindowIcon(plat.window, surf)
	sdl.DestroySurface(surf)
}

platform_init :: proc(w, h: i32, hidden, maximized: bool) {
	_ = sdl.SetHint(sdl.HINT_MAC_SCROLL_MOMENTUM, "1")
	if !sdl.Init({.VIDEO}) do die("SDL_Init")

	plat.hidden = hidden
	w, h := w, h
	area: sdl.Rect
	fill := maximized && !hidden && sdl.GetDisplayUsableBounds(sdl.GetPrimaryDisplay(), &area)
	if fill do w, h = area.w, area.h
	plat.window = sdl.CreateWindow("Notes", w, h, {.RESIZABLE, .HIGH_PIXEL_DENSITY, .HIDDEN})
	if plat.window == nil do die("SDL_CreateWindow")
	if fill do _ = sdl.SetWindowPosition(plat.window, area.x, area.y)
	_ = sdl.SetWindowMinimumSize(plat.window, 980, 560)
	window_icon()
	window_chrome()
	_ = sdl.StartTextInput(plat.window)

	plat.cursors = {
		.Default   = sdl.CreateSystemCursor(.DEFAULT),
		.Text      = sdl.CreateSystemCursor(.TEXT),
		.Pointer   = sdl.CreateSystemCursor(.POINTER),
		.Grab      = sdl.CreateSystemCursor(.MOVE),
		.Grabbing  = sdl.CreateSystemCursor(.MOVE),
		.Resize_EW = sdl.CreateSystemCursor(.EW_RESIZE),
	}
	platform_sizes()

	sync.lock(&picked.lock)
	for p in picked.paths {
		append(&plat.dropped, strings.clone(p, context.temp_allocator))
		delete(p)
	}
	clear(&picked.paths)
	sync.unlock(&picked.lock)
}

platform_show :: proc() {
	if plat.shown || plat.hidden do return
	plat.shown = true
	_ = sdl.ShowWindow(plat.window)
	_ = sdl.RaiseWindow(plat.window)
}

toggle_fullscreen :: proc() {
	full := .FULLSCREEN in sdl.GetWindowFlags(plat.window)
	_ = sdl.SetWindowFullscreen(plat.window, !full)
}

platform_sizes :: proc() {
	w, h: i32
	_ = sdl.GetWindowSize(plat.window, &w, &h)
	plat.w, plat.h = f32(w), f32(h)
	plat.full = .FULLSCREEN in sdl.GetWindowFlags(plat.window)
	plat.density = sdl.GetWindowPixelDensity(plat.window)
	if plat.density <= 0 do plat.density = 1
}

now :: proc() -> f64 {
	return f64(sdl.GetTicksNS()) / 1e9
}

// platform_poll takes in what happened since the last frame. With wait set it
// sleeps until something happens, or until timeout seconds pass.
platform_poll :: proc(wait: bool, timeout: f64) {
	plat.pressed, plat.released, plat.rpressed = false, false, false
	plat.wheel = {}
	plat.wheel_step = false
	plat.input = false
	clear(&plat.events)
	clear(&plat.dropped)

	e: sdl.Event
	if wait {
		ms := i32(clamp(timeout * 1000, 0, 1e6))
		if timeout < 0 {
			if sdl.WaitEvent(&e) do platform_event(&e)
		} else if sdl.WaitEventTimeout(&e, ms) {
			platform_event(&e)
		}
	}
	for sdl.PollEvent(&e) do platform_event(&e)

	m := sdl.GetModState()
	plat.mods = {}
	if .LSHIFT in m || .RSHIFT in m do plat.mods += {.Shift}
	if .LCTRL in m || .RCTRL in m do plat.mods += {.Ctrl}
	if .LALT in m || .RALT in m do plat.mods += {.Alt}
	if .LGUI in m || .RGUI in m do plat.mods += {.Cmd}
	platform_sizes()
}

key_of :: proc(k: sdl.Keycode) -> Key {
	switch k {
	case sdl.K_LEFT:
		return .Left
	case sdl.K_RIGHT:
		return .Right
	case sdl.K_UP:
		return .Up
	case sdl.K_DOWN:
		return .Down
	case sdl.K_HOME:
		return .Home
	case sdl.K_END:
		return .End
	case sdl.K_PAGEUP:
		return .Page_Up
	case sdl.K_PAGEDOWN:
		return .Page_Down
	case sdl.K_BACKSPACE:
		return .Backspace
	case sdl.K_DELETE:
		return .Delete
	case sdl.K_RETURN, sdl.K_KP_ENTER:
		return .Enter
	case sdl.K_TAB:
		return .Tab
	case sdl.K_ESCAPE:
		return .Escape
	case sdl.K_SPACE:
		return .Space
	case sdl.K_A:
		return .A
	case sdl.K_B:
		return .B
	case sdl.K_C:
		return .C
	case sdl.K_D:
		return .D
	case sdl.K_E:
		return .E
	case sdl.K_F:
		return .F
	case sdl.K_H:
		return .H
	case sdl.K_I:
		return .I
	case sdl.K_K:
		return .K
	case sdl.K_N:
		return .N
	case sdl.K_P:
		return .P
	case sdl.K_V:
		return .V
	case sdl.K_X:
		return .X
	case sdl.K_Y:
		return .Y
	case sdl.K_Z:
		return .Z
	case sdl.K_SLASH:
		return .Slash
	case sdl.K_1:
		return .Num1
	case sdl.K_2:
		return .Num2
	case sdl.K_3:
		return .Num3
	}
	return .None
}

mods_of :: proc(m: sdl.Keymod) -> Mods {
	r: Mods
	if .LSHIFT in m || .RSHIFT in m do r += {.Shift}
	if .LCTRL in m || .RCTRL in m do r += {.Ctrl}
	if .LALT in m || .RALT in m do r += {.Alt}
	if .LGUI in m || .RGUI in m do r += {.Cmd}
	return r
}

platform_event :: proc(e: ^sdl.Event) {
	plat.input = true
	#partial switch e.type {
	case .QUIT, .WINDOW_CLOSE_REQUESTED:
		plat.quit = true
	case .KEY_DOWN:
		k := key_of(e.key.key)
		if k == .None do return
		append(&plat.events, Input_Event{kind = .Key, key = k, mods = mods_of(e.key.mod), repeat = e.key.repeat})
	case .TEXT_INPUT:
		s := strings.clone(string(e.text.text), context.temp_allocator)
		append(&plat.events, Input_Event{kind = .Text, text = s})
		delete(plat.ime)
		plat.ime = ""
	case .TEXT_EDITING:
		delete(plat.ime)
		plat.ime = strings.clone(string(e.edit.text))
		plat.ime_caret = int(e.edit.start)
	case .MOUSE_MOTION:
		plat.mouse = {e.motion.x, e.motion.y}
	case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
		plat.mouse = {e.button.x, e.button.y}
		if e.button.button == 3 {
			if e.button.down do plat.rpressed = true
			return
		}
		if e.button.button != 1 do return
		plat.down = e.button.down
		if e.button.down {
			plat.pressed = true
			plat.clicks = int(e.button.clicks)
		} else {
			plat.released = true
		}
	case .MOUSE_WHEEL:
		// Already in the direction the system's scrolling setting asks for.
		// SDL reports trackpad scrolls in tenths of a point; scale to points
		// so content moves under the fingers.
		plat.wheel += Vec2{e.wheel.x, e.wheel.y} * 10
		// Notches come as whole lines; trackpads send fractions, already smooth.
		w := e.wheel.y != 0 ? e.wheel.y : e.wheel.x
		if w != 0 && w == f32(i64(w)) do plat.wheel_step = true
	case .DROP_FILE:
		append(&plat.dropped, strings.clone(string(e.drop.data), context.temp_allocator))
	case .WINDOW_ENTER_FULLSCREEN, .WINDOW_LEAVE_FULLSCREEN:
		platform_sizes()
	case .WINDOW_FOCUS_LOST:
		plat.down = false
	}
}

set_cursor :: proc(c: Cursor) {
	if c == plat.cursor do return
	plat.cursor = c
	_ = sdl.SetCursor(plat.cursors[c])
}

// set_text_area tells the input method where the caret is, so its candidate
// window opens beside the text being typed.
set_text_area :: proc(r: Rect, caret_x: f32) {
	sr := sdl.Rect{i32(r.x), i32(r.y), i32(max(r.width, 1)), i32(max(r.height, 1))}
	_ = sdl.SetTextInputArea(plat.window, &sr, i32(caret_x - r.x))
}

open_url :: proc(url: string) {
	_ = sdl.OpenURL(strings.clone_to_cstring(url, context.temp_allocator))
}

clipboard_set :: proc(s: string) {
	_ = sdl.SetClipboardText(strings.clone_to_cstring(s, context.temp_allocator))
}

clipboard_get :: proc() -> string {
	p := sdl.GetClipboardText()
	if p == nil do return ""
	s := strings.clone(string(cstring(p)), context.temp_allocator)
	sdl.free(rawptr(p))
	return s
}

// The app draws its own title bar: the window's content runs up under a
// transparent one, an empty toolbar makes it as tall as the top bar so the
// traffic lights sit centered in it, and the top bar's empty parts move the
// window.

@(objc_class = "NSWindow")
NS_Window :: struct {
	using _: intrinsics.objc_object,
}

@(objc_class = "NSToolbar")
NS_Toolbar :: struct {
	using _: intrinsics.objc_object,
}

@(private = "file")
window_chrome :: proc() {
	win := (^NS_Window)(sdl.GetPointerProperty(sdl.GetWindowProperties(plat.window), sdl.PROP_WINDOW_COCOA_WINDOW_POINTER, nil))
	if win == nil do return
	FULL_SIZE_CONTENT_VIEW :: 1 << 15
	mask := intrinsics.objc_send(uint, win, "styleMask")
	intrinsics.objc_send(nil, win, "setStyleMask:", mask | FULL_SIZE_CONTENT_VIEW)
	intrinsics.objc_send(nil, win, "setTitlebarAppearsTransparent:", bool(true))
	intrinsics.objc_send(nil, win, "setTitleVisibility:", int(1)) // hidden
	toolbar := intrinsics.objc_send(^NS_Toolbar, intrinsics.objc_send(^NS_Toolbar, NS_Toolbar, "alloc"), "init")
	intrinsics.objc_send(nil, win, "setToolbar:", toolbar)
	intrinsics.objc_send(nil, win, "setToolbarStyle:", int(3)) // unified, 52 tall
	intrinsics.objc_send(nil, win, "setTitlebarSeparatorStyle:", int(1)) // none

	hit :: proc "c" (w: ^sdl.Window, p: ^sdl.Point, data: rawptr) -> sdl.HitTestResult {
		context = runtime.default_context()
		if f32(p.y) >= TOP do return .NORMAL
		for r in plat.no_drag {
			if r.width > 0 && contains(r, {f32(p.x), f32(p.y)}) do return .NORMAL
		}
		return .DRAGGABLE
	}
	_ = sdl.SetWindowHitTest(plat.window, hit, nil)
}
