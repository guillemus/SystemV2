package systemv2

import "core:fmt"
import "core:math"
import "core:slice"

// A board is lists of cards, seen as columns to drag cards between or as
// one table. Right-click a card or a list's head for what can be done to it.

COL_W :: 272
COL_GAP :: 12
CARD_W :: 256
HEAD_H :: 58

board_screen :: proc(r: Rect) {
	b := app.board
	if note(b).kind != .Board || note(b).deleted {
		go_today()
		return
	}
	lists := children(b, .List)
	area := Rect{r.x, r.y + HEAD_H, r.width, r.height - HEAD_H}
	if len(lists) == 0 {
		empty_board(b, area)
	} else {
		switch app.view {
		case .Board:
			columns(b, lists, area)
		case .Table:
			table_view(lists, area)
		}
	}
	board_head(b, r.x + 24, r.y, r.width - 48)
}

// list_tasks are a list's cards, open ones in their order, then the done
// ones, most recent first.
list_tasks :: proc(l: Note_Id) -> (open, done: []Note_Id) {
	o := make([dynamic]Note_Id, context.temp_allocator)
	d := make([dynamic]Note_Id, context.temp_allocator)
	for t in children(l, .Task) {
		if note(t).done do append(&d, t)
		else do append(&o, t)
	}
	slice.sort_by(d[:], proc(a, b: Note_Id) -> bool {return note(a).done_on > note(b).done_on})
	return o[:], d[:]
}

@(private = "file")
board_head :: proc(b: Note_Id, x, y, w: f32) {
	n := note(b)
	fill({x - 24, y, w + 48, HEAD_H}, BG)
	cy := y + 29
	draw_icon(.Board, x, cy - 7.5, 15, 15, MUTED)
	at := x + 25
	tst := style(.Semibold, 15, TEXT)
	tid := id("board-title", int(b))
	tw := focused(tid) ? max(measure(n.title, tst) + 40, 160) : max(measure(n.title == "" ? "Untitled" : n.title, tst), 20)
	f := field(tid, at, cy - 15 * 1.45 / 2, tw, n.title, plain(tst, 1.45, false), {placeholder = "Untitled"})
	if f.changed do set_text(&n.title, f.text)
	if f.submitted do blur()
	at += tw + 10
	mid_text(at, cy, fmt.tprintf("%d open", open_count(b)), style(.Regular, 13, MUTED), 1.45)

	// The view switch.
	vr := Rect{x + w - 64, cy - 15, 64, 30}
	rrect(vr, 9, SURFACE)
	icons := [View]Icon {
		.Board = .Board,
		.Table = .Table,
	}
	for v, i in View {
		seg := Rect{vr.x + 2 + f32(i) * 30, vr.y + 2, 30, 26}
		vid := id("view", i)
		if clicked(vid, seg) do app.view = v
		on := app.view == v
		if on do rrect(seg, 7, RAISED)
		draw_icon(icons[v], seg.x + 8, seg.y + 6, 14, 14, on || ui.hot == vid ? TEXT : MUTED)
	}
}

// Cards.

// card_height is a card's height, kept until anything changes, since a big
// board would otherwise lay out every card's title twice a frame.
@(private = "file")
Card_Heights :: struct {
	gen: u64,
	h:   map[Note_Id]f32,
}

@(private = "file")
heights: Card_Heights

@(private = "file")
card_height :: proc(nid: Note_Id) -> f32 {
	if heights.gen != db.gen {
		clear(&heights.h)
		heights.gen = db.gen
	}
	if h, ok := heights.h[nid]; ok do return h
	h := card(nid, 0, 0, false)
	heights.h[nid] = h
	return h
}

@(private = "file")
card_style :: proc(n: ^Note) -> Doc_Style {
	return plain(style(.Medium, 14, n.done ? MUTED : TEXT), 1.4)
}

