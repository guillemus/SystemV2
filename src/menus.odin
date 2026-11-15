package systemv2

import "core:strings"

// Menus open over everything, at the end of the frame: the tag menu picks a
// note's tags, or makes a new one from what's typed.

open_tag_menu :: proc(nid: Note_Id, at: Vec2) {
	if app.tag_menu == nid {
		app.tag_menu = 0
		return
	}
	app.tag_menu = nid
	app.tag_at = at
	app.tag_frame = ui.frame
	set_ui(&app.tag_query, "")
	focus_later(id("tag-query"))
}

tag_menu :: proc() {
	nid := app.tag_menu
	if nid == 0 do return
	n := note(nid)
	q := strings.to_lower(strings.trim_space(app.tag_query), context.temp_allocator)
	shown := make([dynamic]int, context.temp_allocator)
	exact := false
	for t, i in db.tags {
		name := strings.to_lower(t.name, context.temp_allocator)
		if q != "" && !strings.contains(name, q) do continue
		if name == q do exact = true
		append(&shown, i)
	}
	w: f32 = 230
	h := 6 + 32 + 1 + 6 + f32(len(shown)) * 30 + 6
	if q != "" && !exact do h += 30
	r := Rect{app.tag_at.x, app.tag_at.y, w, h}
	if r.y + h > plat.h - 8 do r.y = max(plat.h - 8 - h, TOP)
	if r.x + w > plat.w - 8 do r.x = plat.w - 8 - w
	if plat.pressed && ui.frame > app.tag_frame {
		if contains(r, plat.mouse) do ed.claimed = true
		else {
			app.tag_menu = 0
			return
		}
	}
	shadow(r, 10, {0, 12}, 32, 0, {0, 0, 0, 115})
	rrect(r, 10, CARD)
	stroke(r, 10, 1, LINE)
	block(r)

	fid := id("tag-query")
	f := field(fid, r.x + 12, r.y + 6 + 8, w - 24, app.tag_query, plain(style(.Regular, 13, TEXT), 1.2), {placeholder = "Find or make a tag", place_color = FAINT})
	if f.changed do set_ui(&app.tag_query, f.text)
	if f.cancelled {
		app.tag_menu = 0
		return
	}
	fill({r.x, r.y + 6 + 32, w, 1}, LINE)
	y := r.y + 6 + 32 + 1 + 6
	if f.submitted && q != "" {
		if len(shown) > 0 && exact {
			for i in shown do if strings.to_lower(db.tags[i].name, context.temp_allocator) == q do toggle_tag(nid, i)
		} else if len(shown) > 0 {
			toggle_tag(nid, shown[0])
		} else {
			make_tag(nid, strings.trim_space(app.tag_query))
		}
		set_ui(&app.tag_query, "")
		edit_set(fid, "")
		return
	}
	for i in shown {
		row := Rect{r.x + 6, y, w - 12, 30}
		rid := id("tag-row", i)
		if clicked(rid, row) do toggle_tag(nid, i)
		if ui.hot == rid do rrect(row, 6, MENU_HOVER)
		tag(row.x + 8, y + 5, db.tags[i].name, db.tags[i].tint)
		if has_tag(n.tags, i) do draw_icon(.Check, row.x + row.width - 24, y + 8, 14, 14, TEXT, 2)
		y += 30
	}
	if q != "" && !exact {
		row := Rect{r.x + 6, y, w - 12, 30}
		rid := id("tag-make")
		if clicked(rid, row) {
			make_tag(nid, strings.trim_space(app.tag_query))
			set_ui(&app.tag_query, "")
			edit_set(fid, "")
		}
		if ui.hot == rid do rrect(row, 6, MENU_HOVER)
		draw_icon(.Plus, row.x + 8, y + 8, 14, 14, MUTED, 2)
		mid_text(row.x + 30, y + 15, strings.concatenate({"Make “", strings.trim_space(app.tag_query), "”"}, context.temp_allocator), style(.Regular, 13, MUTED))
	}
}

toggle_tag :: proc(nid: Note_Id, t: int) {
	n := note(nid)
	tags_toggle(&n.tags, t)
	touch(n)
}

make_tag :: proc(nid: Note_Id, name: string) {
	if name == "" || len(db.tags) >= 64 do return
	append(&db.tags, Tag{strings.clone(name), Tint(len(db.tags) % 5)})
	toggle_tag(nid, len(db.tags) - 1)
}
