package systemv2

import "core:fmt"
import "libs:dui"

// A board: its lists of cards side by side, nothing else on screen. Cards
// drag between lists, lists drag by their header, and a card opens over the
// board when clicked. Click between two cards to add one there.

LIST_W :: 280
LIST_GAP :: RELATED

// What a dragged card or list leans by, in radians: about 4°, as Trello does.
TILT :: 0.07

board_screen :: proc() {
	b := app.board
	if board_gone(b) {
		go_boards()
		return
	}
	top_bar(untitled(board(b).title))
	if d, _, ok := dui.drag_missed(ui, Card_Drag); ok && drop_at.list != 0 {
		pick_drag_drop(d.card, drop_at.list, drop_at.index)
	}
	drop_at = {}
	lists := lists_of(b)
	if double_clicked_board() do start_list(lists_before(lists, dui.pointer_pos(ui).x))
	at := app.adding_list ? min(app.list_at, len(lists)) : -1
	submit := false
	max_h := ui.size.y - TOP - RELATED - INSET
	if dui.scroll(
		ui,
		{
			dir = .Row,
			width = dui.grow(),
			height = dui.grow(),
			padding = {INSET, RELATED, INSET, INSET},
			gap = LIST_GAP,
			align = .Start,
			key = u64(b),
		},
		horizontal = true,
	) {
		res: dui.Reorder
		if dui.reorder(ui, &res, {dir = .Row, gap = LIST_GAP, align = .Start}, {threshold = 6, free = true}) {
			// A composer opening or moving pushes the lists aside more slowly than a drag does.
			slide := app.adding_list ? PART : SLIDE
			for l, i in lists {
				if i == at && list_composer() do submit = true
				if dui.reorder_item(ui, i, {width = dui.fixed(LIST_W), key = u64(l), transition = slide}) {
					list_column(l, max_h)
				}
				list_items[l] = ui.last_id
			}
			if at == len(lists) && list_composer() do submit = true
		}
		board_nodes[1] = ui.last_id
		if res.dragging >= 0 && !ui.drag.dropped do list_ghost(lists[res.dragging])
		if res.moved && res.from >= 0 && res.from < len(lists) do move_list(lists[res.from], res.to)
		if !app.adding_list do add_list_button(len(lists))
	}
	board_nodes[0] = ui.last_id
	card_ghost()
	pick_hint()
	move_notice()
	// Last, as adding a list changes `lists`.
	if submit {
		added := new_list(b, app.draft, app.list_at)
		start_card(added)
		reveal_list = added
		reveal_frames = 2
	}
}

// A new list scrolls into view, once it has been laid out.
@(private = "file")
reveal_list: List_Id
@(private = "file")
reveal_frames: int

hovered_card :: proc() -> Card_Id {
	if app.screen != .Board do return 0

	for l in lists_of(app.board) {
		for c in cards_of(l) {
			tile := card_ids[c] or_continue
			if dui.interact(ui, tile).hovered do return c
		}
	}
	return 0
}

hovered_list :: proc() -> List_Id {
	if app.screen != .Board do return 0

	pointer := dui.pointer_pos(ui)
	for l in lists_of(app.board) {
		column := list_ids[l] or_continue
		rect := dui.interact(ui, column).rect
		inside_x := pointer.x >= rect.x && pointer.x < rect.x + rect.w
		inside_y := pointer.y >= rect.y && pointer.y < rect.y + rect.h
		if inside_x && inside_y do return l
	}
	return 0
}

// Whether card c is being dragged, alone or as part of the selection.
@(private = "file")
dragged_along :: proc(c, dragged: Card_Id) -> bool {
	return c == dragged || (picked(dragged) && picked(c))
}

// The board's scroll area and its row of lists, as last drawn: what's under
// the pointer when it's on neither a list nor anything else.
@(private = "file")
board_nodes: [2]Id

@(private = "file")
double_clicked_board :: proc() -> bool {
	if !ui.pointer.pressed[.Left] || ui.pointer.clicks != 2 do return false
	return ui.hot != 0 && (ui.hot == board_nodes[0] || ui.hot == board_nodes[1])
}

