package systemv2

import "core:strings"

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
	app.list_frame = ui.frame
	set_ui(&app.list_query, "")
	focus_later(id("list-query"))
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
	ROW :: 31
	MAX_ROWS :: 10
	rows := min(len(shown), MAX_ROWS)
	w: f32 = 260
	h := 6 + 32 + 1 + 6 + f32(rows) * ROW + 6
	r := Rect{app.list_at.x, app.list_at.y, w, h}
	if r.y + h > plat.h - 8 do r.y = max(plat.h - 8 - h, TOP)
	if r.x + w > plat.w - 8 do r.x = plat.w - 8 - w
	if plat.pressed && ui.frame > app.list_frame {
		if contains(r, plat.mouse) do ed.claimed = true
		else {
			app.list_menu = 0
			return
		}
	}
	shadow(r, 10, {0, 12}, 32, 0, {0, 0, 0, 115})
	rrect(r, 10, CARD)
	stroke(r, 10, 1, LINE)
	block(r)

	fid := id("list-query")
	f := field(fid, r.x + 12, r.y + 6 + 8, w - 24, app.list_query, plain(style(.Regular, 13, TEXT), 1.2), {placeholder = "Move to list…", place_color = FAINT})
	if f.changed do set_ui(&app.list_query, f.text)
	if f.cancelled {
		app.list_menu = 0
		return
	}
	if f.submitted && len(shown) > 0 {
		move_to_list(nid, shown[0].list)
		app.list_menu = 0
		return
	}
	fill({r.x, r.y + 6 + 32, w, 1}, LINE)
	y := r.y + 6 + 32 + 1 + 6
	for c, i in shown {
		if i >= MAX_ROWS do break
		if pick_row(id("list-pick", int(c.list)), r.x + 6, y, w - 12, note(c.list).title, note(c.board).title, cur == c.list, TINTS[note(c.list).tint]) {
			move_to_list(nid, c.list)
			app.list_menu = 0
			return
		}
		y += ROW
	}
}

@(private = "file")
pick_row :: proc(rid: Id, x, y, w: f32, label, board: string, checked: bool, swatch: Color) -> bool {
	r := Rect{x, y, w, 31}
	c := clicked(rid, r)
	if ui.hot == rid do rrect(r, 7, MENU_HOVER)
	cy := y + 15.5
	rrect({x + 11.5, cy - 3.5, 7, 7}, 2, swatch)
	right := x + w - 8 - (checked ? 22 : 0)
	bst := style(.Regular, 12, FAINT)
	bw := board == "" ? 0 : min(measure(board, bst), 90)
	if board != "" do mid_text(right - bw, cy, fit(board, bst, 90), bst)
	lst := style(.Regular, 13, TEXT)
	mid_text(x + 31, cy, fit(label == "" ? "Untitled" : label, lst, right - bw - 10 - (x + 31)), lst, 1.45)
	if checked do draw_icon(.Check, x + w - 8 - 14, cy - 7, 14, 14, ACCENT, 2.5)
	return c
}
