package systemv2

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"

// A task or a note shown whole: a header with where it lives, the document
// (title, fields, body), and a rail with what links here and its files.

DOC_W :: 712
RAIL_W :: 280

page_screen :: proc(r: Rect) {
	nid := app.page
	if nid == 0 || note(nid).deleted {
		go_today()
		return
	}
	n := note(nid)
	take_files(nid)

	view := Rect{r.x, r.y + 58, r.width, r.height - 58}
	sid := id("main")
	off := scroll_begin(sid, view)
	avail := r.width - 148
	dw := clamp(avail - RAIL_W - 48, 420, DOC_W)
	x := r.x + 74
	y := view.y + 34 - off
	embed_owner = nid
	h: f32
	if n.kind == .Task do h = task_doc(nid, x, y, dw)
	else do h = note_doc(nid, x, y, dw)
	rh := rail(nid, x + dw + 48, y + 6)
	scroll_end(sid, max(h, rh + 6) + 34 + 80)

	page_header(nid, r)
	page_menu(nid)
}

embed_owner: Note_Id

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
	mid_text(x, cy, fit(n.title == "" ? "Untitled" : n.title, style(.Medium, 12.5, TEXT), r.x + r.width - 28 - 98 - x - 20), style(.Medium, 12.5, n.title == "" ? FAINT : TEXT), 1.45)

	ax := r.x + r.width - 28 - 98
	star := Rect{ax, cy - 15, 30, 30}
	if icon_button(id("page-star", int(nid)), star, .Star, 15, n.favorite ? AMBER : MUTED) {
		n.favorite = !n.favorite
		touch(n)
	}
	if icon_button(id("page-link", int(nid)), {ax + 34, cy - 15, 30, 30}, .Link, 15, MUTED) {
		clipboard_set(fmt.tprintf("[[%s]]", n.title))
		toast("Link copied, paste it in any note")
	}
	more := Rect{ax + 68, cy - 15, 30, 30}
	if icon_button(id("page-more", int(nid)), more, .More, 15, MUTED) do open_board_menu(.More, {more.x + 30 - 200, more.y + 36})
}