@(private = "file")
lists_before :: proc(lists: []List_Id, x: f32) -> (n: int) {
	for l in lists {
		r := dui.interact(ui, list_ids[l]).rect
		if x > r.x + r.w / 2 do n += 1
	}
	return
}

// Cards.

Card_Drag :: struct {
	card: Card_Id,
}

// Where each card and list was drawn last frame, to find where a dragged
// card lands.
@(private = "file")
card_ids: map[Card_Id]Id

@(private = "file")
list_ids: map[List_Id]Id

// Each list's draggable item, which is what the pointer hits on a list's header.
@(private = "file")
list_items: map[List_Id]Id

// Where the dragged card lands if let go now.
@(private = "file")
drop_at: struct {
	list:  List_Id,
	index: int,
}

// The gap last under the pointer, where the plus button sits.
@(private = "file")
Gap :: struct {
	list:  List_Id,
	index: int,
	id:    Id,
}

@(private = "file")
gap_at: Gap

// Acted on once its list is drawn, so the composer never moves halfway through one.
@(private = "file")
gap_clicked: Gap

// It waits a moment, so crossing the list does not flash lines.
@(private = "file")
gap_timing :: proc(on: bool) -> dui.Timing {
	return on ? {duration = 0.06, delay = 0.03} : {duration = 0.04}
}

// The button as last drawn: the gap counts as hovered while the pointer is on it.
@(private = "file")
plus_id: Id

// card_gap is the space before the index-th card. Hovering it offers a new card there.
@(private = "file")
card_gap :: proc(l: List_Id, index: int, key: u64, offer: bool) {
	if dui.column(
		ui,
		{
			width = dui.grow(),
			height = dui.fixed(TIGHT),
			justify = .Center,
			clickable = offer,
			cursor = offer ? .Pointer : .Default,
			key = key,
		},
	) {
		gap := dui.here(ui)
		if offer && gap.hovered do gap_at = {l, index, gap.id}
		on := offer && (gap.hovered || gap_at.id == gap.id && dui.interact(ui, plus_id).hovered)
		// Keyed by the composer opening: that moves the gap away, and its line must not follow.
		if dui.presence(
			ui,
			on,
			{timing = gap_timing(on), key = u64(app.card_opened), width = dui.grow(), height = dui.fixed(1)},
		) {
			dui.leaf(
				ui,
				{width = dui.grow(), height = dui.fixed(1), border = MUTED, border_width = 1, border_style = .Dashed},
			)
		}
	}
	if offer && dui.interact(ui, ui.last_id).clicked do gap_clicked = {l, index, ui.last_id}
}

// gap_button is the plus over the hovered gap. It is drawn after the cards, so it lies on top
// of them without moving any.
@(private = "file")
gap_button :: proc(l: List_Id, offer: bool) {
	if gap_at.list != l do return
	on := offer && (dui.interact(ui, gap_at.id).hovered || dui.interact(ui, plus_id).hovered)
	gap, col := dui.interact(ui, gap_at.id).rect, dui.interact(ui, list_ids[l]).rect
	if dui.presence(
		ui,
		on,
		{
			timing = gap_timing(on),
			key = u64(app.card_opened),
			position = .Absolute,
			anchor = {0.5, 0},
			pivot = {0.5, 0.5},
			offset = {0, gap.y + gap.h / 2 - col.y},
		},
	) {
		if dui.box(
			ui,
			{
				width = dui.fixed(28),
				height = dui.fixed(20),
				align = .Center,
				justify = .Center,
				radius = 6,
				fill = SECONDARY,
				border = INPUT,
				border_width = 1,
				hover = {fill = INPUT},
				clickable = true,
				cursor = .Pointer,
				role = .Button,
				label = "Add a card here",
			},
		) {
			icon(.Plus, 12, FG, 2.2)
		}
		plus_id = ui.last_id
		if dui.interact(ui, plus_id).clicked {
			start_card(l, gap_at.index)
			gap_at = {}
		}
	}
}

