package systemv2

import "core:fmt"
import "core:strings"
import "libs:dui"

// A card opens as a sheet over its board: cover, title, labels, description,
// checklist, files and comments. Files dropped or pasted anywhere on it are attached.

SHEET_W :: 720

// A sent comment fades in at its place while the older ones move down. The
// slide is mostly done before the comment shows, so they don't cross.
@(private = "file")
SEND :: dui.Timing {
	duration = 0.18,
	ease     = dui.LINEAR,
}
@(private = "file")
COMMENT_SLIDE :: dui.Timing {
	duration = 0.18,
	ease     = dui.EASE_OUT,
}

// What's under a section heading starts where the heading's text does.
@(private = "file")
HEAD_ICON :: 16
@(private = "file")
INDENT :: HEAD_ICON + TIGHT
@(private = "file")
COVER_H :: 200

// The card on screen, kept while the sheet fades out after closing.
@(private = "file")
shown: Card_Id

card_modal :: proc() {
	if app.card != 0 do shown = app.card
	t := dui.tween(ui, f32(app.card != 0 ? 1 : 0), {duration = 0.12})
	c := shown
	if c == 0 do return
	if app.card == 0 && t <= 0.001 {
		shown = 0
		return
	}
	if card(c).id == 0 {
		shown = 0
		if app.card != 0 do close_card()
		return
	}
	open := app.card != 0
	if open && card(c).archived != 0 {
		close_card()
		return
	}
	if open {
		if paths, _ := dui.dropped_files(ui); len(paths) > 0 && app.viewer == 0 {
			for p in paths do attach(c, p)
		}
		if paths, closed := dui.file_panel_result(ui); closed do for p in paths do attach(c, p)
	}

	lid := id("card-modal")
	scrim := dui.Box {
		width     = dui.grow(),
		height    = dui.grow(),
		fill      = {0, 0, 0, u8(178 * t)},
		clickable = open,
		label     = "Close card",
	}
	// Not a dui modal: that would trap focus away from the label picker
	// and keys like ⌘K; the scrim already keeps the board out of reach.
	dui.layer_begin(ui, lid, {anchor = {mode = .Fill}, closing = !open, box = scrim})
	defer dui.layer_end(ui)
	if dui.interact(ui, lid).clicked do close_card()

	sheet_id: Id
	if dui.scroll(
		ui,
		{width = dui.grow(), height = dui.grow(), align = .Center, padding = {0, SECTION, 0, SECTION}, key = u64(c)},
	) {
		if dui.column(
			ui,
			{
				width = dui.fixed(SHEET_W),
				radius = 14,
				// It grows and shrinks with what's on it, revealing as it goes.
				clip = true,
				transition = {properties = {.Size}, size = {duration = 0.18, ease = dui.EASE_OUT}},
				fill = POPOVER,
				border = BORDER,
				border_width = 1,
				shadow = SHEET_SHADOW,
				opacity = t,
				translate = {0, (1 - t) * 10},
				// Otherwise a click on a blank spot falls through to the scrim.
				clickable = true,
				role = .Dialog,
				label = untitled(card(c).title),
			},
		) {
			sheet_id = dui.current_id(ui)
			sheet_cover(c)
			if dui.column(ui, {width = dui.grow(), padding = dui.all(SECTION), gap = SECTION}) {
				if dui.column(ui, {width = dui.grow(), gap = RELATED}) {
					sheet_head(c)
					sheet_labels(c)
				}
				sheet_description(c)
				sheet_checklist(c)
				sheet_files(c)
				sheet_comments(c)
			}
		}
	}
	if open && ui.drag_over do drop_overlay(sheet_id)
}

