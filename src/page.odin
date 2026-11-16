package systemv2

import "core:fmt"
import "core:strings"

// A task or a note shown whole: a header with where it lives, the document
// (title, body, subtasks or the notes inside), and a rail with what links
// here.

DOC_W :: 712
RAIL_W :: 280

page_screen :: proc(r: Rect) {
	nid := app.page
	if nid == 0 || note(nid).deleted {
		go_today()
		return
	}
	n := note(nid)

	view := Rect{r.x, r.y + 58, r.width, r.height - 58}
	sid := id("main")
	off := scroll_begin(sid, view)
	avail := r.width - 148
	dw := clamp(avail - RAIL_W - 48, 420, DOC_W)
	x := r.x + 74
	y := view.y + 34 - off
	h: f32
	if n.kind == .Task do h = task_doc(nid, x, y, dw)
	else do h = note_doc(nid, x, y, dw)
	rh := rail(nid, x + dw + 48, y + 6)
	scroll_end(sid, max(h, rh + 6) + 34 + 80)

	page_header(nid, r)
}

// page_style is a page's body: 15px text, 20px headings.
page_style :: proc() -> Doc_Style {
	return {
		base = style(.Regular, 15, with_alpha(TEXT, 0.878)),
		lh = 1.65,
		rich = true,
		wrap = true,
		strong = TEXT,
		link_color = LINK,
		heading = style(.Semibold, 20, TEXT, -0.2),
		quote = MUTED,
		chips = true,
	}
}

@(private = "file")
page_header :: proc(nid: Note_Id, r: Rect) {
	n := note(nid)
	fill({r.x, r.y, r.width, 58}, BG)
	cy := r.y + 29
	x := r.x + 28
	cst := style(.Regular, 12.5, MUTED)
	crumb :: proc(x: ^f32, cy: f32, cid: Id, label: string, st: Style) -> bool {
		w := measure(label, st)
		c := clicked(cid, {x^ - 3, cy - 11, w + 6, 22})
		s := st
		if ui.hot == cid do s.color = TEXT
		mid_text(x^, cy, label, s, 1.45)
		x^ += w + 6
		draw_icon(.Chevron_Right, x^, cy - 6, 12, 12, FAINT, 2)
		x^ += 18
		return c
	}
	if n.kind == .Task {
		if b, l := board_of(nid); b != 0 {
			draw_icon(.Board, x, cy - 6.5, 13, 13, MUTED)
			x += 19
			if crumb(&x, cy, id("crumb-b", int(b)), note(b).title, cst) do go_board(b)
			if crumb(&x, cy, id("crumb-l", int(l)), note(l).title, cst) do go_board(b)
		} else {
			draw_icon(.Sun, x, cy - 6.5, 13, 13, MUTED)
			x += 19
			if crumb(&x, cy, id("crumb-today"), "Today", cst) do go_today()
		}
		if is_subtask(nid) {
			p := note(nid).parent
			if crumb(&x, cy, id("crumb-p", int(p)), note(p).title, cst) do open_note(p)
		}
	} else {
		chain := make([dynamic]Note_Id, context.temp_allocator)
		for p := n.parent; p != 0; p = note(p).parent do inject_at(&chain, 0, p)
		if len(chain) > 0 {
			draw_icon(.Note_Bare, x, cy - 6.5, 13, 13, MUTED)
			x += 19
		}
		for p in chain do if crumb(&x, cy, id("crumb-p", int(p)), note(p).title, cst) do open_note(p)
	}
	mid_text(x, cy, fit(n.title == "" ? "Untitled" : n.title, style(.Medium, 12.5, TEXT), r.x + r.width - 28 - 30 - x - 20), style(.Medium, 12.5, n.title == "" ? FAINT : TEXT), 1.45)

	more := Rect{r.x + r.width - 28 - 30, cy - 15, 30, 30}
	mid := id("page-more", int(nid))
	if icon_button(mid, more, .More, 15, MUTED) {
		app.menu = {nid = nid, line = -1, at = {more.x + 30 - 210, more.y + 36}, frame = ui.frame, open = true}
	}
}

