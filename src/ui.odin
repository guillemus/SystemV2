package systemv2

import "core:hash"
import "core:math"

// Immediate-mode UI: screens are drawn from plain state every frame, and each
// widget asks, as it's drawn, whether the mouse is on it. What's on top is
// only known once the whole frame is drawn, so a frame acts on the topmost
// widget found under the mouse in the frame before it.

Id :: u64

UI :: struct {
	hot, hot_next:               Id, // topmost under the mouse: last frame's, this frame's
	active:                      Id, // pressed on, until the button comes up
	press_at:                    Vec2,
	dragging:                    bool, // the active widget moved past the drag threshold
	scroll_hot, scroll_hot_next: Id,
	scrolls:                     map[Id]Scroll,
	cursor:                      Cursor,
	t, dt:                       f64,
	busy:                        bool, // something animates; keep frames coming
	wake_at:                     f64, // and otherwise wake by then, 0 for never
	frame:                       u64,
	scroll_stack:                [dynamic]Id, // the scroll regions being drawn, innermost last
	glides:                      map[Id]Glide,
}

Glide :: struct {
	v:     f32,
	frame: u64,
}

Scroll :: struct {
	y, content, view: f32,
	target:           f32, // where y is easing to
	top:              f32, // the view's top on screen
	rect:             Rect, // the view on screen, for its scrollbar
	grab:             f32, // where on the thumb it was taken
}

ui: UI

id :: proc(name: string, n: int = 0) -> Id {
	h := hash.fnv64a(transmute([]u8)name)
	return h ~ (u64(n) * 0x9E3779B97F4A7C15) | 1
}

id2 :: proc(name: string, a, b: int) -> Id {
	return id(name, a * 100003 + b)
}

ui_begin :: proc() {
	ui.frame += 1
	t := now()
	ui.dt = ui.t == 0 ? 1.0 / 60 : min(t - ui.t, 0.1)
	ui.t = t
	ui.hot = ui.hot_next
	ui.hot_next = 0
	ui.scroll_hot = ui.scroll_hot_next
	ui.scroll_hot_next = 0
	ui.cursor = .Default
	ui.busy = false
	ui.wake_at = 0
	if plat.pressed {
		ui.press_at = plat.mouse
		ui.dragging = false
	}
	if ui.active != 0 && plat.down {
		d := plat.mouse - ui.press_at
		if d.x * d.x + d.y * d.y > 16 do ui.dragging = true
	}
}

ui_end :: proc() {
	if !plat.down && !plat.pressed {
		ui.active = 0
		ui.dragging = false
	}
	set_cursor(ui.cursor)
}

// wake_in asks for a frame within dt seconds, as a blinking caret does.
wake_in :: proc(dt: f64) {
	at := ui.t + dt
	if ui.wake_at == 0 || at < ui.wake_at do ui.wake_at = at
}

// hover registers r for id and says whether id is the topmost thing under the
// mouse. Only what's inside the current clip can be hovered.
hover :: proc(wid: Id, r: Rect) -> bool {
	if contains(r, plat.mouse) && (batch.clip == {} || contains(batch.clip, plat.mouse)) do ui.hot_next = wid
	return ui.hot == wid && contains(r, plat.mouse)
}

// block makes r take the mouse, so nothing drawn before it under r responds.
block :: proc(r: Rect) {
	hover(id("block", int(r.x * 7 + r.y * 13 + r.width)), r)
}

// pressed says the button went down on id this frame, and makes it active.
pressed :: proc(wid: Id, r: Rect) -> bool {
	h := hover(wid, r)
	if h && plat.pressed {
		ui.active = wid
		return true
	}
	return false
}

// clicked says the button came up on id after going down on it, without a
// drag in between.
clicked :: proc(wid: Id, r: Rect, cursor: Cursor = .Pointer) -> bool {
	h := hover(wid, r)
	if h do ui.cursor = cursor
	if h && plat.pressed do ui.active = wid
	return h && plat.released && ui.active == wid && !ui.dragging
}

is_active :: proc(wid: Id) -> bool {
	return ui.active == wid
}

// key takes a key event off this frame's queue, if one with these modifiers
// came in and nothing has used it yet.
key :: proc(k: Key, mods: Mods = {}, allow_repeat := true) -> bool {
	for &e in plat.events {
		if e.used || e.kind != .Key || e.key != k do continue
		if e.mods & {.Shift, .Cmd, .Ctrl, .Alt} != mods do continue
		if e.repeat && !allow_repeat do continue
		e.used = true
		return true
	}
	return false
}

// scroll_begin starts a scrolling region over view and returns how far it's
// scrolled; draw its content shifted up by that, then call scroll_end with
// the content's height.
scroll_state :: proc(sid: Id) -> ^Scroll {
	if sid not_in ui.scrolls do ui.scrolls[sid] = {}
	return &ui.scrolls[sid]
}