// drop_overlay covers the part of the sheet on screen while files are
// dragged over the window.
@(private = "file")
drop_overlay :: proc(sheet: Id) {
	r := dui.interact(ui, sheet).rect
	top := max(r.y, 0)
	bottom := min(r.y + r.h, ui.size.y)
	if bottom <= top do return
	if dui.column(
		ui,
		{
			position = .Absolute,
			offset = {r.x, top},
			width = dui.fixed(r.w),
			height = dui.fixed(bottom - top),
			align = .Center,
			justify = .Center,
			radius = 14,
			fill = {10, 10, 10, 210},
			border = FG,
			border_width = 2,
			border_style = .Dashed,
		},
	) {
		if dui.row(
			ui,
			{
				padding = {RELATED, TIGHT, RELATED, TIGHT},
				gap = TIGHT,
				align = .Center,
				radius = 8,
				fill = POPOVER,
				border = INPUT,
				border_width = 1,
			},
		) {
			icon(.Clip, 16, FG)
			txt("Drop to attach", 15, FG, .Medium)
		}
	}
}

@(private = "file")
sheet_cover :: proc(c: Card_Id) {
	path := cover_of(c)
	if path == "" do return

	// Inset, as only all four corners can be rounded.
	if dui.box(ui, {width = dui.grow(), padding = {TIGHT, TIGHT, TIGHT, 0}}) {
		cover := dui.Box {
			width     = dui.grow(),
			height    = dui.fixed(COVER_H),
			radius    = 8,
			fill      = SECONDARY,
			image     = path,
			fit       = .Contain,
			clickable = true,
			cursor    = .Pointer,
			role      = .Button,
			label     = "Preview cover",
		}
		if dui.box(ui, cover) {}
		if dui.interact(ui, ui.last_id).clicked do open_file(card(c).cover)
	}
}

@(private = "file")
sheet_head :: proc(c: Card_Id) {
	n := card(c)
	if dui.row(ui, {width = dui.grow(), gap = RELATED, align = .Start}) {
		sel := selected(.Title, int(c))
		ringed := sel || focused(id("card-title", int(c)))
		title := dui.Box {
			width        = dui.grow(),
			// Room for the selection around the text, which stays where it was.
			padding      = {TIGHT, 2, TIGHT, 0},
			translate    = {-TIGHT, 0},
			radius       = 6,
			border       = ringed ? RING : {},
			border_width = ringed ? 1.5 : 0,
		}
		if dui.box(ui, title) {
			f := edit_field(
				id("card-title", int(c)),
				n.title,
				{size = 23, color = FG, w = .Semibold, lh = 1.25, placeholder = "Untitled"},
			)
			if f.changed do set_card_title(c, f.text)
			if f.submitted || f.cancelled do blur_field()
		}
		show_selected(sel)
		if icon_button(.Link, 30, "Copy reference", fill = SECONDARY).clicked do cards_copy({c})
		if icon_button(.X, 30, "Close", fill = SECONDARY).clicked do close_card()
	}
}

@(private = "file")
sheet_labels :: proc(c: Card_Id) {
	if dui.row(ui, {width = dui.grow(), gap = TIGHT, align = .Center, wrap = true, row_gap = TIGHT}) {
		for lb in card_labels(c) do label_chip(label(lb).name, label(lb).tint, u64(lb))
		sel := selected(.Labels, int(c))
		if dui.box(
			ui,
			{
				width = dui.fixed(24),
				height = dui.fixed(22),
				align = .Center,
				justify = .Center,
				radius = 5,
				fill = SECONDARY,
				border = sel ? RING : {},
				border_width = sel ? 1.5 : 0,
				hover = {fill = ACCENT},
				clickable = true,
				cursor = .Pointer,
				role = .Button,
				label = "Labels",
			},
		) {
			icon(.Plus, 13, hover_c(dui.here(ui).hovered))
		}
		labels_button = ui.last_id
		show_selected(sel)
		res := dui.interact(ui, ui.last_id)
		if res.clicked {
			if app.labels_for == c do app.labels_for = 0
			else do open_labels(c, res.rect)
		}
	}
}

// section_head is a section's icon and title, with room for actions at
// its end.
@(private = "file")
section_head :: proc(ic: Icon, title: string) {
	icon(ic, HEAD_ICON, MUTED)
	txt(title, 14, FG, .Semibold, width = dui.grow())
}

