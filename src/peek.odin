package systemv2

import "core:fmt"

// The peek panel opens a task over whatever screen it was clicked on, from
// the right, without leaving it: its fields, description, subtasks and log,
// all editable. "Open as page" shows the same task whole.

PEEK_W :: 460

open_peek :: proc(task: Note_Id) {
	nid := top_task(task)
	if nid != app.peek_shown {
		app.more_log = false
		scroll_reset(id("peek-body"))
	}
	app.peek = nid
	app.peek_shown = nid
	blur()
}

peek_panel :: proc() {
	target: f32 = app.peek != 0 ? 1 : 0
	if script_running() do app.peek_t = target
	ease(&app.peek_t, target, 22)
	nid := app.peek != 0 ? app.peek : app.peek_shown
	if app.peek_t <= 0 || nid == 0 do return
	if note(nid).deleted {
		app.peek = 0
		return
	}
	n := note(nid)
	off := (1 - app.peek_t) * (PEEK_W + 80)
	x := plat.w - PEEK_W + off
	r := Rect{x, TOP, PEEK_W, plat.h - TOP}
	shadow(r, 0, {0, 24}, 60, 0, {0, 0, 0, 153})
	fill(r, PEEK_BG)
	fill({x, TOP, 1, r.height}, PEEK_LINE)
	block(r)

	// Where it lives, and the ways out.
	cy: f32 = TOP + 24
	cx := x + 21
	cst := style(.Regular, 12.5, MUTED)
	b, l := board_of(nid)
	if b != 0 {
		draw_icon(.Board, cx, cy - 6.5, 13, 13, MUTED)
		cx += 19
		bid := id("peek-board")
		bw := measure(note(b).title, cst)
		if clicked(bid, {cx - 2, cy - 10, bw + 4, 20}) do go_board(b)
		mid_text(cx, cy, note(b).title, ui.hot == bid ? style(.Regular, 12.5, TEXT) : cst, 1.45)
		cx += bw + 6
		draw_icon(.Chevron_Right, cx, cy - 6, 12, 12, FAINT, 2)
		cx += 18
		mid_text(cx, cy, note(l).title, cst, 1.45)
	} else if on_today(n) {
		draw_icon(.Sun, cx, cy - 6.5, 13, 13, MUTED)
		mid_text(cx + 19, cy, "Today", cst, 1.45)
	}
	close := Rect{x + PEEK_W - 12 - 28, TOP + 10, 28, 28}
	if icon_button(id("peek-close"), close, .Close, 13, MUTED, 2) do app.peek = 0
	ost := style(.Regular, 12, MUTED)
	ow := 8 + 13 + 6 + measure("Open as page", ost) + 8
	orr := Rect{close.x - 4 - ow, TOP + 10, ow, 28}
	oid := id("peek-open")
	if clicked(oid, orr) do open_note(nid)
	if ui.hot == oid {
		rrect(orr, 6, RAISED)
		ost.color = TEXT
	}
	draw_icon(.Expand, orr.x + 8, cy - 6.5, 13, 13, ost.color, 2)
	mid_text(orr.x + 27, cy, "Open as page", ost, 1.45)
	fill({x + 1, TOP + 48, PEEK_W - 1, 1}, PEEK_LINE)

	view := Rect{x + 1, TOP + 49, PEEK_W - 1, r.height - 49}
	sid := id("peek-body")
	so := scroll_begin(sid, view)
	bx := x + 1 + 24
	bw: f32 = PEEK_W - 1 - 48
	y := view.y + 22 - so

	// Title.
	tf := field(id("peek-title", int(nid)), bx + 32, y, bw - 32, n.title, plain(style(.Semibold, 21, TEXT, -0.21), 1.45), {placeholder = "Untitled"})
	if checkbox(id("peek-check", int(nid)), bx, y + tf.height / 2, n.done, .Peek) do set_done(nid, !n.done)
	if tf.changed do set_text(&n.title, tf.text)
	if tf.submitted do blur()
	y += tf.height

	// Fields.
	y += 14
	prop_label(bx, y, .Status, "Status")
	status_value(nid, bx + 108, y + 16)
	y += 32 + 2
	prop_label(bx, y, .Tag, "Tags")
	tags_value(nid, bx + 108, y + 6)
	y += 32 + 4

	// Description.
	y += 10
	df := field(id("peek-desc", int(nid)), bx, y, bw, n.body, desc_style(), {placeholder = "Add a description", place_color = FAINT, multiline = true})
	if df.link != "" do follow_link(df.link)
	if df.changed do set_text(&n.body, df.text)
	y += df.height

	y += subtasks_block(nid, bx, y, bw, 0, .Weekday)

	y += section_head(bx, y, bw, "Log", "")
	y += log_input(nid, bx, y, bw)
	y += log_entries(nid, bx + 5, y + 16, bw - 5, app.more_log ? -1 : 3, false) + 16
	y += 40
	scroll_end(sid, y + so - view.y)
}

// desc_style is a task's description in the peek: the body, smaller.
desc_style :: proc() -> Doc_Style {
	return {
		base = style(.Regular, 14, with_alpha(TEXT, 0.851)),
		lh = 1.6,
		rich = true,
		wrap = true,
		strong = TEXT,
		link_color = LINK,
		heading = style(.Semibold, 16, TEXT),
		quote = MUTED,
		chips = true,
	}
}

prop_label :: proc(x, y: f32, icon: Icon, label: string) {
	draw_icon(icon, x, y + 9, 14, 14, MUTED)
	mid_text(x + 22, y + 16, label, style(.Regular, 13, MUTED), 1.45)
}

