package systemv2

import "core:fmt"
import "core:math"
import "core:slice"

// A board is lists of tasks, seen three ways: as columns of cards to drag
// between, as a list grouped by list, or as one table. The filter narrows
// all three by tag and can hide what's done.

COL_W :: 264
COL_GAP :: 12
CARD_W :: 248

board_screen :: proc(r: Rect) {
	b := app.board
	if note(b).kind != .Board || note(b).deleted {
		boards := of_kind(.Board)
		if len(boards) == 0 do return
		b = boards[0]
		app.board = b
	}
	lists := shown_lists(b)
	area := Rect{r.x, r.y + 62, r.width, r.height - 62}
	if len(children(b, .List)) == 0 {
		empty_board(b, area)
	} else {
		switch app.view {
		case .Board:
			columns(b, lists, area)
		case .List:
			list_view(lists, area)
		case .Table:
			table_view(lists, area)
		}
	}
	board_head(b, r.x + 20, r.y, r.width - 40)
	board_menus(b)
}

shown_lists :: proc(b: Note_Id) -> []Note_Id {
	all := children(b, .List)
	if app.only_list != 0 && note(app.only_list).parent == b && !note(app.only_list).deleted {
		out := make([]Note_Id, 1, context.temp_allocator)
		out[0] = app.only_list
		return out
	}
	return all
}

// visible says whether the filter lets a task through.
visible :: proc(nid: Note_Id) -> bool {
	n := note(nid)
	if app.hide_done && n.done do return false
	if app.filter_tags != {} && tag_set(n.tags) & app.filter_tags == {} do return false
	return true
}

// list_tasks are a list's tasks the filter lets through, open ones in
// their order, then the done ones, most recent first.
list_tasks :: proc(l: Note_Id) -> (open, done: []Note_Id) {
	o := make([dynamic]Note_Id, context.temp_allocator)
	d := make([dynamic]Note_Id, context.temp_allocator)
	for t in children(l, .Task) {
		if !visible(t) do continue
		if note(t).done do append(&d, t)
		else do append(&o, t)
	}
	slice.sort_by(d[:], proc(a, b: Note_Id) -> bool {return note(a).done_on > note(b).done_on})
	return o[:], d[:]
}