@(private = "file")
sheet_description :: proc(c: Card_Id) {
	n := card(c)
	if dui.column(ui, {width = dui.grow(), gap = FUSED}) {
		if dui.row(ui, {width = dui.grow(), gap = TIGHT, align = .Center}) do section_head(.Text, "Description")
		sel := selected(.Description, int(c))
		ringed := sel || focused(id("card-desc", int(c)))
		body := dui.Box {
			width        = dui.grow(),
			padding      = {INDENT, TIGHT, TIGHT, TIGHT},
			radius       = 8,
			border       = ringed ? RING : {},
			border_width = ringed ? 1.5 : 0,
		}
		if dui.box(ui, body) {
			f := edit_field(
				id("card-desc", int(c)),
				n.body,
				{size = 14, color = FG, lh = 1.55, multiline = true, rows = 3, placeholder = "Add a description"},
			)
			if f.changed do set_card_body(c, strings.trim_space(f.text) == "" ? "" : f.text)
			if f.submitted || f.cancelled do blur_field()
		}
		show_selected(sel)
	}
}

@(private = "file")
sheet_checklist :: proc(c: Card_Id) {
	if dui.column(ui, {width = dui.grow(), gap = RELATED}) {
		if dui.row(ui, {width = dui.grow(), gap = TIGHT, align = .Center}) do section_head(.Checklist, "Checklist")
		checklist_progress(c)
		// Rows reach TIGHT left of the sheet's content, so their padding leaves
		// checkboxes and the plus in the headings' icon column.
		rows := dui.Box {
			width     = dui.fixed(SHEET_W - 2 * SECTION + TIGHT),
			translate = {-TIGHT, 0},
		}
		if dui.column(ui, rows) {
			items := items_of(c)
			res: dui.Reorder
			if dui.reorder(ui, &res, {width = dui.grow()}, {threshold = 6, free = true}) {
				held, dragging := dui.dragging(ui, dui.Reorder_Drag)
				for it, i in items {
					// Slide the neighbours, but land the bare text in its gap.
					// Returning it from the pointer would draw it across other labels.
					slide := SLIDE
					slide.off = dragging && held.list == dui.current_id(ui) && held.index == i
					if dui.reorder_item(ui, i, {width = dui.grow(), key = u64(it), fill = POPOVER, transition = slide}) do check_item(it)
				}
			}
			// DUI leaves a gap for the row. Give the lifted text an opaque
			// background so it stays legible when it crosses another row.
			if res.dragging >= 0 && !ui.drag.dropped {
				preview := lifted({fill = SECONDARY, radius = 7, border = INPUT, border_width = 1}, 0)
				if dui.drag_preview(ui, preview) do check_item(items[res.dragging], preview = true)
			}
			if res.moved && res.from >= 0 && res.from < len(items) do move_item(items[res.from], res.to)

			fid := id("add-item", int(c))
			if app.adding_item {
				over: bool
				if dui.box(ui, {width = dui.grow(), padding = {TIGHT + INDENT, FUSED, 0, 0}}) {
					over = dui.pointer_over(ui, dui.current_id(ui))
					f, add, cancel := composer(fid, app.draft, "Add", 13.5)
					if f.changed do set_ui(&app.draft, f.text)

					text := strings.trim_space(app.draft)
					if add && text != "" {
						add_item(c, text)
						set_ui(&app.draft, "")
						edit_set(fid, "")
						focus_field(fid)
					}

					empty_submit := f.submitted && text == ""
					clicked_away := !focused(fid) && !over
					if cancel || empty_submit || clicked_away {
						app.adding_item = false
						blur_field()
					}
				}
			} else {
				on := selected(.Add_Item, int(c))
				if add_row("Add an item", ring = on) do start_item(c)
				show_selected(on)
			}
		}
	}
}

