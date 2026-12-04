package systemv2

import "libs:dui"

// The right-click menu: what can be done to the note (or Today's line) just
// drawn. dui opens it on a right-click, or Shift-F10 and the menu key.

note_menu :: proc(nid: Note_Id, loc := #caller_location) {
	if dui.context_menu(ui, {key = u64(nid)}, loc) {
		note_menu_items(nid)
	}
}

// note_menu_items are the items for nid, in any menu.
note_menu_items :: proc(nid: Note_Id) {
	n := note(nid)
	if n.deleted do return
	switch n.kind {
	case .Page:
		if dui.menu_item(ui, "Open", {icon_svg = icon_svg(.Expand)}) do open_note(nid)
		if dui.menu_item(ui, "New note inside", {icon_svg = icon_svg(.Plus)}) do new_page(nid)
		if dui.menu_item(ui, "Rename", {icon_svg = icon_svg(.Note)}) do rename(nid)
	case .Board:
		if dui.menu_item(ui, "Open", {icon_svg = icon_svg(.Expand)}) do open_note(nid)
		if dui.menu_item(ui, "Rename", {icon_svg = icon_svg(.Note)}) do rename(nid)
	case .List:
		if dui.menu_item(ui, "Add a card", {icon_svg = icon_svg(.Plus)}) {
			if app.screen != .Board || app.board != n.parent do go_board(n.parent)
			start_adding(nid)
		}
		if dui.menu_item(ui, "Rename", {icon_svg = icon_svg(.Note)}) do rename(nid)
	case .Task:
		if dui.menu_item(ui, "Open", {icon_svg = icon_svg(.Expand)}) do open_note(nid)
		if dui.menu_item(ui, n.done ? "Mark not done" : "Mark done", {icon_svg = icon_svg(.Check)}) do set_done(nid, !n.done)
		if !is_subtask(nid) {
			if dui.menu_item(
				ui,
				on_today(n) && !n.done ? "Take off Today" : "Put on Today",
				{icon_svg = icon_svg(.Sun)},
			) {
				if on_today(n) && !n.done do take_off_today(nid)
				else do put_on_today(nid)
			}
			if dui.menu_item(ui, "Move to list…", {icon_svg = icon_svg(.Board)}) do open_list_menu(nid, dui.pointer_pos(ui))
		}
	}
	dui.menu_separator(ui)
	if dui.menu_item(ui, n.kind == .List ? "Delete list" : "Delete", {icon_svg = icon_svg(.Trash), danger = true}) do remove(nid)
}

// line_menu is the menu for a line of a day.
line_menu :: proc(li: int, loc := #caller_location) {
	if dui.context_menu(ui, {key = u64(li) + 1 << 40}, loc) {
		if dui.menu_item(ui, "Delete line", {icon_svg = icon_svg(.Trash), danger = true}) {
			if li >= 0 && li < len(db.logs) {
				db.logs[li].deleted = true
				touch()
			}
		}
	}
}

// rename edits a name where it shows: a list's in its column's head, a
// board's or a note's in the sidebar.
rename :: proc(nid: Note_Id) {
	n := note(nid)
	if n.kind == .List {
		focus_field(id("list-name", int(nid)), all = true)
		return
	}
	for p := n.parent; p != 0; p = note(p).parent do unshut(p)
	app.renaming = nid
	focus_field(id("rename", int(nid)), all = true)
}

// rename_field is the sidebar row's name while it's being renamed.
rename_field :: proc(nid: Note_Id) {
	n := note(nid)
	fid := id("rename", int(nid))
	if dui.box(
		ui,
		{
			width = dui.grow(),
			padding = {4, 1, 4, 1},
			radius = 5,
			fill = SURFACE,
			border = with_alpha(ACCENT, 0.6),
			border_width = 1,
		},
	) {
		f := edit_field(fid, n.title, {size = 13, color = TEXT, lh = 1.45, placeholder = "Untitled"})
		if f.changed do set_text(&n.title, f.text)
		if f.submitted do blur_field()
		if !focused(fid) do app.renaming = 0
	}
}