// status_value shows whether a task is on Today, waiting or done; clicking
// it puts it on Today or takes it off.
status_value :: proc(nid: Note_Id, x, cy: f32) {
	n := note(nid)
	kind := Status_Kind.Backlog
	if n.done do kind = .Done
	else if on_today(n) do kind = .Today
	w: f32
	switch kind {
	case .Today:
		w = today_pill_width()
	case .Backlog, .Done:
		w = 14 + measure(kind == .Done ? "Done" : "Backlog", style(.Medium, 13, TEXT))
	}
	r := Rect{x - 5, cy - 12, w + 10, 24}
	sid := id("status", int(nid))
	if clicked(sid, r) {
		switch kind {
		case .Today:
			take_off_today(nid)
		case .Backlog:
			put_on_today(nid)
		case .Done:
			set_done(nid, false)
		}
	}
	if ui.hot == sid && kind != .Today do rrect(r, 6, HOVER)
	if kind == .Today do today_pill(x, cy - 10)
	else do status(x, cy, kind)
}

// tags_value shows a note's tags and a + that opens the tag menu. A note's
// page spells it out as a "+ tag" chip.
tags_value :: proc(nid: Note_Id, x, y: f32, spelled := false, lh: f32 = 1.45) {
	n := note(nid)
	at := x
	if n.tags.n > 0 do at += draw_tags(x, y, n.tags, lh) + 6
	aid := id("add-tag", int(nid))
	hot := ui.hot == aid || app.tag_menu == nid
	if spelled {
		r := Rect{at, y, tag_width("+ tag"), 20}
		if clicked(aid, r) do open_tag_menu(nid, {r.x, r.y + 26})
		tag(at, y, "+ tag", .Gray, lh)
		if hot do rrect(r, 5, with_alpha(TEXT, 0.04))
		return
	}
	r := Rect{at, y, 20, 20}
	if clicked(aid, r) do open_tag_menu(nid, {r.x, r.y + 26})
	rrect(r, 5, hot ? RAISED : SURFACE)
	draw_icon(.Plus, r.x + 4.5, r.y + 4.5, 11, 11, ui.hot == aid ? TEXT : MUTED, 2)
}

// section_head is a small uppercase heading with a count at the right.
section_head :: proc(x, y, w: f32, label, count: string) -> f32 {
	st := style(.Semibold, 11, FAINT, 0.88)
	text(x, y + 24, upper(label), st, 1.45)
	if count != "" {
		c := upper(count)
		text(x + w - measure(c, st) + 0.88, y + 24, c, st, 1.45)
	}
	return 24 + 11 * 1.45 + 6
}

// subtasks_block is a task's subtasks under their heading, and a row to add
// one.
subtasks_block :: proc(nid: Note_Id, x, y0, w: f32, ctx: int, date: Date_Shown) -> f32 {
	y := y0
	done, total := subtask_counts(nid)
	y += section_head(x, y, w, "Subtasks", total > 0 ? fmt.tprintf("%d of %d", done, total) : "")
	for s in children(nid, .Task) do y += subtask_row(s, x, y, w, ctx, date)
	h, add := add_row(id("add-sub", int(nid)), x, y, "Add subtask")
	if add do new_subtask(new_note(.Task, nid, ""), ctx)
	return y + h - y0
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
// today.
log_input :: proc(nid: Note_Id, x, y, w: f32, lh: f32 = 1.45) -> f32 {
	fid := id("log-input", int(nid))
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
	f := field(fid, x + 10, y + 8, w - 20, focused(fid) ? app.log_text : "", ds, {placeholder = "Where are you with it? Enter adds it to the log", place_color = MUTED})
	if f.changed do set_ui(&app.log_text, f.text)
	if f.submitted && len(app.log_text) > 0 {
		add_log(nid, app.log_text)
		set_ui(&app.log_text, "")
		edit_set(fid, "")
	}
	return max(h, f.height + 16)
}

// log_entries lists a task's log, newest first, each line under its day;
// limit cuts it short with a way to see the rest.
log_entries :: proc(nid: Note_Id, x, y0, w: f32, limit: int, today_mark: bool) -> f32 {
	y := y0
	logs := logs_of(nid)
	for li, i in logs {
		if limit >= 0 && i >= limit {
			st := style(.Regular, 12.5, MUTED)
			label := fmt.tprintf("Show %d more", len(logs) - limit)
			mid := id("more-log", int(nid))
			y += 12
			if clicked(mid, {x + 22, y, measure(label, st), 20}) do app.more_log = true
			if ui.hot == mid do st.color = TEXT
			text(x + 22, y, label, st, 1.55)
			return y - y0 + 20
		}
		if i > 0 do y += 14
		l := &db.logs[li]
		circle({x + 4, y + 9.5}, 4, i == 0 ? ACCENT : LINE)
		tx := x + 22
		label := day_label(l.day)
		if today_mark && l.day == db.today do label = fmt.tprintf("%s · today", label)
		text(tx, y, label, style(.Semibold, 12.5, TEXT), 1.55)
		ty := y + 12.5 * 1.55 + 3
		ds := Doc_Style{base = style(.Regular, 13.5, with_alpha(TEXT, 0.8)), lh = 1.55, rich = true, wrap = true, strong = TEXT, link_color = LINK, chips = true}
		f := field(id("log-entry", li), tx, ty, x + w - tx, l.text, ds)
		log_edited(li, f)
		y = ty + f.height
	}
	return y - y0
}