@(private = "file")
checklist_progress :: proc(c: Card_Id) {
	counts := card_counts(c)
	if counts.items == 0 do return

	fraction := f32(counts.done) / f32(counts.items)
	shown := dui.tween(ui, fraction, {duration = 0.3, ease = dui.EASE_OUT}, key = u64(c))
	track_w := f32(SHEET_W - 2 * SECTION - INDENT - 2)

	if dui.row(ui, {width = dui.grow(), gap = TIGHT, align = .Center}) {
		if dui.box(ui, {width = dui.fixed(HEAD_ICON), justify = .Center, align = .Center}) {
			txt(fmt.tprintf("%d%%", counts.done * 100 / counts.items), 11, MUTED)
		}
		if dui.row(
			ui,
			{width = dui.fixed(track_w), height = dui.fixed(6), radius = 3, fill = SECONDARY, clip = true},
		) {
			if shown > 0 {
				dui.leaf(ui, {width = dui.fixed(track_w * shown), height = dui.fixed(6), radius = 3, fill = FG})
			}
		}
	}
}

@(private = "file")
check_item :: proc(it: int, preview := false) {
	n := item(it)
	editing := !preview && app.item_editing == it

	// As tall as the first line of text, so the checkbox stays next to it.
	line_h: f32 = 22
	if editing do line_h = 34

	if dui.row(ui, {width = dui.grow(), padding = {TIGHT, 5, 0, 5}, gap = TIGHT, align = .Start}) {
		if dui.here(ui).hovered do nav_hover(.Item_Text, it)
		if dui.box(ui, {height = dui.fixed(line_h), justify = .Center}) {
			on := selected(.Check, it)
			if checkbox(n.done, ring = on) && !preview do set_item_done(it, !n.done)
			show_selected(on)
		}
		fid := id("item", it)
		if editing {
			if dui.box(ui, {width = dui.grow()}) {
				over := dui.pointer_over(ui, dui.current_id(ui))
				f, save, cancel := composer(fid, n.text, "Save", 13.5)
				if f.changed do set_item_text(it, f.text)
				if cancel do set_item_text(it, app.draft)

				clicked_away := !focused(fid) && !over
				if save || cancel || clicked_away {
					if item(it).text == "" do delete_item(it)
					app.item_editing = 0
					blur_field()
				}
			}
		} else {
			sel := selected(.Item_Text, it)
			text := dui.Box {
				width        = dui.grow(),
				padding      = {FUSED, 2, FUSED, 2},
				translate    = {-FUSED, 0},
				radius       = 5,
				border       = sel ? RING : {},
				border_width = sel ? 1.5 : 0,
				clickable    = true,
				cursor       = .Text,
				role         = .Button,
				label        = n.text,
			}
			if dui.box(ui, text) {
				txt(n.text, 13.5, FG, width = dui.grow(), wrap = true)
			}
			if preview do return
			show_selected(sel)
			if dui.interact(ui, ui.last_id).clicked do edit_item(it)
			if dui.context_menu(ui, {id = id("item-menu", it)}) {
				if dui.menu_item(ui, "Copy reference") do reference_copy(item_reference(it))
				if dui.menu_item(ui, "Delete") do delete_item(it)
			}
		}
	}
}

start_item :: proc(c: Card_Id) {
	app.adding_item = true
	set_ui(&app.draft, "")
	focus_field(id("add-item", int(c)))
}

edit_item :: proc(it: int) {
	app.item_editing = it
	// What cancelling puts back.
	set_ui(&app.draft, item(it).text)
	focus_field(id("item", it))
}

show_attach_panel :: proc() {
	dui.show_file_panel(ui, {kind = .Open, multiple = true})
}

@(private = "file")
sheet_files :: proc(c: Card_Id) {
	if dui.column(ui, {width = dui.grow(), gap = RELATED}) {
		if dui.row(ui, {width = dui.grow(), gap = TIGHT, align = .Center}) {
			section_head(.Clip, "Attachments")
			on := selected(.Attach, int(c))
			if button("Add", Icon.Plus, ring = on).clicked do show_attach_panel()
			show_selected(on)
		}
		files := files_of(c)
		if len(files) == 0 do return
		if dui.column(ui, {width = dui.grow(), padding = {INDENT - TIGHT, 0, 0, 0}}) {
			for f in files do file_row(c, f)
		}
	}
}