@(private = "file")
page_menu :: proc(nid: Note_Id) {
	if app.board_menu != .More do return
	n := note(nid)
	r := menu_begin(app.board_menu_at, 218, 12 + 2 * 31 + 1)
	if r == {} do return
	y := r.y + 6
	if n.kind == .Task {
		label := on_today(n) && !n.done ? "Take off Today" : "Put on Today"
		if menu_option(id("more-today"), r.x + 6, y, label, false, {}, .Sun) {
			if on_today(n) && !n.done do take_off_today(nid)
			else do put_on_today(nid)
			app.board_menu = .None
		}
	} else {
		if menu_option(id("more-child"), r.x + 6, y, "New note inside", false, {}, .Plus) {
			app.board_menu = .None
			new_page(nid)
		}
	}
	y += 31
	fill({r.x + 6, y, 206, 1}, LINE)
	y += 1
	if menu_option(id("more-delete"), r.x + 6, y, "Delete", false, {}, .Trash, hex(0xf0616d)) {
		app.board_menu = .None
		title := n.title
		delete_note(nid)
		toast(fmt.tprintf("Deleted “%s”", title == "" ? "Untitled" : title))
		go_back()
		if app.screen == .Page && app.page == nid do go_today()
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

	// Fields: Today, its list, its tags.
	y += 14
	at := x + 36
	tid := id("page-today", int(nid))
	if on_today(n) && !n.done {
		tw := today_pill_width()
		if clicked(tid, {at, y, tw, 20}) do take_off_today(nid)
		today_pill(at, y)
		at += tw + 6
	} else if !n.done {
		st := style(.Semibold, 11.5, ui.hot == tid ? ACCENT : FAINT)
		tw := 7 + 11 + 4 + measure("Today", st) + 7
		if clicked(tid, {at, y, tw, 20}) do put_on_today(nid)
		rrect({at, y, tw, 20}, 5, SURFACE)
		draw_icon(.Sun, at + 7, y + 4.5, 11, 11, st.color, 2)
		mid_text(at + 22, y + 10, "Today", st)
		at += tw + 6
	}
	if b, l := board_of(nid); l != 0 {
		lw := list_pill(at, y, note(l).title, note(l).tint)
		if clicked(id("page-list", int(nid)), {at, y, lw, 20}) do go_board(b)
		at += lw + 6
	}
	tags_value(nid, at, y, lh = PAGE_LH)
	y += 20 + 18

	// Subtasks, done ones with their day.
	subs := children(nid, .Task)
	for s in subs do y += subtask_row(s, x, y, w, 1, .Day)
	if len(subs) == 0 {
		h, add := add_row(id("page-add-sub", int(nid)), x, y, "Add subtask")
		if add do new_subtask(new_note(.Task, nid, ""), 1)
		y += h
	}

	y += heading(x, y, "Notes", 30)
	bf := field(id("page-body", int(nid)), x, y, w, n.body, page_style(), {placeholder = "Write anything", place_color = FAINT, multiline = true})
	if bf.link != "" do follow_link(bf.link)
	if bf.changed do set_text(&n.body, bf.text)
	y += max(bf.height, 15 * 1.65)

	y += heading(x, y, "Log", 8)
	y += log_input(nid, x, y, w, PAGE_LH)
	y += log_entries(nid, x + 5, y + 16, w - 5, -1, true) + 16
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

	prop_label(x, y, .Tag, "Tags")
	tags_value(nid, x + 108, y + 6, true, PAGE_LH)
	y += 32 + 2
	prop_label(x, y, .Calendar, "Created")
	mid_text(x + 108, y + 16, day_label(n.created), style(.Regular, 13, TEXT), 1.45)
	y += 32 + 2
	fst := style(.Regular, 13, FAINT)
	fid := id("add-field", int(nid))
	if clicked(fid, {x, y, 110, 30}) do toast("Fields come with boards for now: a task's list, status and tags")
	if ui.hot == fid do fst.color = MUTED
	draw_icon(.Plus, x, y + 8, 14, 14, fst.color)
	mid_text(x + 22, y + 15, "Add a field", fst, 1.45)
	y += 30 + 12

	bf := field(id("page-body", int(nid)), x, y, w, n.body, page_style(), {placeholder = "Write anything. [[ links a note, - makes a list, # a heading", place_color = FAINT, multiline = true})
	if bf.link != "" do follow_link(bf.link)
	if bf.changed do set_text(&n.body, bf.text)
	y += max(bf.height, 15 * 1.65)

	// The notes inside, two a row, and a card to make one.
	y += heading(x, y, "Inside this note", 30) + 4
	kids := children(nid, .Page)
	cw := (w - 8) / 2
	for i in 0 ..= len(kids) {
		cx := x + f32(i % 2) * (cw + 8)
		cy := y + f32(i / 2) * (58 + 8)
		if i < len(kids) {
			k := note(kids[i])
			if note_card(id("kid", int(kids[i])), cx, cy, cw, .Note_Lines, k.title == "" ? "Untitled" : k.title, excerpt(k.body)) do open_note(kids[i])
		} else {
			if note_card(id("kid-new", int(nid)), cx, cy, cw, .Plus, "New note inside", "notes nest as deep as you like") do new_page(nid)
		}
	}
	y += f32(len(kids) / 2 + 1) * (58 + 8) - 8
	return y - y0
}

// excerpt is a body's first line, its marks taken out.
excerpt :: proc(body: string) -> string {
	lo, hi := para_range(body, 0)
	s := strip_prefix(body[lo:hi])
	out, _ := strings.remove_all(s, "**", context.temp_allocator)
	out, _ = strings.remove_all(out, "[[", context.temp_allocator)
	out, _ = strings.remove_all(out, "]]", context.temp_allocator)
	out, _ = strings.remove_all(out, "`", context.temp_allocator)
	return out
}

@(private = "file")
note_card :: proc(cid: Id, x, y, w: f32, icon: Icon, title, sub: string) -> bool {
	r := Rect{x, y, w, 58}
	c := clicked(cid, r)
	rrect(r, 9, ui.hot == cid ? hex(0x1f2027) : CARD)
	draw_icon(icon, x + 12, y + 21.5, 15, 15, MUTED)
	tw := w - 37 - 12
	text(x + 37, y + 10, fit(title, style(.Regular, 13, TEXT), tw), style(.Regular, 13, TEXT), 1.45)
	if sub != "" do text(x + 37, y + 10 + 18.85, fit(sub, style(.Regular, 12, MUTED), tw), style(.Regular, 12, MUTED), 1.45)
	return c
}

// The rail: what links here, and the files.

@(private = "file")
rail :: proc(nid: Note_Id, x, y0: f32) -> f32 {
	y := y0
	links := backlinks(nid)
	y += rail_title(x, y, "Linked from", len(links))
	if len(links) == 0 {
		text(x + 8, y + 4, "Nothing links here yet", style(.Regular, 12, FAINT), 1.45)
		y += 26
	}
	for b, i in links {
		y += link_row(b, i, x, y) + 2
	}
	y += 22 - 2

	files := file_lines(note(nid))
	y += rail_title(x, y, "Files", len(files))
	for f, i in files do y += file_row(f, nid, i, x, y) + 2
	dst := style(.Regular, 13, FAINT)
	did := id("drop-file", int(nid))
	if clicked(did, {x, y, RAIL_W, 34}) do pick_files()
	if ui.hot == did {
		rrect({x, y, RAIL_W, 34}, 7, HOVER)
		dst.color = MUTED
	}
	draw_icon(.Attach, x + 8, y + 10, 14, 14, dst.color)
	mid_text(x + 29, y + 17, "Drop or pick any file", dst, 1.45)
	return y + 34 - y0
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
		case note(b.from).kind == .Task && app.screen != .Page:
			open_peek(b.from)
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

// A note's files are lines of "name|size · date|path".
File_Line :: struct {
	name, meta, path: string,
}

file_lines :: proc(n: ^Note) -> []File_Line {
	out := make([dynamic]File_Line, context.temp_allocator)
	for line in strings.split_lines(n.files, context.temp_allocator) {
		if line == "" do continue
		parts := strings.split(line, "|", context.temp_allocator)
		f := File_Line{name = parts[0]}
		if len(parts) > 1 do f.meta = parts[1]
		if len(parts) > 2 do f.path = parts[2]
		append(&out, f)
	}
	return out[:]
}

@(private = "file")
file_row :: proc(f: File_Line, nid: Note_Id, i: int, x, y: f32) -> f32 {
	r := Rect{x, y, RAIL_W, 44}
	fid := id2("file", int(nid), i)
	if clicked(fid, r) {
		if f.path != "" do open_path(f.path)
		else do toast(fmt.tprintf("%s isn't on this computer", f.name))
	}
	if ui.hot == fid do rrect(r, 7, HOVER)
	ib := Rect{x + 8, y + 7, 30, 30}
	rrect(ib, 7, SURFACE)
	icon := Icon.Note_Lines
	switch strings.to_lower(filepath.ext(f.name), context.temp_allocator) {
	case ".png", ".jpg", ".jpeg", ".gif", ".webp":
		icon = .Image
	case ".har", ".json":
		icon = .Graph
	case ".html", ".js", ".ts", ".odin", ".css":
		icon = .Code
	}
	draw_icon(icon, ib.x + 8, ib.y + 8, 14, 14, MUTED)
	th: f32 = 13 * 1.45 + 11.5 * 1.45
	ty := y + 22 - th / 2
	text(x + 48, ty, fit(f.name, style(.Medium, 13, TEXT), RAIL_W - 56), style(.Medium, 13, TEXT), 1.45)
	text(x + 48, ty + 13 * 1.45, fit(f.meta, style(.Regular, 11.5, MUTED), RAIL_W - 56), style(.Regular, 11.5, MUTED), 1.45)
	return 44
}

open_path :: proc(path: string) {
	url := strings.concatenate({"file://", path}, context.temp_allocator)
	open_url(url)
}

// take_files attaches files dropped on the window, or picked, to the page.
@(private = "file")
take_files :: proc(nid: Note_Id) {
	if len(plat.dropped) == 0 do return
	n := note(nid)
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, n.files)
	for p in plat.dropped {
		size: i64 = 0
		if fi, err := os.stat(p, context.temp_allocator); err == nil do size = fi.size
		if len(b.buf) > 0 do strings.write_byte(&b, '\n')
		fmt.sbprintf(&b, "%s|%s · %s|%s", filepath.base(p), human_size(size), day_short(db.today), p)
	}
	set_text(&n.files, strings.to_string(b))
	toast(len(plat.dropped) == 1 ? "File attached" : fmt.tprintf("%d files attached", len(plat.dropped)))
}

human_size :: proc(n: i64) -> string {
	switch {
	case n >= 1 << 20:
		return fmt.tprintf("%.1f MB", f64(n) / f64(1 << 20))
	case n >= 1 << 10:
		return fmt.tprintf("%d KB", n >> 10)
	}
	return fmt.tprintf("%d B", n)
}