// card draws a task's card at x, y, or with draw off only measures it. Under
// the title it says what's in it: subtasks done, and whether it's on Today.
@(private = "file")
card :: proc(nid: Note_Id, x, y: f32, draw: bool) -> f32 {
	n := note(nid)
	tw: f32 = CARD_W - 20 - 25
	d := layout(n.title == "" ? "Untitled" : n.title, card_style(n), tw)
	sd, st := subtask_counts(nid)
	today := on_today(n) && !n.done
	has_note := n.body != ""
	meta := st > 0 || today || has_note
	h := 10 + d.height + 10
	if meta do h += 20
	if !draw do return h

	r := Rect{x, y, CARD_W, h}
	cid := id("card", int(nid))
	if clicked(cid, r) do open_note(nid)
	right_click(cid, r, nid)
	if is_active(cid) && ui.dragging && plat.down && !app.drag.active && app.drag.col == 0 && !n.done {
		app.drag = {card = nid, grab = ui.press_at - {x, y}, size = {CARD_W, h}, active = true, list = n.parent, index = -1}
	}
	old := batch.alpha
	if n.done do batch.alpha = 0.55
	defer batch.alpha = old
	rrect(r, 9, ui.hot == cid || app.menu.nid == nid ? hex(0x1f2028) : CARD)
	if checkbox(id("card-check", int(nid)), x + 10, y + 10 + 14 * 1.4 / 2, n.done) do set_done(nid, !n.done)
	doc_draw(&d, x + 35, y + 10)
	if meta {
		at := x + 35
		my := y + 10 + d.height + 11
		mst := style(.Regular, 11.5, MUTED)
		if today {
			draw_icon(.Sun, at, my - 6, 12, 12, ACCENT, 2)
			at += 16 + mid_text(at + 16, my, "Today", style(.Medium, 11.5, ACCENT)) + 10
		}
		if st > 0 {
			draw_icon(.Subtasks, at, my - 6, 12, 12, MUTED, 1.75)
			at += 16 + mid_text(at + 16, my, fmt.tprintf("%d/%d", sd, st), mst) + 10
		}
		if has_note do draw_icon(.Note_Lines, at, my - 6, 12, 12, MUTED, 1.75)
	}
	return h
}

// Columns.

@(private = "file")
columns :: proc(b: Note_Id, lists: []Note_Id, area: Rect) {
	STEP :: COL_W + COL_GAP
	content_w := f32(len(lists) + 1) * STEP + 40
	max_x := max(content_w - area.width, 0)

	// Sideways: a trackpad's own sideways swipe, or Shift with a wheel.
	if contains(area, plat.mouse) && !app.menu.open {
		wx, wy := plat.wheel.x, plat.wheel.y
		if .Shift in plat.mods && wy != 0 && wx == 0 {
			wx = -wy
			plat.wheel.y = 0
			wy = 0
		}
		if wx != 0 {
			if plat.wheel_step {
				// A mouse wheel turned with Shift goes right when turned down.
				app.board_x_to += wx * WHEEL_NOTCH
			} else {
				app.board_x -= wx
				app.board_x_to -= wx
			}
			plat.wheel.x = 0
		}
	}
	// A list just made comes into view.
	if app.show_list != 0 {
		for l, i in lists do if l == app.show_list {
			lx := 20 + f32(i) * STEP
			// with the button to add the next one after it.
			if lx + 2 * STEP + 20 > app.board_x_to + area.width do app.board_x_to = lx + 2 * STEP + 20 - area.width
			if lx < app.board_x_to do app.board_x_to = lx - 20
		}
		app.show_list = 0
	}
	app.board_x_to = clamp(app.board_x_to, 0, max_x)
	app.board_x = clamp(app.board_x, 0, max_x)
	ease(&app.board_x, app.board_x_to, 20)

	// Each list scrolls on its own, below its head; the board only sideways.
	clip_push(area)
	x0 := area.x + 20 - math.round(app.board_x)
	y0 := area.y + 4
	max_h := area.height - 4 - 22

	lifted := app.drag.active || app.drag.col != 0
	if lifted {
		ui.cursor = .Grabbing
		lean(&app.drag)
		// Held near either edge, the board scrolls that way.
		EDGE :: 80
		if f := (area.x + EDGE - plat.mouse.x) / EDGE; f > 0 do app.board_x_to -= 900 * min(f, 1) * f32(ui.dt)
		if f := (plat.mouse.x - (area.x + area.width - EDGE)) / EDGE; f > 0 do app.board_x_to += 900 * min(f, 1) * f32(ui.dt)
		app.board_x_to = clamp(app.board_x_to, 0, max_x)
	}
	// A card let go lands where the frame before found room for it, or goes
	// back where it was.
	if app.drag.active && !plat.down {
		if app.drag.index >= 0 do move_card(app.drag.card, app.drag.list, app.drag.index)
		app.drop = {card = app.drag.card, from = plat.mouse - app.drag.grab, size = app.drag.size, tilt = app.drag.tilt}
		app.drag = {}
	}
	if app.drag.active do app.drag.index = -1

	// A dragged list leaves a gap where it would land: before the first
	// other list whose left edge is right of its own.
	gp := plat.mouse - app.drag.grab
	target := -1
	if app.drag.col != 0 {
		target = 0
		j := 0
		for l in lists {
			if l == app.drag.col do continue
			if x0 + f32(j) * STEP < gp.x do target = j + 1
			j += 1
		}
		if !plat.down {
			move_list(app.drag.col, b, target)
			app.drop = {col = app.drag.col, from = gp, size = app.drag.size, tilt = app.drag.tilt}
			app.drag = {}
			target = -1
		}
	}
	shown := app.drop.col != 0 ? children(b, .List) : lists
	app.drop.seen = false
	slot := 0
	for l in shown {
		if l == app.drag.col do continue
		if slot == target do slot += 1
		cx := x0 + glide(id("col-x", int(l)), f32(slot) * STEP)
		slot += 1
		if l == app.drop.col {
			app.drop.to, app.drop.seen = {cx, y0}, true
			continue
		}
		column(l, cx, y0, max_h, cx + COL_W < area.x || cx > area.x + area.width)
	}
	if target >= 0 do placeholder({x0 + glide(id("col-gap", int(b)), f32(target) * STEP), y0, COL_W, app.drag.size.y}, 12)

	// A list to add.
	ax := x0 + glide(id("add-list-x", int(b)), f32(len(shown)) * STEP)
	ar := Rect{ax, y0, COL_W, 40}
	aid := id("add-list", int(b))
	if clicked(aid, ar) do add_list(b)
	rrect(ar, 12, ui.hot == aid ? SURFACE : with_alpha(SURFACE, 0.5))
	ast := style(.Regular, 13, ui.hot == aid ? MUTED : FAINT)
	draw_icon(.Plus, ax + 14, y0 + 13.5, 13, 13, ast.color)
	mid_text(ax + 33, y0 + 20, "Add a list", ast, 1.45)
	clip_pop()

	hscrollbar(id("board-hbar"), {area.x + 8, area.y + area.height - 10, area.width - 16, 6}, area.width, content_w, &app.board_x, &app.board_x_to)

	lifted_h = max_h
}

