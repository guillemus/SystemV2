package systemv2

import "core:fmt"
import "core:strings"
import "libs:dui"

// A task or a note shown whole: a header with where it lives, the document
// (title, body, subtasks or the notes inside), and a rail with what links
// here.

DOC_W :: 712
RAIL_W :: 280

page_screen :: proc() {
	nid := app.page
	if nid == 0 || note(nid).deleted {
		go_today()
		return
	}
	n := note(nid)
	page_header(nid)
	avail := ui.size.x - SIDEBAR - 148
	dw := clamp(avail - RAIL_W - 48, 420, DOC_W)
	if dui.scroll(ui, {width = dui.grow(), height = dui.grow(), key = u64(nid)}) {
		if dui.row(ui, {width = dui.grow(), padding = {74, 34, 40, 80}, gap = 48}) {
			if dui.column(ui, {width = dui.fixed(dw)}) {
				if n.kind == .Task do task_doc(nid)
				else do note_doc(nid)
			}
			if dui.column(ui, {width = dui.fixed(RAIL_W), padding = {0, 6, 0, 0}}) do rail(nid)
		}
	}
}

// page_style is a page's body: 15px text, 20px headings.
page_look :: proc(placeholder: string) -> Ed_Look {
	return {
		size = 15,
		color = with_alpha(TEXT, 0.878),
		lh = 1.65,
		rich = .Page,
		multiline = true,
		placeholder = placeholder,
	}
}

@(private = "file")
crumb :: proc(label: string, key: u64, loc := #caller_location) -> bool {
	if dui.box(
		ui,
		{padding = {3, 0, 3, 0}, clickable = true, cursor = .Pointer, role = .Link, label = label, key = key},
		loc,
	) {
		txt(untitled(label), 12.5, dui.here(ui).hovered ? TEXT : MUTED, lh = 1.45)
	}
	c := dui.interact(ui, ui.last_id).clicked
	dui.gap(ui, 3)
	icon(.Chevron_Right, 12, FAINT, 2)
	dui.gap(ui, 3)
	return c
}

@(private = "file")
page_header :: proc(nid: Note_Id) {
	n := note(nid)
	if dui.row(ui, {width = dui.grow(), height = dui.fixed(58), padding = {28, 0, 28, 0}, gap = 3, align = .Center}) {
		if n.kind == .Task {
			if b, l := board_of(nid); b != 0 {
				icon(.Board, 13, MUTED)
				dui.gap(ui, 3)
				if crumb(note(b).title, u64(b)) do go_board(b)
				if crumb(note(l).title, u64(l)) do go_board(b)
			} else {
				icon(.Sun, 13, MUTED)
				dui.gap(ui, 3)
				if crumb("Today", 1) do go_today()
			}
			if is_subtask(nid) {
				p := note(nid).parent
				if crumb(note(p).title, u64(p)) do open_note(p)
			}
		} else {
			chain := make([dynamic]Note_Id, context.temp_allocator)
			for p := n.parent; p != 0; p = note(p).parent do inject_at(&chain, 0, p)
			if len(chain) > 0 {
				icon(.Note_Bare, 13, MUTED)
				dui.gap(ui, 3)
			}
			for p in chain do if crumb(note(p).title, u64(p)) do open_note(p)
		}
		txt(untitled(n.title), 12.5, n.title == "" ? FAINT : TEXT, .Medium, 1.45, width = dui.grow())
		more := icon_button(.More, 15, 30, MUTED, "More")
		if dui.menu(ui, more, {align = .End}) do note_menu_items(nid)
	}
}