// task_doc is a task as a page: its box and title, fields, subtasks, notes
// and log.
@(private = "file")
task_doc :: proc(nid: Note_Id, x, y0, w: f32) -> f32 {
	n := note(nid)
	y := y0
	tf := field(id("page-title", int(nid)), x + 36, y, w - 36, n.title, plain(style(.Bold, 32, TEXT, -0.64), 1.2), {placeholder = "Untitled"})
	if checkbox(id("page-check", int(nid)), x, y + tf.height / 2, n.done, .Page) do set_done(nid, !n.done)
	if tf.changed do set_text(&n.title, tf.text)
	if tf.submitted do blur()
	y += tf.height

	// Where it is: on Today or not, and its list.
	y += 14
	at := x + 36
	tid := id("page-today", int(nid))
	if !n.done && !is_subtask(nid) {
		on := on_today(n)
		st := style(.Semibold, 11.5, on ? ACCENT : ui.hot == tid ? TEXT : MUTED)
		label := on ? "On Today" : "Put on Today"
		tw := 7 + 11 + 4 + measure(label, st) + 7
		if clicked(tid, {at, y, tw, 20}) {
			if on do take_off_today(nid)
			else do put_on_today(nid)
		}
		rrect({at, y, tw, 20}, 5, on ? with_alpha(ACCENT, 0.13) : SURFACE)
		draw_icon(.Sun, at + 7, y + 4.5, 11, 11, st.color, 2)
		mid_text(at + 22, y + 10, label, st)
		at += tw + 6
	}
	if !is_subtask(nid) {
		lid := id("page-list", int(nid))
		if _, l := board_of(nid); l != 0 {
			lw := list_pill(at, y, note(l).title, note(l).tint)
			if clicked(lid, {at, y, lw, 20}) do open_list_menu(nid, {at, y + 24})
		} else {
			st := style(.Regular, 11.5, ui.hot == lid ? TEXT : MUTED)
			lw := 7 + measure("Move to list…", st) + 7
			if clicked(lid, {at, y, lw, 20}) do open_list_menu(nid, {at, y + 24})
			rrect({at, y, lw, 20}, 5, SURFACE)
			mid_text(at + 7, y + 10, "Move to list…", st)
		}
	}
	y += 20 + 18

	subs := children(nid, .Task)
	for s in subs do y += subtask_row(s, x, y, w, 1)
	h, add := add_row(id("page-add-sub", int(nid)), x, y, "Add subtask")
	if add do new_subtask(new_note(.Task, nid, ""), 1)
	y += h

	y += heading(x, y, "Notes", 30)
	bf := field(id("page-body", int(nid)), x, y, w, n.body, page_style(), {placeholder = "Write anything", place_color = FAINT, multiline = true})
	if bf.link != "" do follow_link(bf.link)
	if bf.changed do set_text(&n.body, bf.text)
	y += max(bf.height, 15 * 1.65)

	y += heading(x, y, "Log", 8)
	y += log_input(nid, x, y, w)
	y += log_entries(nid, x + 5, y + 16, w - 5) + 16
	return y - y0
}

// heading is one of the page's own section titles, 20px.
@(private = "file")
heading :: proc(x, y: f32, label: string, top: f32) -> f32 {
	text(x, y + top, label, style(.Semibold, 20, TEXT, -0.2), 1.65)
	return top + 20 * 1.65 + 8
}

// note_doc is a note as a page: title, fields, body and the notes inside it.
@(private = "file")
note_doc :: proc(nid: Note_Id, x, y0, w: f32) -> f32 {
	n := note(nid)
	y := y0
	tf := field(id("page-title", int(nid)), x, y, w, n.title, plain(style(.Bold, 32, TEXT, -0.64), 1.2), {placeholder = "Untitled"})
	if tf.changed do set_text(&n.title, tf.text)
	if tf.submitted do focus_later(id("page-body", int(nid)))
	y += tf.height + 18
	bf := field(id("page-body", int(nid)), x, y, w, n.body, page_style(), {placeholder = "Write anything. [[ links a note, - makes a list, # a heading", place_color = FAINT, multiline = true})
	if bf.link != "" do follow_link(bf.link)
	if bf.changed do set_text(&n.body, bf.text)
	y += max(bf.height, 15 * 1.65)

	// The notes inside, a row each, and a way to make one.
	kids := children(nid, .Page)
	if len(kids) > 0 do y += heading(x, y, "Inside", 30)
	else do y += 18
	for k in kids {
		kn := note(k)
		r := Rect{x - 8, y, w + 16, 34}
		kid := id("kid", int(k))
		if clicked(kid, r) do open_note(k)
		right_click(kid, r, k)
		if ui.hot == kid do rrect(r, 7, HOVER)
		draw_icon(len(children(k, .Page)) > 0 ? .Folder : .Note, x, y + 10, 14, 14, MUTED)
		tst := style(.Regular, 14, kn.title == "" ? FAINT : TEXT)
		at := x + 24 + mid_text(x + 24, y + 17, fit(kn.title == "" ? "Untitled" : kn.title, tst, w * 0.5), tst, 1.45)
		ex := excerpt(kn.body)
		est := style(.Regular, 13, FAINT)
		if ex != "" do mid_text(at + 12, y + 17, fit(ex, est, x + w - at - 12), est, 1.45)
		y += 34
	}
	h, add := add_row(id("kid-new", int(nid)), x, y, "New note inside")
	if add do new_page(nid)
	y += h
	return y - y0
}

// excerpt is a body's first line, its marks taken out.
excerpt :: proc(body: string) -> string {
	lo, hi := para_range(body, 0)
	return unmark(strip_prefix(body[lo:hi]))
}

// unmark is text with its marks taken out, for a one-line preview.
unmark :: proc(s: string) -> string {
	out, _ := strings.remove_all(s, "**", context.temp_allocator)
	out, _ = strings.remove_all(out, "[[", context.temp_allocator)
	out, _ = strings.remove_all(out, "]]", context.temp_allocator)
	out, _ = strings.remove_all(out, "`", context.temp_allocator)
	return out
}