@(private = "file")
board_head :: proc(b: Note_Id, x, y, w: f32) {
	n := note(b)
	fill({x - 20, y, w + 40, 62}, BG)
	cy := y + 31
	draw_icon(.Board, x, cy - 7.5, 15, 15, MUTED)
	at := x + 25
	tst := style(.Semibold, 15, TEXT)
	tid := id("board-title", int(b))
	tw := focused(tid) ? max(measure(n.title, tst) + 40, 160) : max(measure(n.title == "" ? "Untitled" : n.title, tst), 20)
	f := field(tid, at, cy - 15 * 1.45 / 2, tw, n.title, plain(tst, 1.45, false), {placeholder = "Untitled"})
	if f.changed do set_text(&n.title, f.text)
	if f.submitted do blur()
	at += tw + 10
	at += mid_text(at, cy, fmt.tprintf("%d", open_count(b)), style(.Regular, 13, MUTED), 1.45) + 10
	sid := id("board-star", int(b))
	sr := Rect{at - 4, cy - 12, 24, 24}
	if clicked(sid, sr) {
		n.favorite = !n.favorite
		touch(n)
	}
	if ui.hot == sid do rrect(sr, 6, HOVER)
	draw_icon(.Star, at, cy - 8, 16, 16, n.favorite ? AMBER : ui.hot == sid ? MUTED : FAINT)
	at += 16 + 10 + 12 + 10

	label := "Filter"
	if c := card_bits(app.filter_tags); c > 0 do label = fmt.tprintf("Filter · %d", c)
	cw, click := chip(id("chip-filter"), at, cy, label, .Filter, app.filter || app.filter_tags != {} || app.hide_done)
	if click do open_board_menu(.Filter, {at, y + 51})
	at += cw + 10
	lname := app.only_list != 0 ? note(app.only_list).title : "All notes"
	cw, click = chip(id("chip-lists"), at, cy, lname, .Lists, app.board_menu == .Lists)
	if click do open_board_menu(.Lists, {at, y + 51})
	at += cw + 10
	chip(id("chip-group"), at, cy, "Group by List", .Ghost)

	// The view switch.
	vr := Rect{x + w - 94, cy - 15, 94, 30}
	rrect(vr, 9, SURFACE)
	icons := [View]Icon {
		.Board = .Board,
		.List  = .List,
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

card_bits :: proc(s: Tag_Set) -> int {
	c := 0
	for _ in s do c += 1
	return c
}

// Cards.

@(private = "file")
Chip_Item :: struct {
	kind:  enum u8 {
		Tag,
		Today,
		Meta,
	},
	tag:   int,
	icon:  Icon,
	value: string,
	w:     f32,
}

// card_chips are what a card shows under its title: tags, Today, and the
// meta bits, subtasks done, files, a link, a picture.
@(private = "file")
card_chips :: proc(nid: Note_Id, today_first := false) -> []Chip_Item {
	n := note(nid)
	out := make([dynamic]Chip_Item, context.temp_allocator)
	tags :: proc(out: ^[dynamic]Chip_Item, n: ^Note) {
		for t in tag_ids(&n.tags) do if int(t) < len(db.tags) do append(out, Chip_Item{kind = .Tag, tag = int(t), w = tag_width(db.tags[t].name)})
	}
	today :: proc(out: ^[dynamic]Chip_Item, n: ^Note) {
		if on_today(n) && !n.done do append(out, Chip_Item{kind = .Today, w = today_pill_width()})
	}
	// Cards put tags first; list rows lead with Today and the meta bits.
	meta_item :: proc(out: ^[dynamic]Chip_Item, icon: Icon, value: string) {
		append(out, Chip_Item{kind = .Meta, icon = icon, value = value, w = meta(0, 0, icon, value, false)})
	}
	metas :: proc(out: ^[dynamic]Chip_Item, nid: Note_Id, n: ^Note) {
		if d, t := subtask_counts(nid); t > 0 do meta_item(out, .Subtasks, fmt.tprintf("%d/%d", d, t))
		if files := file_count(n); files > 0 do meta_item(out, .Attach, fmt.tprintf("%d", files))
		if n.url != "" do meta_item(out, .Link, n.url)
		if n.media do meta_item(out, .Image, "1")
	}
	if today_first {
		today(&out, n)
		metas(&out, nid, n)
		tags(&out, n)
	} else {
		tags(&out, n)
		today(&out, n)
		metas(&out, nid, n)
	}
	return out[:]
}

file_count :: proc(n: ^Note) -> int {
	if n.files == "" do return 0
	c := 1
	for ch in n.files do if ch == '\n' do c += 1
	return c
}

draw_chip_item :: proc(it: Chip_Item, x, y: f32) {
	switch it.kind {
	case .Tag:
		tag(x, y, db.tags[it.tag].name, db.tags[it.tag].tint)
	case .Today:
		today_pill(x, y)
	case .Meta:
		meta(x, y + 10, it.icon, it.value)
	}
}

// card draws a task's card at x, y, or with draw off only measures it.
@(private = "file")
card :: proc(nid: Note_Id, x, y: f32, draw: bool) -> f32 {
	n := note(nid)
	tst := style(.Medium, 14, n.done ? MUTED : TEXT)
	tw: f32 = CARD_W - 20 - 25
	d := layout(n.title == "" ? "Untitled" : n.title, plain(tst, 1.35), tw)
	h := 9 + d.height
	if n.media do h += 8 + 74
	items := card_chips(nid)
	rows := 0
	{
		at: f32 = 0
		for it in items {
			if rows == 0 || (at > 0 && at + 6 + it.w > tw) {
				rows += 1
				at = it.w
			} else do at += 6 + it.w
		}
	}
	if rows > 0 do h += 8 + f32(rows) * 20 + f32(rows - 1) * 6
	h += 10
	if !draw do return h

	r := Rect{x, y, CARD_W, h}
	cid := id("card", int(nid))
	if clicked(cid, r) do open_peek(nid)
	if is_active(cid) && ui.dragging && !app.drag.active && !n.done {
		app.drag = {card = nid, grab = ui.press_at - {x, y}, size = {CARD_W, h}, active = true, list = n.parent, index = -1}
	}
	selected := app.peek == nid
	old := batch.alpha
	if n.done do batch.alpha = 0.55
	defer batch.alpha = old
	if selected {
		rrect(r, 9, hex(0x1f1d2b))
		stroke(r, 9, 1, ACCENT)
	} else {
		rrect(r, 9, ui.hot == cid ? hex(0x1e1f26) : CARD)
	}
	if checkbox(id("card-check", int(nid)), x + 10, y + 9 + d.height / 2, n.done) do set_done(nid, !n.done)
	doc_draw(&d, x + 35, y + 9)
	cy := y + 9 + d.height
	if n.media {
		card_image(x + 10, cy + 8)
		cy += 8 + 74
	}
	if rows > 0 {
		cy += 8
		at: f32 = 0
		first := true
		for it in items {
			if !first && at + 6 + it.w > tw {
				cy += 26
				at = 0
			} else if !first {
				at += 6
			}
			draw_chip_item(it, x + 35 + at, cy)
			at += it.w
			first = false
		}
	}
	return h
}

// card_image is the picture a card can carry, a sketch of a page.
card_image :: proc(x, y: f32) {
	r := Rect{x, y, CARD_W - 20, 74}
	gradient(r, 7, 135, hex(0x2a3346), hex(0x1d2230))
	line := Color{255, 255, 255, 36}
	rrect({x + 10, y + 12, 132, 5}, 2.5, line)
	rrect({x + 10, y + 24, 100, 5}, 2.5, line)
	rrect({x + 10, y + 36, 152, 5}, 2.5, line)
}

// Columns.

@(private = "file")
columns :: proc(b: Note_Id, lists: []Note_Id, area: Rect) {
	sid := id("board-scroll")
	off := scroll_begin(sid, area)
	content_w := f32(len(lists) + 1) * (COL_W + COL_GAP) + 40
	if contains(area, plat.mouse) && plat.wheel.x != 0 {
		app.board_x -= plat.wheel.x
		plat.wheel.x = 0
	}
	app.board_x = clamp(app.board_x, 0, max(content_w - area.width, 0))
	x0 := area.x + 20 - math.round(app.board_x)
	y0 := area.y - off

	if app.drag.active {
		ui.cursor = .Grabbing
		app.drag.index = -1
	}
	tallest: f32 = 0
	for l, i in lists do tallest = max(tallest, column(l, x0 + f32(i) * (COL_W + COL_GAP), y0))

	// A list to add.
	ax := x0 + f32(len(lists)) * (COL_W + COL_GAP)
	ar := Rect{ax, y0, COL_W, 40}
	aid := id("add-list", int(b))
	if clicked(aid, ar) {
		l := new_note(.List, b, "")
		note(l).tint = Tint(len(lists) % 5)
		focus_later(id("list-name", int(l)))
	}
	rrect(ar, 12, ui.hot == aid ? SURFACE : with_alpha(SURFACE, 0.5))
	ast := style(.Regular, 13, ui.hot == aid ? MUTED : FAINT)
	draw_icon(.Plus, ax + 14, y0 + 13.5, 13, 13, ast.color)
	mid_text(ax + 33, y0 + 20, "Add a list", ast, 1.45)
	scroll_end(sid, tallest + 40)

	if app.drag.active {
		if !plat.down {
			if app.drag.index >= 0 do move_card(app.drag.card, app.drag.list, app.drag.index)
			app.drag = {}
		} else {
			p := plat.mouse - app.drag.grab
			shadow({p.x, p.y, app.drag.size.x, app.drag.size.y}, 9, {0, 14}, 32, 0, {0, 0, 0, 140})
			card(app.drag.card, p.x, p.y, true)
		}
	}
}

// column draws a list as a column of cards and returns its height. While a
// card is dragged, it makes room for it where it would land.
@(private = "file")
column :: proc(l: Note_Id, x, y: f32) -> f32 {
	n := note(l)
	open, done := list_tasks(l)
	dragging := app.drag.active
	hs := make([]f32, len(open), context.temp_allocator)
	for t, i in open do hs[i] = t == app.drag.card && dragging ? 0 : card(t, 0, 0, false)

	// Where a dragged card would go: before the first card whose middle is
	// below the mouse.
	target := -1
	if dragging && plat.mouse.x >= x - COL_GAP / 2 && plat.mouse.x < x + COL_W + COL_GAP / 2 {
		cy := y + 2 + 36 + 8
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
		for t in done do h += card(t, 0, 0, false) + 8
	}
	h += 12 + 13 * 1.45 + 8

	col := Rect{x, y, COL_W, h}
	rrect(col, 12, target >= 0 ? hex(0x16171d) : SURFACE)

	// Head.
	cy := y + 2 + 18
	draw_icon(.Grip, x + 14, cy - 6, 8, 12, FAINT)
	rrect({x + 30, cy - 4, 8, 8}, 3, TINTS[n.tint])
	nst := style(.Semibold, 13, TEXT)
	fid := id("list-name", int(l))
	at := x + 46
	if focused(fid) {
		f := field(fid, at, cy - 13 * 1.45 / 2, 150, n.title, plain(nst, 1.45, false), {placeholder = "List name"})
		if f.changed do set_text(&n.title, f.text)
		if f.submitted || f.cancelled do blur()
		at += 150
	} else {
		name := fit(n.title == "" ? "Untitled" : n.title, nst, 150)
		nw := measure(name, nst)
		if clicked(fid, {at, cy - 10, nw, 20}, .Text) do focus(fid, n.title)
		if n.title == "" do nst.color = FAINT
		at += mid_text(at, cy, name, nst, 1.45)
	}
	mid_text(at + 8, cy, fmt.tprintf("%d", len(open)), style(.Regular, 13, FAINT), 1.45)
	pid := id("col-add", int(l))
	pr := Rect{x + COL_W - 14 - 14 - 5, cy - 11, 22, 22}
	if clicked(pid, pr) do start_adding(l)
	if ui.hot == pid do rrect(pr, 5, RAISED)
	draw_icon(.Plus, pr.x + 4, pr.y + 4, 14, 14, ui.hot == pid ? TEXT : MUTED)

	// Cards.
	cy = y + 2 + 36 + 8
	k := 0
	for t, i in open {
		if k == target {
			placeholder({x + 8, cy, CARD_W, app.drag.size.y})
			cy += app.drag.size.y + 8
		}
		if hs[i] == 0 do continue
		card(t, x + 8, cy, true)
		cy += hs[i] + 8
		k += 1
	}
	if k == target && target >= 0 {
		placeholder({x + 8, cy, CARD_W, app.drag.size.y})
		cy += app.drag.size.y + 8
	}
	if adding do cy += add_card(l, x + 8, cy) + 8
	if len(done) > 0 {
		text(x + 14, cy + 8, "DONE", style(.Semibold, 11, FAINT, 0.88), 1.45)
		cy += 8 + 11 * 1.45 + 8
		for t in done do cy += card(t, x + 8, cy, true) + 8
	}

	// Add a note.
	ast := style(.Regular, 13, FAINT)
	ar := Rect{x + 8, cy, 120, 12 + 13 * 1.45}
	aid := id("add-note", int(l))
	if clicked(aid, ar) do start_adding(l)
	if ui.hot == aid do ast.color = MUTED
	draw_icon(.Plus, x + 14, cy + ar.height / 2 - 6.5, 13, 13, ast.color)
	mid_text(x + 33, cy + ar.height / 2, "Add a note", ast, 1.45)
	return h
}

@(private = "file")
placeholder :: proc(r: Rect) {
	rrect(r, 9, with_alpha(ACCENT, 0.08))
	stroke(r, 9, 1, with_alpha(ACCENT, 0.5))
}

start_adding :: proc(l: Note_Id) {
	app.adding = l
	set_ui(&app.adding_text, "")
	focus_later(id("add-card", int(l)))
}

@(private = "file")
add_card_height :: proc() -> f32 {
	return 9 + 14 * 1.35 + 10
}

// add_card is the card being written: Enter adds it and starts the next.
@(private = "file")
add_card :: proc(l: Note_Id, x, y: f32) -> f32 {
	fid := id("add-card", int(l))
	h := add_card_height()
	r := Rect{x, y, CARD_W, h}
	rrect(r, 9, CARD)
	stroke(r, 9, 1, with_alpha(ACCENT, 0.6))
	checkbox(0, x + 10, y + 9 + 14 * 1.35 / 2, false)
	f := field(fid, x + 35, y + 9, CARD_W - 45, app.adding_text, plain(style(.Medium, 14, TEXT), 1.35), {placeholder = "Name the note, Enter adds it", place_color = FAINT})
	if f.changed do set_ui(&app.adding_text, f.text)
	if f.submitted && app.adding_text != "" {
		new_note(.Task, l, app.adding_text)
		set_ui(&app.adding_text, "")
		edit_set(fid, "")
	}
	if f.cancelled || (!f.focused && ed.id != fid) do app.adding = 0
	return f.height + 19
}

// move_card puts a card into list l before its index-th open card.
move_card :: proc(nid: Note_Id, l: Note_Id, index: int) {
	others := make([dynamic]Note_Id, context.temp_allocator)
	for t in children(l, .Task) do if t != nid && !note(t).done do append(&others, t)
	order: f32
	switch {
	case len(others) == 0:
		order = 1
	case index <= 0:
		order = note(others[0]).order - 1
	case index >= len(others):
		order = note(others[len(others) - 1]).order + 1
	case:
		order = (note(others[index - 1]).order + note(others[index]).order) / 2
	}
	n := note(nid)
	n.parent = l
	n.order = order
	touch(n)
}

// The list view.

@(private = "file")
list_view :: proc(lists: []Note_Id, area: Rect) {
	sid := id("board-scroll")
	off := scroll_begin(sid, area)
	x := area.x + 20
	w := min(f32(940), area.width - 40)
	y := area.y - off
	for l in lists {
		n := note(l)
		open, done := list_tasks(l)
		cy := y + 15
		rrect({x + 8, cy - 4, 8, 8}, 3, TINTS[n.tint])
		at := x + 24 + mid_text(x + 24, cy, n.title == "" ? "Untitled" : n.title, style(.Semibold, 13, TEXT), 1.45) + 8
		mid_text(at, cy, fmt.tprintf("%d", len(open)), style(.Regular, 13, FAINT), 1.45)
		y += 30
		for t in open do y += list_row(t, x, y, w)
		for t in done do y += list_row(t, x, y, w)
		y += 14
	}
	scroll_end(sid, y + off - area.y + 40)
}

@(private = "file")
list_row :: proc(nid: Note_Id, x, y, w: f32) -> f32 {
	n := note(nid)
	r := Rect{x, y, w, 38}
	rid := id("row", int(nid))
	if clicked(rid, r) do open_peek(nid)
	old := batch.alpha
	if n.done do batch.alpha = 0.55
	defer batch.alpha = old
	if ui.hot == rid || app.peek == nid do rrect(r, 7, ui.hot == rid ? HOVER : SURFACE)
	cy := y + 19
	if checkbox(id("row-check", int(nid)), x + 8, cy, n.done, .Small) do set_done(nid, !n.done)
	dst := style(.Regular, 12.5, FAINT)
	date := day_short(n.updated)
	right := x + w - 8
	mid_text(right - measure(date, dst), cy, date, dst, 1.45)
	right -= 56 + 10
	items := card_chips(nid, true)
	iw: f32 = 0
	for it, i in items do iw += it.w + (i > 0 ? 6 : 0)
	at := right - iw
	for it in items {
		draw_chip_item(it, at, cy - 10)
		at += it.w + 6
	}
	tst := style(.Medium, 13, n.done ? MUTED : TEXT)
	tst.strike = n.done
	title := fit(n.title == "" ? "Untitled" : n.title, tst, right - iw - 10 - (x + 32))
	mid_text(x + 32, cy, title, tst, 1.45)
	return 38
}

// The table view.

@(private = "file")
table_view :: proc(lists: []Note_Id, area: Rect) {
	sid := id("board-scroll")
	off := scroll_begin(sid, area)
	x := area.x + 20
	w := area.width - 40
	y := area.y - off
	cols := [5]f32{x + 10, x + 456, x + 703, x + 834, x + w - 82}
	hst := style(.Medium, 12.5, MUTED)
	for label, i in ([5]string{"Name", "List", "Status", "Tags", "Updated"}) do mid_text(cols[i], y + 16, label, hst, 1.45)
	fill({x, y + 31, w, 1}, LINE)
	y += 32
	for l in lists {
		open, done := list_tasks(l)
		for t in open do y += table_row(t, l, cols, x, y, w)
		for t in done do y += table_row(t, l, cols, x, y, w)
	}
	scroll_end(sid, y + off - area.y + 40)
}

@(private = "file")
table_row :: proc(nid, l: Note_Id, cols: [5]f32, x, y, w: f32) -> f32 {
	n := note(nid)
	r := Rect{x, y, w, 38}
	rid := id("trow", int(nid))
	if clicked(rid, r) do open_peek(nid)
	if ui.hot == rid || app.peek == nid do rrect(r, 7, ui.hot == rid ? HOVER : SURFACE)
	cy := y + 19
	old := batch.alpha
	if n.done do batch.alpha = 0.55
	if checkbox(id("trow-check", int(nid)), cols[0], cy, n.done, .Small) do set_done(nid, !n.done)
	tst := style(.Medium, 13, n.done ? MUTED : TEXT)
	mid_text(cols[0] + 24, cy, fit(n.title == "" ? "Untitled" : n.title, tst, cols[1] - cols[0] - 40), tst, 1.45)
	list_pill(cols[1], cy - 10, note(l).title, note(l).tint)
	batch.alpha = old
	kind := Status_Kind.Backlog
	if n.done do kind = .Done
	else if on_today(n) do kind = .Today
	status(cols[2], cy, kind)
	if n.done do batch.alpha = 0.55
	draw_tags(cols[3], cy - 10, n.tags)
	mid_text(cols[4], cy, day_short(n.updated), style(.Regular, 13, FAINT), 1.45)
	batch.alpha = old
	return 38
}

// An empty board says what a list is and offers to make one.

@(private = "file")
empty_board :: proc(b: Note_Id, area: Rect) {
	cx := area.x + area.width / 2
	y := area.y + 140
	ir := Rect{cx - 22, y, 44, 44}
	rrect(ir, 12, CARD)
	draw_icon(.Board, cx - 10, y + 12, 20, 20, MUTED)
	y += 44 + 14
	hst := style(.Semibold, 16, TEXT)
	label := "No lists on this board yet"
	text(cx - measure(label, hst) / 2, y, label, hst, 1.45)
	y += 16 * 1.45 + 14
	y += text_centered(cx - 170, y, 340, "A list is a column of notes, like \"sideprojects\" or \"quiero pasta\". Add one, then drag notes into it.", style(.Regular, 13.5, MUTED), 1.55) + 14
	bst := style(.Semibold, 13, BG)
	bw := 12 + 14 + 6 + measure("Add a list", bst) + 12
	br := Rect{cx - bw / 2, y, bw, 32}
	bid := id("empty-add-list", int(b))
	if clicked(bid, br) {
		l := new_note(.List, b, "")
		focus_later(id("list-name", int(l)))
	}
	rrect(br, 8, ui.hot == bid ? hex(0x9a8df7) : ACCENT)
	draw_icon(.Plus, br.x + 12, y + 9, 14, 14, BG, 2.25)
	mid_text(br.x + 32, y + 16, "Add a list", bst, 1.45)
}

// Menus under the board's chips: the filter, and which lists show.

Board_Menu :: enum u8 {
	None,
	Filter,
	Lists,
	More, // a page's ⋯ menu
}

open_board_menu :: proc(m: Board_Menu, at: Vec2) {
	if app.board_menu == m {
		app.board_menu = .None
		return
	}
	app.board_menu = m
	app.board_menu_at = at
	app.board_menu_frame = ui.frame
}

@(private = "file")
board_menus :: proc(b: Note_Id) {
	app.filter = app.board_menu == .Filter
	switch app.board_menu {
	case .None, .More:
		return
	case .Filter:
		// The tags this board's tasks use, and any already filtered by.
		used: Tag_Set = app.filter_tags
		for l in children(b, .List) do for t in children(l, .Task) do used += tag_set(note(t).tags)
		h := 6 + 26.7 + f32(card_bits(used)) * 31 + 1 + 2 * 31 + 6
		r := menu_begin(app.board_menu_at, 218, h)
		if r == {} do return
		y := r.y + 6
		text(r.x + 14, y + 6, "Tags", style(.Regular, 11.5, MUTED), 1.45)
		y += 26.7
		for t, i in db.tags {
			if i not_in used do continue
			if menu_option(id("filter-tag", i), r.x + 6, y, t.name, i in app.filter_tags, TINTS[t.tint]) {
				if i in app.filter_tags do app.filter_tags -= {i}
				else do app.filter_tags += {i}
			}
			y += 31
		}
		fill({r.x + 6, y, 206, 1}, LINE)
		y += 1
		if menu_option(id("hide-done"), r.x + 6, y, "Hide done", app.hide_done, {}, .Eye_Off) do app.hide_done = !app.hide_done
		y += 31
		if menu_option(id("edit-tags"), r.x + 6, y, "Edit tags", false, {}, .Tag, MUTED) do toast("Tags are made and picked from a note's Tags field")
	case .Lists:
		lists := children(b, .List)
		h := 6 + 26.7 + f32(len(lists) + 1) * 31 + 6
		r := menu_begin(app.board_menu_at, 218, h)
		if r == {} do return
		y := r.y + 6
		text(r.x + 14, y + 6, "Lists", style(.Regular, 11.5, MUTED), 1.45)
		y += 26.7
		if menu_option(id("only-all"), r.x + 6, y, "All notes", app.only_list == 0, {}, .Bookmark) {
			app.only_list = 0
			app.board_menu = .None
		}
		y += 31
		for l in lists {
			if menu_option(id("only", int(l)), r.x + 6, y, note(l).title, app.only_list == l, TINTS[note(l).tint]) {
				app.only_list = l
				app.board_menu = .None
			}
			y += 31
		}
	}
}

// menu_begin draws a menu's box at at, closing it on a press outside; it
// returns nothing once closed.
menu_begin :: proc(at: Vec2, w, h: f32) -> Rect {
	r := Rect{at.x, at.y, w, h}
	if r.x + w > plat.w - 8 do r.x = plat.w - 8 - w
	if plat.pressed && ui.frame > app.board_menu_frame && !contains(r, plat.mouse) {
		app.board_menu = .None
		return {}
	}
	shadow(r, 10, {0, 16}, 40, 0, {0, 0, 0, 128})
	rrect(r, 10, CARD)
	stroke(r, 10, 1, LINE)
	block(r)
	return r
}

// menu_option is a row of a menu: a lead (a colour swatch or an icon), its
// label, and a check when it's on.
menu_option :: proc(oid: Id, x, y: f32, label: string, checked: bool, swatch: Color, icon := Icon.Logo, color := TEXT) -> bool {
	r := Rect{x, y, 206, 31}
	c := clicked(oid, r)
	if ui.hot == oid do rrect(r, 7, MENU_HOVER)
	cy := y + 15.5
	if swatch.a > 0 do rrect({x + 8 + 3.5, cy - 3.5, 7, 7}, 2, swatch)
	else if icon != .Logo do draw_icon(icon, x + 8, cy - 7, 14, 14, color)
	mid_text(x + 31, cy, label, style(.Regular, 13, color), 1.45)
	if checked do draw_icon(.Check, x + 206 - 8 - 14, cy - 7, 14, 14, ACCENT, 2.5)
	return c
}