@(private = "file")
file_row :: proc(c: Card_Id, i: int) {
	f := file(i)
	sel := selected(.File, i)
	if dui.row(
		ui,
		{
			width = dui.grow(),
			border = sel ? RING : {},
			border_width = sel ? 1.5 : 0,
			padding = dui.all(TIGHT),
			gap = RELATED,
			align = .Center,
			radius = 8,
			hover = {fill = with_alpha(SECONDARY, 0.6)},
			clickable = app.file_rename != i,
			cursor = .Pointer,
			role = .Button,
			label = f.name,
			key = u64(i),
		},
	) {
		row := dui.current_id(ui)
		if dui.here(ui).hovered do nav_hover(.File, i)
		thumb(i, 88, 60)
		if dui.column(ui, {width = dui.grow(), gap = FUSED}) {
			if app.file_rename == i {
				fid := id("file-name", i)
				f2 := edit_field(fid, f.name, {size = 13.5, color = FG, w = .Medium})
				if f2.changed do set_file_name(i, f2.text)
				if f2.submitted || f2.cancelled || !focused(fid) {
					if file(i).name == "" do set_file_name(i, "Untitled")
					app.file_rename = 0
					blur_field()
				}
			} else {
				txt(f.name, 13.5, FG, .Medium, width = dui.grow())
			}
			meta := file_meta(i)
			if card(c).cover == i do meta = fmt.tprintf("%s · Cover", meta)
			txt(meta, 12, MUTED, width = dui.grow())
		}
		more := icon_button(.Dots, 28, "File menu")
		if dui.menu(ui, more, {align = .End}) {
			if dui.menu_item(ui, "Reveal in Finder") do reveal(i)
			if dui.menu_item(ui, "Rename") {
				app.file_rename = i
				focus_field(id("file-name", i), all = true)
			}
			if f.kind == .Image {
				is_cover := card(c).cover == i
				if dui.menu_item(ui, is_cover ? "Remove cover" : "Make cover") {
					set_card_cover(c, is_cover ? 0 : i)
				}
			}
			dui.menu_separator(ui)
			if dui.menu_item(ui, "Remove") {
				delete_file(i)
			}
		}
		if dui.interact(ui, row).clicked && app.file_rename != i do open_file(i)
	}
	show_selected(sel)
}

// thumb is a file's picture: the image itself, a video's first frame
// with a play mark, or the icon of its kind.
thumb :: proc(i: int, w, h: f32) {
	f := file(i)
	b := dui.Box {
		width        = dui.fixed(w),
		height       = dui.fixed(h),
		align        = .Center,
		justify      = .Center,
		radius       = 6,
		fill         = SECONDARY,
		border       = BORDER,
		border_width = 1,
		clip         = true,
	}
	#partial switch f.kind {
	case .Image:
		b.image, b.fit = f.path, .Cover
	case .Video:
		b.image, b.fit = video_thumb(i), .Cover
	}
	if dui.box(ui, b) {
		switch f.kind {
		case .Video:
			if dui.box(
				ui,
				{
					width = dui.fixed(24),
					height = dui.fixed(24),
					radius = 12,
					align = .Center,
					justify = .Center,
					fill = {0, 0, 0, 140},
				},
			) {
				icon(.Play, 12, {255, 255, 255, 255})
			}
		case .File, .Folder:
			icon(file_icon(f.kind), 14, MUTED)
		case .Image:
		}
	}
}