@(private = "file")
lifted_h: f32 // how tall a list may be, for drawing one lifted

// board_lifted draws what's held, and what was just let go, over everything
// else on screen, the app's own bars included, and unclipped.
board_lifted :: proc() {
	if app.screen != .Board || app.view != .Board do return
	old := batch.clip
	batch.clip = {}
	defer batch.clip = old
	gp := plat.mouse - app.drag.grab
	if app.drag.col != 0 {
		first := len(batch.verts)
		shadow({gp.x, gp.y, COL_W, app.drag.size.y}, 12, {0, 18}, 40, 0, {0, 0, 0, 150})
		app.drag.size.y = column(app.drag.col, gp.x, gp.y, lifted_h, false)
		rotate(first, gp + app.drag.size / 2, app.drag.tilt)
	}
	if app.drag.active {
		first := len(batch.verts)
		shadow({gp.x, gp.y, app.drag.size.x, app.drag.size.y}, 9, {0, 16}, 36, 0, {0, 0, 0, 150})
		card(app.drag.card, gp.x, gp.y, true)
		rotate(first, gp + app.drag.size / 2, app.drag.tilt)
	}
	fly(lifted_h)
}

// lean tilts what's held a little, right side up: more as it's swung left,
// less as it's swung right.
@(private = "file")
lean :: proc(d: ^Drag) {
	if d.last == {} do d.last = plat.mouse
	if ui.dt > 0 do ease(&d.vx, (plat.mouse.x - d.last.x) / f32(ui.dt), 8)
	d.last = plat.mouse
	ease(&d.tilt, clamp(-3 + d.vx * 0.003, -6, -1), 14)
}

// fly takes a card or list let go from where it was dropped to its place,
// straightening as it goes.
@(private = "file")
fly :: proc(max_h: f32) {
	d := &app.drop
	if d.card == 0 && d.col == 0 do return
	if !d.seen {
		d^ = {}
		return
	}
	d.t = min(d.t + f32(ui.dt) / 0.2, 1)
	ui.busy = true
	e := 1 - (1 - d.t) * (1 - d.t) * (1 - d.t)
	p := d.from + (d.to - d.from) * e
	first := len(batch.verts)
	a := u8(150 * (1 - e))
	if d.col != 0 {
		shadow({p.x, p.y, COL_W, d.size.y}, 12, {0, 18}, 40, 0, {0, 0, 0, a})
		d.size.y = column(d.col, p.x, p.y, max_h, false)
	} else {
		shadow({p.x, p.y, d.size.x, d.size.y}, 9, {0, 16}, 36, 0, {0, 0, 0, a})
		card(d.card, p.x, p.y, true)
	}
	rotate(first, p + d.size / 2, d.tilt * (1 - e))
	if d.t >= 1 do d^ = {}
}