@(private = "file")
card_tile :: proc(c: Card_Id, slide: dui.Transition) -> Id {
	mid := id("card-menu", int(c))
	sel := selected(.Card, int(c))
	held := sel || dui.menu_open(ui, mid) || app.labels_for == c
	chosen := picked(c)
	hovered := dui.is_hovered(ui, card_ids[c])
	border := BORDER
	border_width: f32 = 1
	fill := CARD
	if chosen {
		border = MUTED
		fill = SECONDARY
	}
	if held {
		border = RING
		border_width = 1.5
	}
	if dui.column(
		ui,
		{
			width = dui.grow(),
			radius = 8,
			fill = fill,
			border = border,
			border_width = border_width,
			hover = {fill = CARD_HOVER},
			shadow = {color = {0, 0, 0, 90}, offset = {0, 1}},
			clip = true,
			clickable = true,
			cursor = .Pointer,
			role = .Button,
			label = untitled(card(c).title),
			key = u64(c),
			transition = slide,
		},
	) {
		card_face(c)
		if chosen {
			picked_mark()
		} else {
			complete_toggle(c, hovered)
		}
	}
	cid := ui.last_id
	show_selected(sel)
	dui.drag_source(ui, Card_Drag{c}, 6)
	if dui.interact(ui, cid).clicked {
		if .Shift in ui.mods || .Cmd in ui.mods {
			pick_toggle(c)
		} else {
			pick_clear()
			open_card(c)
		}
	}
	if dui.context_menu(ui, {id = mid}) {
		// On a selected card, the menu acts on the whole selection.
		cards := []Card_Id{c}
		if picked(c) do cards = pick_ordered()

		if dui.menu_item(ui, "Copy reference") do cards_copy(cards)
		if dui.menu_item(ui, "Labels") do open_labels(c, dui.interact(ui, cid).rect)
		if dui.menu_item(ui, "Archive") {
			for chosen_card in cards do archive_card(chosen_card)
		}
	}
	return cid
}

@(private = "file")
picked_mark :: proc() {
	mark := dui.Box {
		position = .Absolute,
		anchor   = {1, 0},
		pivot    = {1, 0},
		offset   = {-6, 6},
		width    = dui.fixed(18),
		height   = dui.fixed(18),
		radius   = 9,
		align    = .Center,
		justify  = .Center,
		fill     = PRIMARY,
	}
	if dui.box(ui, mark) do icon(.Check, 12, BG, 2.6)
}

// SLIDE moves cards and lists to their new place instead of jumping there,
// and eases the usual colors.
SLIDE :: dui.Transition {
	properties = {.Position, .Colors, .Shadow, .Shape},
	position = {duration = 0.09},
}

@(private = "file")
PART :: dui.Transition {
	properties = {.Position, .Colors, .Shadow, .Shape},
	position = {duration = 0.17, ease = dui.EASE_OUT},
}

@(private = "file")
card_face :: proc(c: Card_Id) {
	n := card(c)
	cover := cover_of(c)
	if cover != "" {
		if dui.box(ui, {width = dui.grow(), height = dui.fixed(120), image = cover, fit = .Cover}) {}
	}
	ls := card_labels(c)

	// The complete circle sits over the first row, so that row always stops
	// short of it and nothing moves when it shows.
	labels_gutter: f32 = 0
	title_gutter: f32 = 0
	if cover == "" && len(ls) > 0 {
		labels_gutter = TOGGLE_SIZE + TIGHT
	} else if cover == "" {
		title_gutter = TOGGLE_SIZE + TIGHT
	}

	if dui.column(ui, {width = dui.grow(), padding = dui.all(RELATED), gap = TIGHT}) {
		if len(ls) > 0 {
			labels_row := dui.Box {
				width   = dui.grow(),
				padding = {0, 0, labels_gutter, 0},
				wrap    = true,
				gap     = TIGHT,
				row_gap = TIGHT,
			}
			if dui.row(ui, labels_row) {
				for lb in ls do label_chip(label(lb).name, label(lb).tint, u64(lb))
			}
		}
		if dui.box(ui, {width = dui.grow(), padding = {0, 0, title_gutter, 0}}) {
			txt(untitled(n.title), 14, FG, .Medium, 1.35, width = dui.grow(), wrap = true)
		}
		k := card_counts(c)
		if n.body != "" || k.items > 0 || k.comments > 0 || k.files > 0 {
			if dui.row(ui, {gap = RELATED, align = .Center}) {
				if n.body != "" do badge(.Text, "")
				if k.items > 0 do badge(.Checklist, fmt.tprintf("%d/%d", k.done, k.items))
				if k.comments > 0 do badge(.Comment, fmt.tprintf("%d", k.comments))
				if k.files > 0 do badge(.Clip, fmt.tprintf("%d", k.files))
			}
		}
	}
}