@(private = "file")
sheet_comments :: proc(c: Card_Id) {
	if dui.column(ui, {width = dui.grow(), gap = RELATED}) {
		if dui.row(ui, {width = dui.grow(), gap = TIGHT, align = .Center}) do section_head(.Comment, "Comments")
		if dui.column(ui, {width = dui.grow(), padding = {INDENT, 0, 0, 0}, gap = RELATED}) {
			fid := id("comment", int(c))
			sel := selected(.Comment_Box, int(c))
			// How far the sent comment is: 1 once it's done.
			sent: f32 = 1
			if app.comment_sent != 0 {
				sent = dui.presence_value(ui, id("comment-sent", app.comment_sent), true, SEND)
				if sent >= 1 do app.comment_sent = 0
			}
			if dui.box(
				ui,
				{
					width = dui.grow(),
					padding = {RELATED, TIGHT, RELATED, TIGHT},
					radius = 8,
					fill = CARD,
					border = sel || focused(fid) ? RING : INPUT,
					border_width = sel ? 1.5 : 1,
				},
			) {
				f := edit_field(
					fid,
					app.comment,
					{size = 13.5, color = FG, lh = 1.45, placeholder = "Write a comment…"},
				)
				if f.changed do set_ui(&app.comment, f.text)
				if f.submitted && strings.trim_space(app.comment) != "" {
					app.comment_sent = add_comment(c, strings.trim_space(app.comment))
					set_ui(&app.comment, "")
					edit_set(fid, "")
				}
				if f.cancelled do blur_field()
			}
			show_selected(sel)
			for e in events_of(c) do if event(e).kind == .Comment do comment(e, sent)
		}
	}
}

@(private = "file")
comment :: proc(e: int, sent: f32) {
	ev := event(e)
	arriving := app.comment_sent == e
	if dui.column(
	ui,
	{
		width      = dui.grow(),
		gap        = FUSED,
		key        = u64(e),
		opacity    = arriving ? max((sent - 0.4) / 0.6, dui.MIN_OPACITY) : 1,
		// The one arriving appears in place, without sliding.
		transition = arriving ? {} : {timing = COMMENT_SLIDE, properties = {.Position}},
	},
	) {
		if dui.here(ui).hovered do nav_hover(.Comment, e)
		txt(ago(ev.at), 12, MUTED)
		fid := id("comment-edit", e)
		editing := app.comment_edit == e
		sel := selected(.Comment, e)
		if dui.box(
			ui,
			{
				width = dui.grow(),
				padding = {RELATED, TIGHT, RELATED, TIGHT},
				radius = 8,
				fill = SECONDARY,
				border = sel || editing ? RING : BORDER,
				border_width = sel ? 1.5 : 1,
				clickable = !editing,
				cursor = .Text,
				role = .Button,
				label = ev.text,
			},
		) {
			if editing {
				f := edit_field(fid, ev.text, {size = 13.5, color = FG, lh = 1.45})
				if f.changed do set_event_text(e, f.text)
				if f.submitted || f.cancelled || !focused(fid) {
					if strings.trim_space(event(e).text) == "" do delete_event(e)
					app.comment_edit = 0
					blur_field()
				}
			} else {
				txt(ev.text, 13.5, FG, lh = 1.45, width = dui.grow(), wrap = true)
			}
		}
		show_selected(sel)
		if !editing && dui.interact(ui, ui.last_id).clicked do edit_comment(e)
		if dui.context_menu(ui, {id = id("comment-menu", e)}) {
			if dui.menu_item(ui, "Copy reference") do reference_copy(comment_reference(e))
			if dui.menu_item(ui, "Delete") do delete_event(e)
		}
	}
}

edit_comment :: proc(e: int) {
	app.comment_edit = e
	focus_field(id("comment-edit", e))
}

// The label picker: tick to add, type to find or make one, the pencil to
// rename, recolour or delete.

open_labels :: proc(c: Card_Id, at: Rect) {
	app.labels_for = c
	app.labels_at = at
	app.label_edit = 0
	set_ui(&app.label_query, "")
	focus_field(id("label-query"))
}