// add_list makes a list at the end of board b, scrolls to it and names it.
add_list :: proc(b: Note_Id) {
	l := new_note(.List, b, "")
	note(l).tint = Tint((len(children(b, .List)) - 1) % 5)
	app.show_list = l
	focus_later(id("list-name", int(l)))
}

// column draws a list as a column of cards, at most max_h tall, its cards
// scrolling under its head, and returns its height. While a card is
// dragged, it makes room for it where it would land. A column off screen is
// only measured.
@(private = "file")
column :: proc(l: Note_Id, x, y, max_h: f32, offscreen: bool) -> f32 {
	n := note(l)
	open, done := list_tasks(l)
	dragging := app.drag.active
	hs := make([]f32, len(open), context.temp_allocator)
	for t, i in open do hs[i] = t == app.drag.card && dragging ? 0 : card_height(t)

	// Where a dragged card would go: before the first card whose middle is
	// below the mouse.
	sid := id("col-scroll", int(l))
	off := scroll_state(sid).y
	target := -1
	if dragging && plat.mouse.x >= x - COL_GAP / 2 && plat.mouse.x < x + COL_W + COL_GAP / 2 {
		cy := y + 2 + 36 + 8 - off
		target = 0
		k := 0
		for t, i in open {
			if t == app.drag.card do continue
			if plat.mouse.y - app.drag.grab.y + app.drag.size.y / 2 > cy + hs[i] / 2 do target = k + 1
			cy += hs[i] + 8
			k += 1
		}
		app.drag.list, app.drag.index = l, target
	}

	h: f32 = 2 + 36 + 8
	for _, i in open do if hs[i] > 0 do h += hs[i] + 8
	if target >= 0 do h += app.drag.size.y + 8
	adding := app.adding == l
	if adding do h += add_card_height() + 8
	if len(done) > 0 {
		h += 8 + 11 * 1.45 + 8
		for t in done do h += card_height(t) + 8
	}
	h += 12 + 13 * 1.45 + 8
	vis := min(h, max_h)
	if offscreen do return vis

	col := Rect{x, y, COL_W, glide(id("col-h", int(l)), vis)}
	rrect(col, 12, target >= 0 ? hex(0x16171d) : SURFACE)

	// Head. Dragging it, or the name, moves the list; clicking the name
	// renames it.
	cy := y + 2 + 18
	hid := id("col-head", int(l))
	fid := id("list-name", int(l))
	head := Rect{x, y, COL_W, 40}
	pressed(hid, head)
	right_click(hid, head, l)
	if ui.hot == hid do ui.cursor = .Grab
	if (is_active(hid) || is_active(fid)) && ui.dragging && plat.down && app.drag.col == 0 && !app.drag.active && !focused(fid) {
		app.drag = {col = l, grab = ui.press_at - {x, y}, size = {COL_W, 0}, index = -1}
	}
	rrect({x + 14, cy - 4, 8, 8}, 3, TINTS[n.tint])
	nst := style(.Semibold, 13, TEXT)
	at := x + 30
	if focused(fid) {
		f := field(fid, at, cy - 13 * 1.45 / 2, COL_W - 80, n.title, plain(nst, 1.45, false), {placeholder = "List name"})
		if f.changed do set_text(&n.title, f.text)
		if f.submitted || f.cancelled do blur()
		at += COL_W - 80
	} else {
		name := fit(n.title == "" ? "Untitled" : n.title, nst, COL_W - 90)
		nw := measure(name, nst)
		nr := Rect{at, cy - 10, nw, 20}
		if clicked(fid, nr, .Text) do focus(fid, n.title)
		right_click(fid, nr, l)
		if n.title == "" do nst.color = FAINT
		at += mid_text(at, cy, name, nst, 1.45)
	}
	mid_text(at + 8, cy, fmt.tprintf("%d", len(open)), style(.Regular, 13, FAINT), 1.45)
	pid := id("col-add", int(l))
	pr := Rect{x + COL_W - 14 - 14 - 5, cy - 11, 22, 22}
	if clicked(pid, pr) do start_adding(l)
	if ui.hot == pid do rrect(pr, 5, RAISED)
	draw_icon(.Plus, pr.x + 4, pr.y + 4, 14, 14, ui.hot == pid ? TEXT : MUTED)

	// Cards, drawn only where they can be seen. A card dragged near the
	// top or bottom edge scrolls the list.
	body := Rect{x, y + 40, COL_W + 3, vis - 44}
	if dragging && contains(body, plat.mouse) {
		s := scroll_state(sid)
		if plat.mouse.y < body.y + 40 do s.target -= 12
		if plat.mouse.y > body.y + body.height - 40 do s.target += 12
	}
	sy := scroll_begin(sid, body)
	top, bottom := batch.clip.y, batch.clip.y + batch.clip.height
	// Places are kept from the top of the list's content, so cards glide
	// when one makes room but not when the list scrolls.
	base := y + 2 + 36 + 8 - sy
	at_y := proc(key: Id, base, cy: f32) -> f32 {return base + glide(key, cy)}
	cy = 0
	k := 0
	for t, i in open {
		if hs[i] == 0 do continue
		if k == target {
			placeholder({x + 8, at_y(id("card-gap", int(l)), base, cy), CARD_W, app.drag.size.y})
			cy += app.drag.size.y + 8
		}
		ty := at_y(id("card-y", int(t)), base, cy)
		if t == app.drop.card {
			app.drop.to, app.drop.seen = {x + 8, ty}, true
		} else if ty + hs[i] >= top && ty <= bottom {
			card(t, x + 8, ty, true)
		}
		cy += hs[i] + 8
		k += 1
	}
	if k == target && target >= 0 {
		placeholder({x + 8, at_y(id("card-gap", int(l)), base, cy), CARD_W, app.drag.size.y})
		cy += app.drag.size.y + 8
	}
	// What's below the open cards moves as one.
	cy = at_y(id("col-tail", int(l)), base, cy)
	if adding do cy += add_card(l, x + 8, cy) + 8
	if len(done) > 0 {
		text(x + 14, cy + 8, "DONE", style(.Semibold, 11, FAINT, 0.88), 1.45)
		cy += 8 + 11 * 1.45 + 8
		for t in done {
			ch := card_height(t)
			if cy + ch >= top && cy <= bottom do card(t, x + 8, cy, true)
			cy += ch + 8
		}
	}

	// Add a card.
	ast := style(.Regular, 13, FAINT)
	ar := Rect{x + 8, cy, CARD_W, 12 + 13 * 1.45}
	aid := id("add-note", int(l))
	if clicked(aid, ar) do start_adding(l)
	if ui.hot == aid do ast.color = MUTED
	draw_icon(.Plus, x + 14, cy + ar.height / 2 - 6.5, 13, 13, ast.color)
	mid_text(x + 33, cy + ar.height / 2, "Add a card", ast, 1.45)
	scroll_end(sid, h - 44)
	return vis
}