@(private = "file")
TOGGLE_SIZE :: 16

// complete_toggle is the circle in a card's top-right corner, painted over the
// face so the title never moves. It fades in on hover and stays as a green
// tick once the card is complete.
@(private = "file")
complete_toggle :: proc(c: Card_Id, hovered: bool) {
	completed := card(c).completed != 0
	shown := hovered || completed
	opacity: f32 = 0.01
	if shown do opacity = 1

	// Centered on the first line of the card, level with a label or the title.
	first_line: f32 = 19
	toggle := dui.Box {
		position = .Absolute,
		anchor = {1, 0},
		pivot = {1, 0},
		offset = {-RELATED, RELATED + (first_line - TOGGLE_SIZE) / 2},
		width = dui.fixed(TOGGLE_SIZE),
		height = dui.fixed(TOGGLE_SIZE),
		radius = TOGGLE_SIZE / 2,
		align = .Center,
		justify = .Center,
		fill = CARD_HOVER,
		border = MUTED,
		border_width = 1.5,
		hover = {border = FG},
		opacity = opacity,
		hidden = !shown,
		transition = {properties = {.Opacity}, duration = 0.12, ease = dui.EASE_OUT},
		clickable = true,
		cursor = .Pointer,
		role = .Checkbox,
		label = "Complete",
	}
	tip := "Mark complete"
	if completed {
		toggle.fill = TINTS[.Green]
		toggle.border = TINTS[.Green]
		toggle.hover = {}
		tip = "Mark incomplete"
	}

	if dui.box(ui, toggle) {
		if completed do icon(.Check, 11, BG, 3)
	}
	toggle_id := ui.last_id
	dui.tooltip(ui, tip)
	if dui.interact(ui, toggle_id).clicked do set_card_completed(c, !completed)
}

// card_ghost is the dragged card, lifted under the pointer above everything.
@(private = "file")
card_ghost :: proc() {
	drag, dragging := dui.dragging(ui, Card_Drag)
	if !dragging do return

	count := 1
	if picked(drag.card) do count = len(pick_ordered())

	face := dui.Box {
		width        = dui.fixed(ui.drag.rect.w),
		radius       = 8,
		fill         = CARD_HOVER,
		border       = INPUT,
		border_width = 1,
		clip         = true,
	}
	if count == 1 {
		if dui.drag_preview(ui, lifted(face)) {
			card_face(drag.card)
			complete_toggle(drag.card, hovered = true)
		}
		return
	}

	// Several cards travel as a stack, with their number on it.
	if dui.drag_preview(ui, lifted({})) {
		behind := min(count - 1, 2)
		for depth := behind; depth > 0; depth -= 1 {
			under := face
			under.position = .Absolute
			under.offset = {f32(depth) * 6, f32(depth) * 6}
			under.height = dui.fixed(ui.drag.rect.h)
			under.key = u64(depth)
			if dui.box(ui, under) {}
		}
		if dui.column(ui, face) {
			card_face(drag.card)
			complete_toggle(drag.card, hovered = true)
		}

		badge_box := dui.Box {
			position = .Absolute,
			anchor   = {1, 0},
			pivot    = {0.5, 0.5},
			height   = dui.fixed(22),
			width    = dui.fit(22, 0),
			padding  = {FUSED, 0, FUSED, 0},
			radius   = 11,
			align    = .Center,
			justify  = .Center,
			fill     = PRIMARY,
		}
		if dui.box(ui, badge_box) do txt(fmt.tprintf("%d", count), 12, BG, .Semibold)
	}
}

