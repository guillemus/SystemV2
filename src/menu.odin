package systemv2

// The right-click menu: what can be done to the note (or Today's line) under
// the mouse. It's drawn over everything, and while it's open a press
// anywhere else only closes it.

Menu :: struct {
	nid:   Note_Id,
	line:  int, // a line of a day, when nid is 0
	at:    Vec2,
	frame: u64,
	open:  bool,
}

@(private = "file")
Act :: enum u8 {
	Open,
	New_Inside,
	Add_Card,
	Rename,
	Today,
	Done,
	Move,
	Delete,
}

@(private = "file")
Item :: struct {
	act:   Act,
	label: string,
	icon:  Icon,
}

// right_click offers r's note (or line li of a day) to the right button.
// What's drawn last under the mouse is on top, so the last offer this frame
// gets the menu, even over the checkbox or field inside it.
right_click :: proc(wid: Id, r: Rect, nid: Note_Id, line := -1) {
	if !plat.rpressed || !contains(r, plat.mouse) do return
	if batch.clip != {} && !contains(batch.clip, plat.mouse) do return
	offer = {nid = nid, line = line, at = plat.mouse, frame = ui.frame, open = true}
}

@(private = "file")
offer: Menu

@(private = "file")
menu_items :: proc() -> []Item {
	out := make([dynamic]Item, context.temp_allocator)
	if app.menu.nid == 0 {
		append(&out, Item{.Delete, "Delete line", .Trash})
		return out[:]
	}
	n := note(app.menu.nid)
	switch n.kind {
	case .Page:
		append(&out, Item{.Open, "Open", .Expand})
		append(&out, Item{.New_Inside, "New note inside", .Plus})
		append(&out, Item{.Rename, "Rename", .Note})
	case .Board:
		append(&out, Item{.Open, "Open", .Expand})
		append(&out, Item{.Rename, "Rename", .Note})
	case .List:
		append(&out, Item{.Add_Card, "Add a card", .Plus})
		append(&out, Item{.Rename, "Rename", .Note})
	case .Task:
		append(&out, Item{.Open, "Open", .Expand})
		append(&out, Item{.Done, n.done ? "Mark not done" : "Mark done", .Check})
		if !is_subtask(app.menu.nid) {
			append(&out, Item{.Today, on_today(n) && !n.done ? "Take off Today" : "Put on Today", .Sun})
			append(&out, Item{.Move, "Move to list…", .Board})
		}
	}
	append(&out, Item{.Delete, n.kind == .List ? "Delete list" : "Delete", .Trash})
	return out[:]
}

context_menu :: proc() {
	if offer.open && offer.frame == ui.frame && !app.search && app.list_menu == 0 {
		app.menu = offer
		blur()
	}
	offer = {}
	m := &app.menu
	if !m.open do return
	if m.nid != 0 && note(m.nid).deleted {
		m^ = {}
		return
	}
	items := menu_items()
	ROW :: 30
	w: f32 = 210
	h := 6 + f32(len(items)) * ROW + 6
	r := Rect{m.at.x, m.at.y, w, h}
	if r.x + w > plat.w - 8 do r.x = plat.w - 8 - w
	if r.y + h > plat.h - 8 do r.y = max(plat.h - 8 - h, 8)

	// A press outside closes it, and goes no further.
	scrim := Rect{0, 0, plat.w, plat.h}
	sid := id("menu-scrim")
	hover(sid, scrim)
	if (plat.pressed || plat.rpressed) && ui.frame > m.frame && !contains(r, plat.mouse) {
		ed.claimed = true
		m^ = {}
		return
	}
	if key(.Escape) {
		m^ = {}
		return
	}

	shadow(r, 10, {0, 12}, 32, 0, {0, 0, 0, 120})
	rrect(r, 10, CARD)
	stroke(r, 10, 1, LINE)
	block(r)
	if plat.pressed && contains(r, plat.mouse) do ed.claimed = true
	y := r.y + 6
	for it, i in items {
		row := Rect{r.x + 5, y, w - 10, ROW}
		rid := id("menu-item", i)
		danger := it.act == .Delete
		color := danger ? TINTS[.Red] : TEXT
		if clicked(rid, row) {
			act(it.act)
			return
		}
		if ui.hot == rid do rrect(row, 6, MENU_HOVER)
		draw_icon(it.icon, row.x + 9, y + 8, 14, 14, danger ? color : MUTED)
		mid_text(row.x + 32, y + ROW / 2, it.label, style(.Regular, 13, color), 1.45)
		y += ROW
	}
}

@(private = "file")
act :: proc(a: Act) {
	m := app.menu
	app.menu = {}
	nid := m.nid
	if nid == 0 {
		if m.line >= 0 && m.line < len(db.logs) {
			db.logs[m.line].deleted = true
			touch()
		}
		return
	}
	n := note(nid)
	switch a {
	case .Open:
		open_note(nid)
	case .New_Inside:
		new_page(nid)
	case .Add_Card:
		if app.screen != .Board || app.board != n.parent do go_board(n.parent)
		start_adding(nid)
	case .Rename:
		rename(nid)
	case .Today:
		if on_today(n) && !n.done do take_off_today(nid)
		else do put_on_today(nid)
	case .Done:
		set_done(nid, !n.done)
	case .Move:
		open_list_menu(nid, m.at)
	case .Delete:
		remove(nid)
	}
}

// rename edits a name where it shows: a list's in its column's head, a
// board's or a note's in the sidebar.
rename :: proc(nid: Note_Id) {
	n := note(nid)
	if n.kind == .List {
		focus_later(id("list-name", int(nid)), true)
		return
	}
	for p := n.parent; p != 0; p = note(p).parent do unshut(p)
	app.renaming = nid
	focus_later(id("rename", int(nid)), true)
}

// rename_field is the sidebar row's name while it's being renamed.
rename_field :: proc(nid: Note_Id, x, cy, w: f32) {
	n := note(nid)
	fid := id("rename", int(nid))
	st := style(.Regular, 13, TEXT)
	rrect({x - 4, cy - 11, w + 8, 22}, 5, SURFACE)
	stroke({x - 4, cy - 11, w + 8, 22}, 5, 1, with_alpha(ACCENT, 0.6))
	f := field(fid, x, cy - 13 * 1.45 / 2, w, n.title, plain(st, 1.45, false), {placeholder = "Untitled"})
	if f.changed do set_text(&n.title, f.text)
	if f.submitted || f.cancelled do blur()
	if !f.focused && ed.id != fid do app.renaming = 0
}