label_picker :: proc() {
	c := app.labels_for
	if c == 0 do return
	if card(c).id == 0 {
		app.labels_for = 0
		return
	}
	pid := id("label-picker")
	if dui.layer_dismissed(ui, pid) {
		app.labels_for = 0
		return
	}
	b := board_of(c)
	panel := dui.Box {
		width        = dui.fixed(260),
		padding      = dui.all(TIGHT),
		gap          = FUSED,
		radius       = 10,
		fill         = POPOVER,
		border       = BORDER,
		border_width = 1,
		shadow       = POP_SHADOW,
		role         = .Dialog,
		label        = "Labels",
	}
	dui.layer_begin(
		ui,
		pid,
		{
			anchor = {
				mode = .Rect,
				rect = app.labels_at,
				side = .Bottom,
				align = .Start,
				offset = 6,
				placement = .Flip_Shift,
			},
			dismissable = true,
			box = panel,
		},
	)
	defer dui.layer_end(ui)

	if dui.box(ui, {padding = {TIGHT, 0, TIGHT, FUSED}}) do txt("LABELS", 11, MUTED, .Semibold)
	q := strings.trim_space(app.label_query)
	query_border := INPUT
	if focused(id("label-query")) do query_border = RING

	if dui.box(
		ui,
		{
			width = dui.grow(),
			padding = dui.all(TIGHT),
			radius = 7,
			fill = CARD,
			border = query_border,
			border_width = 1,
		},
	) {
		f := edit_field(
			id("label-query"),
			app.label_query,
			{size = 13.5, color = FG, placeholder = "Find or create a label"},
		)
		if f.changed do set_ui(&app.label_query, f.text)
		if f.cancelled {
			app.labels_for = 0
			blur_field()
		}
		if f.submitted && q != "" {
			found: Label_Id
			for l in labels_of(b) do if strings.equal_fold(label(l).name, q) do found = l
			if found == 0 do found = new_label(b, q)
			if int(label(found).slot) not_in label_set(c) do toggle_label(c, found)
			set_ui(&app.label_query, "")
			edit_set(id("label-query"), "")
		}
	}
	dui.gap(ui, FUSED)
	for l in labels_of(b) {
		lb := label(l)
		if q != "" && index_fold(lb.name, q) < 0 do continue
		if app.label_edit == l {
			label_editor(l)
			continue
		}
		on := int(lb.slot) in label_set(c)
		if dui.row(
			ui,
			{
				width = dui.grow(),
				height = dui.fixed(32),
				padding = {TIGHT, 0, FUSED, 0},
				gap = TIGHT,
				align = .Center,
				radius = 6,
				hover = {fill = ACCENT},
				clickable = true,
				cursor = .Pointer,
				role = .Menu_Item,
				label = lb.name,
				key = u64(l),
			},
		) {
			row := dui.current_id(ui)
			if checkbox(on) do toggle_label(c, l)
			if dui.box(ui, {width = dui.grow()}) do label_chip(lb.name, lb.tint)
			if icon_button(.Pencil, 24, "Edit label").clicked {
				app.label_edit = l
				focus_field(id("label-name", int(l)))
			}
			if dui.interact(ui, row).clicked do toggle_label(c, l)
		}
	}
}

@(private = "file")
label_editor :: proc(l: Label_Id) {
	lb := label(l)
	if dui.column(
		ui,
		{width = dui.grow(), padding = dui.all(TIGHT), gap = TIGHT, radius = 7, fill = CARD, key = u64(l)},
	) {
		fid := id("label-name", int(l))
		if dui.box(ui, {width = dui.grow(), padding = dui.all(TIGHT), radius = 6, border = RING, border_width = 1}) {
			f := edit_field(fid, lb.name, {size = 13.5, color = FG})
			if f.changed do set_label_name(l, f.text)
			if f.submitted || f.cancelled {
				app.label_edit = 0
				focus_field(id("label-query"))
			}
		}
		if dui.row(ui, {gap = TIGHT, align = .Center}) {
			for t in Tint {
				if dui.box(
					ui,
					{
						width = dui.fixed(22),
						height = dui.fixed(22),
						radius = 5,
						fill = TINTS[t],
						border = lb.tint == t ? FG : {},
						border_width = lb.tint == t ? 2 : 0,
						clickable = true,
						cursor = .Pointer,
						role = .Radio,
						label = "Colour",
						key = u64(t),
					},
				) {}
				if dui.interact(ui, ui.last_id).clicked {
					set_label_tint(l, t)
				}
			}
			dui.spacer(ui)
			if icon_button(.Trash, 26, "Delete label").clicked {
				delete_label(l)
				app.label_edit = 0
			}
		}
	}
}