// Tilt around the grab point so even the header of a tall list stays under
// the pointer. Keep the pivot fixed throughout the lift animation.
lifted :: proc(box: dui.Box, tilt: f32 = TILT) -> dui.Drag_Preview {
	r := ui.drag.rect
	origin: Vec2
	if tilt != 0 && r.w > 0 && r.h > 0 {
		origin = (ui.drag.start - Vec2{r.x, r.y}) / Vec2{r.w, r.h} - Vec2{0.5, 0.5}
	}
	preview := dui.Drag_Preview {
		box = box,
		lift = {
			shadow = {color = {0, 0, 0, 160}, offset = {0, 12}, blur = 28},
			transform = {rotate = tilt, origin = origin},
		},
	}
	preview.box.transform.origin = origin
	return preview
}

// list_ghost is the dragged list under the pointer. dui drops a dragged
// item's own clipping when it lifts it, so the list is drawn again here.
@(private = "file")
list_ghost :: proc(l: List_Id) {
	preview := lifted(
		{
			dir = .Column,
			padding = dui.all(TIGHT),
			gap = TIGHT,
			radius = 12,
			fill = MUTED_BG,
			border = BORDER,
			border_width = 1,
			clip = true,
		},
	)
	if dui.drag_preview(ui, preview) {
		if dui.row(ui, {width = dui.grow(), height = dui.fixed(30), padding = {RELATED, 0, 0, 0}, align = .Center}) {
			txt(untitled(list(l).title), 13.5, FG, .Semibold, width = dui.grow())
			if dui.box(ui, {width = dui.fixed(26), height = dui.fixed(26), align = .Center, justify = .Center}) do icon(.Dots, 14, MUTED)
		}
		if dui.column(ui, {width = dui.grow(), height = dui.grow(), gap = TIGHT, clip = true}) {
			for c in cards_of(l) {
				if dui.column(ui, {width = dui.grow(), radius = 8, fill = CARD, border = BORDER, border_width = 1, shadow = {color = {0, 0, 0, 90}, offset = {0, 1}}, clip = true}) do card_face(c)
			}
		}
		_ = add_row("Add a card")
	}
}

// Lists.

@(private = "file")
list_column :: proc(l: List_Id, max_h: f32) {
	cards := cards_of(l)
	drag, dragging := dui.dragging(ui, Card_Drag)

	// Where a dragged card would go: the list under the pointer's x, before
	// the first card whose middle is below the pointer.
	target := -1
	if prev, seen := list_ids[l]; dragging && seen {
		r := dui.interact(ui, prev).rect
		p := dui.pointer_pos(ui)
		if p.x >= r.x - LIST_GAP / 2 && p.x < r.x + r.w + LIST_GAP / 2 {
			target = 0
			k := 0
			for c in cards {
				if dragged_along(c, drag.card) do continue
				if cid, ok := card_ids[c]; ok {
					cr := dui.interact(ui, cid).rect
					if p.y > cr.y + cr.h / 2 do target = k + 1
				}
				k += 1
			}
			drop_at = {l, target}
		}
	}

	sel := selected(.List, int(l))
	lit := sel || target >= 0 || pick_moving_list(l)
	// A scroll bar that takes room gets it from the right padding, so cards keep their width.
	bar_room: f32 = TIGHT
	if dui.scrollbars_always(ui) do bar_room = 0

	if dui.column(
		ui,
		{
			width = dui.grow(),
			height = dui.fit(0, max_h),
			padding = {TIGHT, TIGHT, 0, TIGHT},
			radius = 12,
			fill = MUTED_BG,
			border = lit ? RING : BORDER,
			border_width = lit ? 1.5 : 1,
			clip = true,
			transition = SLIDE,
		},
	) {
		list_head(l)
		// The space around the cards is card_gaps, so the column and scroll have none.
		composing := app.adding_card == l
		slide := composing ? PART : SLIDE
		cards_box := dui.Box {
			width   = dui.grow(),
			height  = dui.fit(0, max_h - 84),
			padding = {0, 0, bar_room, 0},
			key     = u64(l),
		}
		if dui.scroll(ui, cards_box, gutter = .Stable) {
			k := 0
			for c in cards {
				if dragging && dragged_along(c, drag.card) do continue
				if k == target {
					card_gap(l, k, 0xd5107, !dragging)
					drop_slot(drag.card)
				}
				if composing && k == app.card_at {
					card_gap(l, k, 0xc09905e, false)
					card_composer(l)
				}
				card_gap(l, k, u64(c), !dragging)
				k += 1
				card_ids[c] = card_tile(c, slide)
			}
			if target >= k {
				card_gap(l, k, 0xd5107, !dragging)
				drop_slot(drag.card)
			}
			if composing && app.card_at >= k {
				card_gap(l, k, 0xc09905e, false)
				card_composer(l)
			}
			card_gap(l, k, 0, !dragging)
		}
		if app.adding_card != l {
			on := selected(.Add_Card, int(l))
			if dui.box(ui, {width = dui.grow(), padding = {0, 0, TIGHT, 0}}) {
				if add_row("Add a card", ring = on) do start_card(l)
				show_selected(on)
			}
		}
		gap_button(l, !dragging)
		if gap_clicked.list == l {
			start_card(l, gap_clicked.index)
			gap_clicked = {}
		}
	}
	list_ids[l] = ui.last_id
	show_selected(sel)
	if reveal_list == l {
		dui.scroll_into_view(ui, ui.last_id)
		dui.wake(ui, ui.time + 0.01)
		reveal_frames -= 1
		if reveal_frames <= 0 do reveal_list = 0
	}
}

