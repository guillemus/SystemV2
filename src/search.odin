package systemv2

import "app:db"
import "core:fmt"
import "core:slice"
import "core:strings"
import "libs:dui"

// Search, ⌘K from anywhere: cards, comments and file names on every board.
// With nothing typed it offers the cards opened last and the boards. Enter
// opens what's picked.

Hit_Kind :: enum u8 {
	Card,
	Comment,
	File,
	Board,
}

Hit :: struct {
	kind:  Hit_Kind,
	card:  Card_Id,
	board: Board_Id,
	icon:  Icon,
	title: string,
	path:  string,
	label: Label_Id, // shown at the end of a card's row
}

@(private = "file")
Group :: struct {
	name:  string,
	count: int,
}

@(private = "file")
Found :: struct {
	hits:   [dynamic]Hit,
	groups: [dynamic]Group,
}

@(private = "file")
found: Found

open_search :: proc() {
	app.search = true
	app.search_at = 0
	focus_field(id("search-query"), all = true)
}

close_search :: proc() {
	app.search = false
	if focused(id("search-query")) do blur_field()
}

search_palette :: proc() {
	t := dui.tween(ui, f32(app.search ? 1 : 0), {duration = 0.12})
	if t <= 0.001 && !app.search do return

	find(strings.trim_space(app.query))
	n := len(found.hits)
	if n > 0 do app.search_at = clamp(app.search_at, 0, n - 1)
	if app.search && n > 0 {
		if dui.key_pressed(ui, .Down) || dui.key_pressed(ui, .N, {.Ctrl}) do app.search_at = (app.search_at + 1) % n
		if dui.key_pressed(ui, .Up) || dui.key_pressed(ui, .P, {.Ctrl}) do app.search_at = (app.search_at + n - 1) % n
	}

	scrim := dui.Box {
		width     = dui.grow(),
		height    = dui.grow(),
		fill      = {0, 0, 0, u8(153 * t)},
		align     = .Center,
		padding   = {0, 96, 0, SECTION},
		clickable = app.search,
		label     = "Close search",
	}
	dui.layer_begin(
		ui,
		id("search"),
		{anchor = {mode = .Fill}, modal = app.search, closing = !app.search, box = scrim},
	)
	defer dui.layer_end(ui)
	if dui.interact(ui, id("search")).clicked do close_search()
	panel := dui.Box {
		width         = dui.fixed(680),
		radius        = 14,
		fill          = POPOVER,
		border        = BORDER,
		border_width  = 1,
		shadow        = SHEET_SHADOW,
		clip          = true,
		translate     = {0, -(1 - t) * 6},
		opacity       = t,
		block_pointer = true,
		role          = .Dialog,
		label         = "Search",
	}
	if dui.column(ui, panel) {
		if dui.row(
			ui,
			{
				width = dui.grow(),
				height = dui.fixed(54),
				padding = {INSET, 0, RELATED, 0},
				gap = RELATED,
				align = .Center,
				border = BORDER,
				border_width = 1,
				border_sides = {0, 0, 0, 1},
			},
		) {
			icon(.Search, 15, MUTED)
			f := edit_field(
				id("search-query"),
				app.query,
				{size = 17, color = FG, placeholder = "Search cards, comments and files"},
			)
			if f.changed {
				set_ui(&app.query, f.text)
				app.search_at = 0
			}
			if f.cancelled do close_search()
			else if f.submitted && n > 0 do open_hit(found.hits[app.search_at])
			if icon_button(.X, 28, "Close").clicked do close_search()
		}
		if n == 0 {
			if dui.box(ui, {width = dui.grow(), height = dui.fixed(112), align = .Center, justify = .Center}) {
				msg :=
					app.query == "" ? "Nothing here yet" : fmt.tprintf("Nothing matches “%s”", strings.trim_space(app.query))
				txt(msg, 15, FG, .Medium)
			}
			return
		}
		if dui.scroll(
			ui,
			{width = dui.grow(), height = dui.fit(0, ui.size.y - 260), padding = {TIGHT, 0, TIGHT, TIGHT}},
		) {
			at := 0
			for g in found.groups {
				section_label(g.name)
				for _ in 0 ..< g.count {
					hit_row(found.hits[at], at)
					at += 1
				}
			}
		}
	}
}

