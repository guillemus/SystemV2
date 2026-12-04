package systemv2

import "core:strings"
import "libs:dui"

// move_to_list files a task at the end of list l, or with 0 takes it off
// any list.
move_to_list :: proc(nid, l: Note_Id) {
	if l == 0 {
		note(nid).parent = 0
		touch(note(nid))
		return
	}
	move_card(nid, l, 1 << 30)
}

// The list menu files a task in a list: every board's lists, filtered by
// what's typed.

open_list_menu :: proc(nid: Note_Id, at: Vec2) {
	if app.list_menu == nid {
		app.list_menu = 0
		return
	}
	app.list_menu = nid
	app.list_at = at
	set_ui(&app.list_query, "")
	focus_field(id("list-query"))
}

@(private = "file")
List_Choice :: struct {
	list, board: Note_Id,
}

list_menu :: proc() {
	nid := app.list_menu
	if nid == 0 do return
	if note(nid).deleted {
		app.list_menu = 0
		return
	}
	_, cur := board_of(nid)
	q := strings.to_lower(strings.trim_space(app.list_query), context.temp_allocator)
	shown := make([dynamic]List_Choice, context.temp_allocator)
	for b in of_kind(.Board) {
		bname := strings.to_lower(note(b).title, context.temp_allocator)
		for l in children(b, .List) {
			name := strings.to_lower(note(l).title, context.temp_allocator)
			if q != "" && !strings.contains(name, q) && !strings.contains(bname, q) do continue
			append(&shown, List_Choice{l, b})
		}
	}
	panel := dui.Box {
		width = dui.fixed(260),
		padding = {6, 6, 6, 6},
		radius = 10,
		fill = CARD,
		border = LINE,
		border_width = 1,
		shadow = {color = {0, 0, 0, 115}, offset = {0, 12}, blur = 32},
		role = .Dialog,
		label = "Move to list",
	}
	lid := id("list-menu")
	if dui.layer_dismissed(ui, lid) {
		app.list_menu = 0
		return
	}
	dui.layer_begin(
		ui,
		lid,
		{
			anchor = {mode = .Point, rect = {app.list_at.x, app.list_at.y, 0, 0}, placement = .Flip_Shift},
			dismissable = true,
			box = panel,
		},
	)
	defer dui.layer_end(ui)
	{
		if dui.box(ui, {width = dui.grow(), padding = {6, 8, 6, 8}}) {
			fid := id("list-query")
			f := edit_field(fid, app.list_query, {size = 13, color = TEXT, placeholder = "Move to list…"})
			if f.changed do set_ui(&app.list_query, f.text)
			if f.submitted && len(shown) > 0 {
				move_to_list(nid, shown[0].list)
				app.list_menu = 0
			}
			if f.cancelled do app.list_menu = 0
		}
		dui.leaf(ui, {width = dui.grow(), height = dui.fixed(1), fill = LINE})
		dui.gap(ui, 6)
		for c, i in shown {
			if i >= 10 do break
			if pick_row(
				note(c.list).title,
				note(c.board).title,
				cur == c.list,
				TINTS[note(c.list).tint],
				u64(c.list),
			) {
				move_to_list(nid, c.list)
				app.list_menu = 0
			}
		}
	}
}

@(private = "file")
pick_row :: proc(label, board: string, checked: bool, swatch: Color, key: u64) -> bool {
	if dui.row(
		ui,
		{
			width = dui.grow(),
			height = dui.fixed(31),
			padding = {11, 0, 8, 0},
			gap = 12,
			align = .Center,
			radius = 7,
			hover = {fill = MENU_HOVER},
			clickable = true,
			cursor = .Pointer,
			role = .Menu_Item,
			label = label,
			key = key,
		},
	) {
		dui.leaf(ui, {width = dui.fixed(7), height = dui.fixed(7), radius = 2, fill = swatch})
		txt(untitled(label), 13, TEXT, lh = 1.45, width = dui.grow())
		if board != "" do txt(board, 12, FAINT, width = dui.fit(0, 90))
		if checked do icon(.Check, 14, ACCENT, 2.5)
	}
	return dui.interact(ui, ui.last_id).clicked
}