@(private = "file")
placeholder :: proc(r: Rect, radius: f32 = 9) {
	rrect(r, radius, with_alpha(ACCENT, 0.08))
	stroke(r, radius, 1, with_alpha(ACCENT, 0.5))
}

start_adding :: proc(l: Note_Id) {
	app.adding = l
	set_ui(&app.adding_text, "")
	focus_later(id("add-card", int(l)))
}

@(private = "file")
add_card_height :: proc() -> f32 {
	return 10 + 14 * 1.4 + 10
}

// add_card is the card being written: Enter adds it and starts the next.
@(private = "file")
add_card :: proc(l: Note_Id, x, y: f32) -> f32 {
	fid := id("add-card", int(l))
	r := Rect{x, y, CARD_W, add_card_height()}
	rrect(r, 9, CARD)
	stroke(r, 9, 1, with_alpha(ACCENT, 0.6))
	f := field(fid, x + 12, y + 10, CARD_W - 24, app.adding_text, plain(style(.Medium, 14, TEXT), 1.4), {placeholder = "Name it, Enter adds it", place_color = FAINT})
	if f.changed do set_ui(&app.adding_text, f.text)
	if f.submitted && app.adding_text != "" {
		new_note(.Task, l, app.adding_text)
		set_ui(&app.adding_text, "")
		edit_set(fid, "")
	}
	if f.cancelled || (!f.focused && ed.id != fid) do app.adding = 0
	return f.height + 20
}