// task_doc is a task as a page: its box and title, where it is, subtasks,
// notes and log.
@(private = "file")
task_doc :: proc(nid: Note_Id) {
	n := note(nid)
	if dui.row(ui, {width = dui.grow(), gap = 14, align = .Center}) {
		if checkbox(n.done, .Page) do set_done(nid, !n.done)
		tf := edit_field(
			id("page-title", int(nid)),
			n.title,
			{size = 32, color = TEXT, w = .Bold, placeholder = "Untitled"},
		)
		if tf.changed do set_text(&n.title, tf.text)
		if tf.submitted do blur_field()
	}

	// Where it is: on Today or not, and its list.
	if dui.row(ui, {gap = 6, padding = {36, 14, 0, 18}, align = .Center}) {
		if !n.done && !is_subtask(nid) {
			on := on_today(n)
			if dui.row(
				ui,
				{
					height = dui.fixed(20),
					padding = {7, 0, 7, 0},
					gap = 4,
					align = .Center,
					radius = 5,
					fill = on ? with_alpha(ACCENT, 0.13) : SURFACE,
					clickable = true,
					cursor = .Pointer,
					role = .Button,
				},
			) {
				c := on ? ACCENT : dui.here(ui).hovered ? TEXT : MUTED
				icon(.Sun, 11, c, 2)
				txt(on ? "On Today" : "Put on Today", 11.5, c, .Semibold)
			}
			if dui.interact(ui, ui.last_id).clicked {
				if on do take_off_today(nid)
				else do put_on_today(nid)
			}
		}
		if !is_subtask(nid) {
			if _, l := board_of(nid); l != 0 {
				if list_pill(note(l).title, note(l).tint, true) do open_list_menu(nid, below(ui.last_id))
			} else {
				if dui.box(
					ui,
					{
						height = dui.fixed(20),
						padding = {7, 0, 7, 0},
						justify = .Center,
						radius = 5,
						fill = SURFACE,
						clickable = true,
						cursor = .Pointer,
						role = .Button,
					},
				) {
					txt("Move to list…", 11.5, dui.here(ui).hovered ? TEXT : MUTED)
				}
				if dui.interact(ui, ui.last_id).clicked do open_list_menu(nid, below(ui.last_id))
			}
		}
	}

	for s in children(nid, .Task) do subtask_row(s, 1)
	if add_row("Add subtask") do new_subtask(new_note(.Task, nid, ""), 1)

	heading("Notes", 30)
	bf := edit_field(id("page-body", int(nid)), n.body, page_look("Write anything"))
	if bf.link != "" do follow_link(bf.link)
	if bf.changed do set_text(&n.body, bf.text)

	heading("Log", 8)
	log_input(nid)
	dui.gap(ui, 16)
	if dui.column(ui, {width = dui.grow(), padding = {5, 0, 0, 16}}) do log_entries(nid)
}

// below is a point under what id was drawn as, for a menu to open at.
below :: proc(rid: Id) -> Vec2 {
	r := dui.interact(ui, rid).rect
	return {r.x, r.y + r.h + 4}
}

// heading is one of the page's own section titles, 20px.
@(private = "file")
heading :: proc(label: string, top: f32) {
	dui.gap(ui, top)
	txt(label, 20, TEXT, .Semibold, 1.65)
	dui.gap(ui, 8)
}