@(private = "file")
rename_list :: proc(l: List_Id) {
	app.list_rename = l
	focus_field(id("list-name", int(l)), all = true)
}

// The title box isn't hit-tested, so its list is asked whether anything covers it.
@(private = "file")
double_clicked_title :: proc(l: List_Id, title: Id) -> bool {
	if !ui.pointer.pressed[.Left] || ui.pointer.clicks != 2 do return false
	if !dui.interact(ui, list_items[l]).hovered do return false
	r, p := dui.interact(ui, title).rect, dui.pointer_pos(ui)
	return p.x >= r.x && p.x < r.x + r.w && p.y >= r.y && p.y < r.y + r.h
}

@(private = "file")
list_head :: proc(l: List_Id) {
	n := list(l)
	fid := id("list-name", int(l))
	if dui.row(
		ui,
		{
			width = dui.grow(),
			height = dui.fixed(30),
			padding = {RELATED, 0, TIGHT, 0},
			gap = TIGHT,
			align = .Center,
			cursor = .Grab,
		},
	) {
		if app.list_rename == l {
			naming := dui.Box {
				width        = dui.grow(),
				padding      = {TIGHT, FUSED, TIGHT, FUSED},
				translate    = {-TIGHT, 0},
				radius       = 6,
				border       = RING,
				border_width = 1.5,
			}
			if dui.box(ui, naming) {
				f := edit_field(fid, n.title, {size = 13.5, color = FG, w = .Semibold})
				if f.changed do set_list_title(l, f.text)
				if f.submitted || f.cancelled || !focused(fid) {
					app.list_rename = 0
					blur_field()
				}
			}
		} else {
			if dui.box(ui, {width = dui.grow(), height = dui.grow(), justify = .Center, key = u64(l)}) {
				txt(untitled(n.title), 13.5, FG, .Semibold, width = dui.grow())
			}
			// Not clickable, which would stop the list dragging by its title.
			if double_clicked_title(l, ui.last_id) do rename_list(l)
		}
		more := icon_button(.Dots, 26, "List menu")
		if dui.menu(ui, more, {id = id("list-menu", int(l)), align = .Start}) {
			if dui.menu_item(ui, "Add a card") do start_card(l)
			if dui.menu_item(ui, "Rename list") do rename_list(l)
			if dui.menu_item(ui, "Move list to…") do open_list_move(l, more.id)
			if dui.menu_item(ui, "Copy reference") do list_copy(l)
			dui.menu_separator(ui)
			if dui.menu_item(ui, "Archive list") do archive_list(l)
		}
	}
}