// move_card puts a card into list l before its index-th open card.
move_card :: proc(nid: Note_Id, l: Note_Id, index: int) {
	others := make([dynamic]Note_Id, context.temp_allocator)
	for t in children(l, .Task) do if t != nid && !note(t).done do append(&others, t)
	n := note(nid)
	n.parent = l
	n.order = order_before(others[:], index)
	touch(n)
}

// move_list puts list l on board b before its index-th other list.
move_list :: proc(l: Note_Id, b: Note_Id, index: int) {
	others := make([dynamic]Note_Id, context.temp_allocator)
	for o in children(b, .List) do if o != l do append(&others, o)
	n := note(l)
	n.order = order_before(others[:], index)
	touch(n)
}

// The table: every card on the board, a row each. Only the rows on screen
// are drawn, so a board of thousands scrolls as fast as one of ten.

@(private = "file")
Row :: struct {
	task, list: Note_Id,
}

TABLE_ROW :: 38

@(private = "file")
table_view :: proc(lists: []Note_Id, area: Rect) {
	rows := make([dynamic]Row, context.temp_allocator)
	for l in lists {
		open, done := list_tasks(l)
		for t in open do append(&rows, Row{t, l})
		for t in done do append(&rows, Row{t, l})
	}
	x := area.x + 20
	w := area.width - 40
	cols := [3]f32{x + 10, x + w * 0.62, x + w * 0.82}
	hst := style(.Medium, 12.5, MUTED)
	for label, i in ([3]string{"Name", "List", "Status"}) do mid_text(cols[i], area.y + 16, label, hst, 1.45)
	fill({x, area.y + 31, w, 1}, LINE)

	view := Rect{area.x, area.y + 32, area.width, area.height - 32}
	sid := id("table-scroll")
	off := scroll_begin(sid, view)
	first := max(int(off / TABLE_ROW) - 1, 0)
	last := min(int((off + view.height) / TABLE_ROW) + 1, len(rows) - 1)
	for i in first ..= last {
		if i < 0 || i >= len(rows) do break
		table_row(rows[i].task, rows[i].list, cols, x, view.y - off + f32(i) * TABLE_ROW, w)
	}
	scroll_end(sid, f32(len(rows)) * TABLE_ROW + 40)
}

@(private = "file")
table_row :: proc(nid, l: Note_Id, cols: [3]f32, x, y, w: f32) {
	n := note(nid)
	r := Rect{x, y, w, TABLE_ROW}
	rid := id("trow", int(nid))
	if clicked(rid, r) do open_note(nid)
	right_click(rid, r, nid)
	if ui.hot == rid || app.menu.nid == nid do rrect(r, 7, HOVER)
	cy := y + TABLE_ROW / 2
	old := batch.alpha
	defer batch.alpha = old
	if n.done do batch.alpha = 0.55
	if checkbox(id("trow-check", int(nid)), cols[0], cy, n.done, .Small) do set_done(nid, !n.done)
	tst := style(.Medium, 13, n.done ? MUTED : TEXT)
	tst.strike = n.done
	mid_text(cols[0] + 24, cy, fit(n.title == "" ? "Untitled" : n.title, tst, cols[1] - cols[0] - 40), tst, 1.45)
	list_pill(cols[1], cy - 10, fit(note(l).title, style(.Regular, 11.5, MUTED), cols[2] - cols[1] - 40), note(l).tint)
	kind := Status_Kind.Open
	if n.done do kind = .Done
	else if on_today(n) do kind = .Today
	status(cols[2], cy, kind)
}

// An empty board offers to make its first list.

@(private = "file")
empty_board :: proc(b: Note_Id, area: Rect) {
	cx := area.x + area.width / 2
	y := area.y + 140
	hst := style(.Semibold, 16, TEXT)
	label := "No lists yet"
	text(cx - measure(label, hst) / 2, y, label, hst, 1.45)
	y += 16 * 1.45 + 8
	y += text_centered(cx - 170, y, 340, "Lists are the columns cards go in, such as To do, Doing and Done.", style(.Regular, 13.5, MUTED), 1.55) + 16
	bst := style(.Semibold, 13, BG)
	bw := 12 + 14 + 6 + measure("Add a list", bst) + 12
	br := Rect{cx - bw / 2, y, bw, 32}
	bid := id("empty-add-list", int(b))
	if clicked(bid, br) do add_list(b)
	rrect(br, 8, ui.hot == bid ? hex(0x9a8df7) : ACCENT)
	draw_icon(.Plus, br.x + 12, y + 9, 14, 14, BG, 2.25)
	mid_text(br.x + 32, y + 16, "Add a list", bst, 1.45)
}