// note_doc is a note as a page: title, body and the notes inside it.
@(private = "file")
note_doc :: proc(nid: Note_Id) {
	n := note(nid)
	tf := edit_field(
		id("page-title", int(nid)),
		n.title,
		{size = 32, color = TEXT, w = .Bold, placeholder = "Untitled"},
	)
	if tf.changed do set_text(&n.title, tf.text)
	if tf.submitted do focus_field(id("page-body", int(nid)))
	dui.gap(ui, 18)
	bf := edit_field(
		id("page-body", int(nid)),
		n.body,
		page_look("Write anything. [[ links a note, - makes a list, # a heading"),
	)
	if bf.link != "" do follow_link(bf.link)
	if bf.changed do set_text(&n.body, bf.text)

	// The notes inside, a row each, and a way to make one.
	kids := children(nid, .Page)
	if len(kids) > 0 do heading("Inside", 30)
	else do dui.gap(ui, 18)
	for k in kids {
		kn := note(k)
		if dui.row(
			ui,
			{
				width = dui.grow(),
				height = dui.fixed(34),
				padding = {8, 0, 8, 0},
				gap = 10,
				align = .Center,
				radius = 7,
				hover = {fill = HOVER},
				clickable = true,
				cursor = .Pointer,
				role = .Link,
				label = untitled(kn.title),
				key = u64(k),
			},
		) {
			icon(len(children(k, .Page)) > 0 ? .Folder : .Note, 14, MUTED)
			txt(untitled(kn.title), 14, kn.title == "" ? FAINT : TEXT, lh = 1.45, width = dui.fit(0, 320))
			if ex := excerpt(kn.body); ex != "" do txt(ex, 13, FAINT, lh = 1.45, width = dui.grow())
		}
		if dui.interact(ui, ui.last_id).clicked do open_note(k)
		note_menu(k)
	}
	if add_row("New note inside") do new_page(nid)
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
rail :: proc(nid: Note_Id) {
	links := backlinks(nid)
	if len(links) == 0 do return
	if dui.row(ui, {width = dui.grow(), padding = {8, 0, 8, 8}}) {
		txt(upper("Linked from"), 11, FAINT, .Semibold, 1.45, width = dui.grow())
		txt(fmt.tprintf("%d", len(links)), 11, FAINT, .Semibold, 1.45)
	}
	for b, i in links do link_row(b, i)
}

@(private = "file")
link_row :: proc(b: Backlink, i: int) {
	title :=
		b.from != 0 ? note(b.from).title : fmt.tprintf("%s%s", day_label(b.day), b.day == db.today ? " · Today" : "")
	ic := Icon.Note_Lines
	if b.from == 0 do ic = .Sun
	else if note(b.from).kind == .Task do ic = .Check
	else if note(b.from).kind == .Board do ic = .Board
	if dui.row(
		ui,
		{
			width = dui.grow(),
			padding = {8, 7, 8, 7},
			gap = 9,
			radius = 7,
			hover = {fill = HOVER},
			clickable = true,
			cursor = .Pointer,
			role = .Link,
			label = untitled(title),
			key = u64(i),
		},
	) {
		if dui.box(ui, {padding = {0, 2, 0, 0}}) do icon(ic, 14, MUTED)
		if dui.column(ui, {width = dui.grow()}) {
			txt(untitled(title), 13, TEXT, .Medium, 1.45, width = dui.grow())
			txt(b.excerpt, 12, MUTED, lh = 1.45, width = dui.grow(), wrap = true)
		}
	}
	if dui.interact(ui, ui.last_id).clicked {
		if b.from == 0 {
			go_today()
			if b.day != db.today do app.day_open[b.day] = true
		} else {
			open_note(b.from)
		}
	}
	dui.gap(ui, 2)
}

// log_input is where a line goes onto a task's log: Enter adds it, dated
// today. It's the same as writing it under the task on Today.
@(private = "file")
log_input :: proc(nid: Note_Id) {
	fid := id("log-input", int(nid))
	if dui.box(ui, {width = dui.grow(), padding = {10, 8, 10, 8}, radius = 8, fill = SURFACE}) {
		f := edit_field(
			fid,
			app.log_text,
			{
				size = 13.5,
				color = TEXT,
				lh = 1.65,
				placeholder = "Write what happened, Enter adds it",
				place_color = MUTED,
			},
		)
		if f.changed do set_ui(&app.log_text, f.text)
		if f.submitted && len(app.log_text) > 0 {
			add_log(nid, app.log_text)
			set_ui(&app.log_text, "")
			edit_set(fid, "")
		}
	}
}

// log_entries lists a task's log, newest day first, each line under its day.
@(private = "file")
log_entries :: proc(nid: Note_Id) {
	last: Day = -1
	for li in logs_of(nid) {
		l := &db.logs[li]
		if l.day != last {
			if last != -1 do dui.gap(ui, 14)
			label := day_label(l.day)
			if l.day == db.today do label = fmt.tprintf("%s · today", label)
			txt(label, 12.5, MUTED, .Semibold, 1.55)
			dui.gap(ui, 3)
			last = l.day
		}
		fid := id("log-entry", li)
		f := edit_field(fid, l.text, {size = 14, color = with_alpha(TEXT, 0.85), lh = 1.55, rich = .Line})
		line_menu(li)
		log_edited(li, f)
		dui.gap(ui, 2)
	}
}