@(private = "file")
hit_row :: proc(h: Hit, at: int) {
	active := at == app.search_at
	if dui.row(
		ui,
		{
			width = dui.grow(),
			padding = dui.all(TIGHT),
			gap = RELATED,
			align = .Center,
			radius = 8,
			fill = active ? ACCENT : {},
			clickable = true,
			cursor = .Pointer,
			role = .Option,
			label = h.title,
			key = u64(at),
		},
	) {
		icon(h.icon, 14, MUTED)
		if dui.column(ui, {width = dui.grow(), gap = FUSED}) {
			txt(h.title, 13.5, FG, .Medium, width = dui.grow())
			txt(h.path, 12, MUTED, width = dui.grow())
		}
		if h.label != 0 do label_chip(label(h.label).name, label(h.label).tint)
	}
	res := dui.interact(ui, ui.last_id)
	if res.hovered && dui.pointer_moved(ui) do app.search_at = at
	if res.clicked do open_hit(h)
}

@(private = "file")
open_hit :: proc(h: Hit) {
	close_search()
	if h.kind == .Board do go_board(h.board)
	else do open_card(h.card)
}

// Finding.

@(private = "file")
group :: proc(name: string) {
	append(&found.groups, Group{name, 0})
}

@(private = "file")
add :: proc(h: Hit) {
	append(&found.hits, h)
	found.groups[len(found.groups) - 1].count += 1
}

@(private = "file")
card_hit :: proc(c: Card_Id) -> Hit {
	ls := card_labels(c)
	return {
		kind = .Card,
		card = c,
		icon = .Board,
		title = untitled(card(c).title),
		path = card_path(c),
		label = len(ls) > 0 ? ls[0] : 0,
	}
}

@(private = "file")
find :: proc(q: string) {
	clear(&found.hits)
	clear(&found.groups)

	if q == "" {
		recent := make([dynamic]db.Card_Text, context.temp_allocator)
		for c in texts().cards do if c.opened != 0 && !c.archived do append(&recent, c)
		slice.sort_by(recent[:], proc(a, b: db.Card_Text) -> bool {return a.opened > b.opened})
		if len(recent) > 0 {
			group("Recent")
			for c in recent[:min(len(recent), 3)] do add(card_hit(c.id))
		}
		bs := boards_live()
		if len(bs) > 0 {
			group("Boards")
			for b in bs do add({kind = .Board, board = b, icon = .Board, title = untitled(board(b).title), path = "Board"})
		}
		return
	}

	// Cards whose title holds q come before those where only the
	// description does.
	cards := make([dynamic]Card_Id, context.temp_allocator)
	for pass in 0 ..< 2 {
		for c in texts().cards {
			if c.archived do continue
			in_title := index_fold(c.title, q) >= 0
			if (pass == 0 && in_title) || (pass == 1 && !in_title && index_fold(c.body, q) >= 0) do append(&cards, c.id)
		}
	}
	if len(cards) > 0 {
		group("Cards")
		for c in cards[:min(len(cards), 8)] do add(card_hit(c))
	}

	comments := make([dynamic]db.Comment_Text, context.temp_allocator)
	for e in texts().comments do if !e.archived && index_fold(e.text, q) >= 0 do append(&comments, e)
	slice.sort_by(comments[:], proc(a, b: db.Comment_Text) -> bool {return a.at > b.at})
	if len(comments) > 0 {
		group("Comments")
		for ev in comments[:min(len(comments), 5)] {
			add(
				{
					kind = .Comment,
					card = ev.card,
					icon = .Comment,
					title = fmt.tprintf("“%s”", ev.text),
					path = fmt.tprintf("On %s · %s", untitled(card(ev.card).title), ago(ev.at)),
				},
			)
		}
	}

	files := make([dynamic]db.File_Text, context.temp_allocator)
	for f in texts().files do if !f.archived && index_fold(f.name, q) >= 0 do append(&files, f)
	if len(files) > 0 {
		group("Attachments")
		for f in files[:min(len(files), 5)] {
			add(
				{
					kind = .File,
					card = f.card,
					icon = file_icon(f.kind),
					title = f.name,
					path = fmt.tprintf("%s on %s", file_kind_name(f.kind), untitled(card(f.card).title)),
				},
			)
		}
	}
}