@(private = "file")
drop_slot :: proc(c: Card_Id) {
	h := max(ui.drag.rect.h, 40)
	dui.leaf(
		ui,
		{
			key = 0xd5107,
			transition = SLIDE,
			width = dui.grow(),
			height = dui.fixed(h),
			radius = 8,
			fill = with_alpha(CARD, 0.6),
			border = INPUT,
			border_width = 1,
			border_style = .Dashed,
		},
	)
}

// Composers: a field with its button, open until Escape or ×.

// start_card opens the composer before the index-th card of l, or at the end.
start_card :: proc(l: List_Id, index := -1) {
	app.adding_card, app.adding_list = l, false
	app.card_at = index < 0 ? len(cards_of(l)) : index
	app.card_opened += 1
	set_ui(&app.draft, "")
	focus_field(id("add-card", int(l)))
}

@(private = "file")
card_composer :: proc(l: List_Id) {
	fid := id("add-card", int(l))
	add, cancel: bool
	// A gap of its own below it, and it fades in as the cards under it make room.
	if dui.presence(ui, true, {timing = {duration = 0.17}, key = u64(app.card_opened), width = dui.grow()}) {
		f: Ed
		f, add, cancel = composer(fid, app.draft, "Add card")
		if f.changed do set_ui(&app.draft, f.text)
	}
	if add && app.draft != "" {
		new_card(l, app.draft, app.card_at)
		app.card_at += 1
		set_ui(&app.draft, "")
		edit_set(fid, "")
		focus_field(fid)
	}
	if cancel {
		app.adding_card = 0
		blur_field()
	}
}

start_list :: proc(at: int) {
	app.adding_list, app.adding_card = true, 0
	app.list_at = at
	app.list_opened += 1
	set_ui(&app.draft, "")
	focus_field(id("add-list"))
}

@(private = "file")
add_list_button :: proc(end: int) {
	sel := selected(.Add_List)
	if dui.row(
		ui,
		{
			width = dui.fixed(LIST_W),
			height = dui.fixed(44),
			padding = {INSET, 0, INSET, 0},
			gap = TIGHT,
			align = .Center,
			radius = 12,
			border = sel ? RING : INPUT,
			border_width = sel ? 1.5 : 1,
			border_style = .Dashed,
			hover = {fill = MUTED_BG},
			clickable = true,
			cursor = .Pointer,
			role = .Button,
			label = "Add a list",
		},
	) {
		c := hover_c(dui.here(ui).hovered)
		icon(.Plus, 14, c)
		txt("Add a list", 13.5, c)
	}
	show_selected(sel)
	if dui.interact(ui, ui.last_id).clicked do start_list(end)
}

// The new list's name field, standing where the list will go. It fades in
// under the lists still sliding out of its way.
@(private = "file")
list_composer :: proc() -> (submit: bool) {
	if dui.presence(
		ui,
		true,
		{
			timing = {duration = 0.12},
			key = u64(app.list_opened),
			width = dui.fixed(LIST_W),
			padding = dui.all(TIGHT),
			radius = 12,
			fill = MUTED_BG,
			border = BORDER,
			border_width = 1,
		},
	) {
		f, add, cancel := composer(id("add-list"), app.draft, "Add list")
		if f.changed do set_ui(&app.draft, f.text)
		submit = add && app.draft != ""
		if cancel {
			app.adding_list = false
			blur_field()
		}
	}
	return
}

// composer is the field of what's being added, with its button and ×.
composer :: proc(fid: Id, text, verb: string, size: f32 = 14) -> (f: Ed, add, cancel: bool) {
	if dui.column(ui, {width = dui.grow(), gap = TIGHT}) {
		if dui.box(
			ui,
			{
				width = dui.grow(),
				padding = {RELATED, TIGHT, RELATED, TIGHT},
				radius = 8,
				fill = CARD,
				border = RING,
				border_width = 1,
			},
		) {
			f = edit_field(fid, text, {size = size, color = FG, lh = 1.35})
			add = f.submitted
			cancel = f.cancelled
		}
		if dui.row(ui, {gap = TIGHT, align = .Center}) {
			if button(verb, primary = true).clicked do add = true
			if icon_button(.X, 30, "Cancel").clicked do cancel = true
		}
	}
	return f, add, cancel
}