scroll_begin :: proc(sid: Id, view: Rect) -> f32 {
	s := scroll_state(sid)
	if contains(view, plat.mouse) && (batch.clip == {} || contains(batch.clip, plat.mouse)) do ui.scroll_hot_next = sid
	if ui.scroll_hot == sid && plat.wheel.y != 0 {
		if plat.wheel_step {
			s.target -= plat.wheel.y * WHEEL_NOTCH
		} else {
			// A trackpad moves the content with the fingers, carrying any glide still running.
			s.y -= plat.wheel.y
			s.target -= plat.wheel.y
		}
		plat.wheel.y = 0
	}
	s.view = view.height
	s.top = view.y
	s.rect = view
	scroll_clamp(s)
	ease(&s.y, s.target, 20)
	append(&ui.scroll_stack, sid)
	clip_push(view)
	return math.round(s.y * plat.density) / plat.density
}

scroll_end :: proc(sid: Id, content: f32) {
	s := scroll_state(sid)
	pop(&ui.scroll_stack)
	s.content = content
	// Typing or moving the caret keeps it in view, with some room around it.
	if ed.follow == sid {
		ed.follow = 0
		cy := ed.caret_box.y - s.top + s.y
		scroll_to(sid, cy - 48, cy + ed.caret_box.height + 48)
	}
	scroll_clamp(s)
	if s.y != s.target do ui.busy = true
	scrollbar(sid, s)
	clip_pop()
}

// scrollbar draws a region's scrollbar at its right edge, when there's more
// than fits; its thumb drags, and a press on the track jumps there.
@(private = "file")
scrollbar :: proc(sid: Id, s: ^Scroll) {
	if s.content <= s.view + 1 do return
	r := s.rect
	track := Rect{r.x + r.width - 10, r.y + 4, 6, r.height - 8}
	th := max(track.height * s.view / s.content, 32)
	top := s.content - s.view
	thumb := Rect{track.x, track.y + (track.height - th) * s.y / top, 6, th}
	bid := sid ~ 0x5c7011ba5
	hit := Rect{track.x - 5, track.y, 15, track.height}
	if pressed(bid, hit) do s.grab = contains({hit.x, thumb.y, hit.width, th}, plat.mouse) ? plat.mouse.y - thumb.y : th / 2
	if is_active(bid) && plat.down {
		f := clamp((plat.mouse.y - s.grab - track.y) / (track.height - th), 0, 1)
		s.y = f * top
		s.target = s.y
	}
	hot := ui.hot == bid || is_active(bid)
	rrect(thumb, 3, hot ? Color{255, 255, 255, 70} : Color{255, 255, 255, 30})
}

// hscrollbar is a sideways scrollbar over track, for content wider than
// the view, scrolled to x (gliding to x_to).
hscrollbar :: proc(bid: Id, track: Rect, view, content: f32, x, x_to: ^f32) {
	if content <= view + 1 do return
	tw := max(track.width * view / content, 40)
	most := content - view
	thumb := Rect{track.x + (track.width - tw) * x^ / most, track.y, tw, track.height}
	hit := Rect{track.x, track.y - 5, track.width, track.height + 10}
	@(static) grab: f32
	if pressed(bid, hit) do grab = contains({thumb.x, hit.y, tw, hit.height}, plat.mouse) ? plat.mouse.x - thumb.x : tw / 2
	if is_active(bid) && plat.down {
		f := clamp((plat.mouse.x - grab - track.x) / (track.width - tw), 0, 1)
		x^ = f * most
		x_to^ = x^
	}
	hot := ui.hot == bid || is_active(bid)
	rrect(thumb, 3, hot ? Color{255, 255, 255, 70} : Color{255, 255, 255, 30})
}

// A mouse wheel notch arrives as 10 points; it glides 4 times that.
WHEEL_NOTCH :: 4

@(private = "file")
scroll_clamp :: proc(s: ^Scroll) {
	top := max(s.content - s.view, 0)
	s.y = clamp(s.y, 0, top)
	s.target = clamp(s.target, 0, top)
}

// scroll_to glides the band from y0 to y1 (in content) into view.
scroll_to :: proc(sid: Id, y0, y1: f32) {
	s := scroll_state(sid)
	if y0 < s.target do s.target = y0
	else if y1 > s.target + s.view do s.target = y1 - s.view
}

scroll_reset :: proc(sid: Id) {
	s := scroll_state(sid)
	s.y = 0
	s.target = 0
}

// ease moves v toward target, framerate independent, and keeps frames coming
// until it's there.
// glide eases a place that jumps, such as a card's when another makes room
// above it. Something not drawn in the frame before starts where it is.
glide :: proc(key: Id, target: f32, speed: f32 = 22) -> f32 {
	g, ok := ui.glides[key]
	if !ok || g.frame + 1 < ui.frame do g.v = target
	else do ease(&g.v, target, speed)
	g.frame = ui.frame
	ui.glides[key] = g
	return g.v
}

ease :: proc(v: ^f32, target: f32, speed: f32 = 18) {
	if abs(v^ - target) < 0.002 {
		v^ = target
		return
	}
	v^ += (target - v^) * (1 - math.exp(-speed * f32(ui.dt)))
	ui.busy = true
}