// The rail: what links here.

@(private = "file")
rail :: proc(nid: Note_Id, x, y0: f32) -> f32 {
	y := y0
	links := backlinks(nid)
	if len(links) == 0 do return 0
	y += rail_title(x, y, "Linked from", len(links))
	for b, i in links {
		y += link_row(b, i, x, y) + 2
	}
	return y - y0
}

@(private = "file")
rail_title :: proc(x, y: f32, label: string, count: int) -> f32 {
	st := style(.Semibold, 11, FAINT, 0.88)
	text(x + 8, y, upper(label), st, 1.45)
	c := fmt.tprintf("%d", count)
	text(x + RAIL_W - 8 - measure(c, st) + 0.88, y, c, st, 1.45)
	return 11 * 1.45 + 6 + 2
}

@(private = "file")
link_row :: proc(b: Backlink, i: int, x, y: f32) -> f32 {
	title := b.from != 0 ? note(b.from).title : fmt.tprintf("%s%s", day_label(b.day), b.day == db.today ? " · Today" : "")
	if title == "" do title = "Untitled"
	est := style(.Regular, 12, MUTED)
	eh := text_height(RAIL_W - 16 - 23, b.excerpt, est, 1.45)
	h := 14 + 13 * 1.45 + eh
	r := Rect{x, y, RAIL_W, h}
	lid := id("backlink", i)
	if clicked(lid, r) {
		switch {
		case b.from == 0:
			go_today()
			if b.day != db.today do app.day_open[b.day] = true
		case:
			open_note(b.from)
		}
	}
	if ui.hot == lid do rrect(r, 7, HOVER)
	icon := Icon.Note_Lines
	if b.from == 0 do icon = .Sun
	else if note(b.from).kind == .Task do icon = .Check
	else if note(b.from).kind == .Board do icon = .Board
	draw_icon(icon, x + 8, y + 7 + 2, 14, 14, MUTED)
	text(x + 31, y + 7, title, style(.Medium, 13, TEXT), 1.45)
	text_block(x + 31, y + 7 + 13 * 1.45, RAIL_W - 16 - 23, b.excerpt, est, 1.45)
	return h
}

// add_row is a quiet "+ label" row that does something when clicked.
add_row :: proc(aid: Id, x, y: f32, label: string) -> (h: f32, click: bool) {
	st := style(.Regular, 13.5, FAINT)
	h = 10 + 13.5 * 1.45
	r := Rect{x, y, 4 + 16 + 10 + measure(label, st) + 8, h}
	click = clicked(aid, r)
	if ui.hot == aid do st.color = MUTED
	draw_icon(.Plus, x + 4, y + h / 2 - 8, 16, 16, st.color, 2)
	mid_text(x + 30, y + h / 2, label, st, 1.45)
	return
}

// log_input is where a line goes onto a task's log: Enter adds it, dated
// today. It's the same as writing it under the task on Today.
log_input :: proc(nid: Note_Id, x, y, w: f32) -> f32 {
	fid := id("log-input", int(nid))
	lh: f32 = 1.65
	ds := plain(style(.Regular, 13.5, TEXT), lh)
	h: f32 = 16 + 13.5 * lh
	r := Rect{x, y, w, h}
	if hover(fid ~ 1, r) {
		ui.cursor = .Text
		if plat.pressed && !focused(fid) {
			focus(fid, app.log_text)
			ed.claimed = true
		}
	}
	rrect(r, 8, SURFACE)
	f := field(fid, x + 10, y + 8, w - 20, focused(fid) ? app.log_text : "", ds, {placeholder = "Write what happened, Enter adds it", place_color = MUTED})
	if f.changed do set_ui(&app.log_text, f.text)
	if f.submitted && len(app.log_text) > 0 {
		add_log(nid, app.log_text)
		set_ui(&app.log_text, "")
		edit_set(fid, "")
	}
	return max(h, f.height + 16)
}

// log_entries lists a task's log, newest day first, each line under its day.
log_entries :: proc(nid: Note_Id, x, y0, w: f32) -> f32 {
	y := y0
	last: Day = -1
	for li in logs_of(nid) {
		l := &db.logs[li]
		if l.day != last {
			if last != -1 do y += 14
			label := day_label(l.day)
			if l.day == db.today do label = fmt.tprintf("%s · today", label)
			text(x, y, label, style(.Semibold, 12.5, MUTED), 1.55)
			y += 12.5 * 1.55 + 3
			last = l.day
		}
		ds := Doc_Style{base = style(.Regular, 14, with_alpha(TEXT, 0.85)), lh = 1.55, rich = true, wrap = true, strong = TEXT, link_color = LINK, chips = true}
		fid := id("log-entry", li)
		f := field(fid, x, y, w, l.text, ds)
		right_click(fid, {x, y, w, f.height}, 0, li)
		log_edited(li, f)
		y += f.height + 2
	}
	return y - y0
}
