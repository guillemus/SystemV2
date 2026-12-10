package systemv2

import "core:strings"
import "libs:dui"

// A card opens as a sheet over its board: title, labels, description,
// checklist, files and comments with what happened to it. Files dropped
// anywhere on it are attached.

SHEET_W :: 720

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
	if card(c).deleted {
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
		{width = dui.grow(), height = dui.grow(), align = .Center, padding = {0, 48, 0, 48}, key = u64(c)},
	) {
		if dui.column(
			ui,
			{
				width = dui.fixed(SHEET_W),
				padding = {28, 26, 28, 32},
				gap = 24,
				radius = 14,
				fill = POPOVER,
				border = BORDER,
				border_width = 1,
				shadow = SHEET_SHADOW,
				opacity = t,
				translate = {0, (1 - t) * 10},
				block_pointer = true,
				role = .Dialog,
				label = untitled(card(c).title),
			},
		) {
			sheet_id = ui.last_id
			sheet_head(c)
			sheet_labels(c)
			sheet_description(c)
			sheet_checklist(c)
			sheet_files(c)
			sheet_comments(c)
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
				padding = {14, 10, 16, 10},
				gap = 10,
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
sheet_head :: proc(c: Card_Id) {
	n := card(c)
	if dui.row(ui, {width = dui.grow(), gap = 12, align = .Start}) {
		if dui.box(ui, {width = dui.grow(), padding = {0, 2, 0, 0}}) {
			f := edit_field(
				id("card-title", int(c)),
				n.title,
				{size = 23, color = FG, w = .Semibold, lh = 1.25, placeholder = "Untitled"},
			)
			if f.changed do set_text(&n.title, f.text)
			if f.submitted || f.cancelled do blur_field()
		}
		if icon_button(.X, 30, "Close", fill = SECONDARY).clicked do close_card()
	}
}

@(private = "file")
sheet_labels :: proc(c: Card_Id) {
	if dui.row(ui, {width = dui.grow(), gap = 5, align = .Center, wrap = true, row_gap = 5}) {
		for lb in card_labels(c) do label_chip(label(lb).name, label(lb).tint, u64(lb))
		if dui.box(
			ui,
			{
				width = dui.fixed(24),
				height = dui.fixed(22),
				align = .Center,
				justify = .Center,
				radius = 5,
				fill = SECONDARY,
				hover = {fill = ACCENT},
				clickable = true,
				cursor = .Pointer,
				role = .Button,
				label = "Labels",
			},
		) {
			icon(.Plus, 13, dui.here(ui).hovered ? FG : MUTED)
		}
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
	icon(ic, 14, MUTED)
	txt(title, 14, FG, .Semibold, width = dui.grow())
}

@(private = "file")
sheet_description :: proc(c: Card_Id) {
	n := card(c)
	if dui.column(ui, {width = dui.grow(), gap = 10}) {
		if dui.row(ui, {width = dui.grow(), gap = 10, align = .Center}) do section_head(.Text, "Description")
		fid := id("card-desc", int(c))
		if !app.desc_editing {
			if dui.column(
				ui,
				{
					width = dui.grow(),
					padding = {24, 0, 0, 0},
					gap = 8,
					clickable = true,
					cursor = .Text,
					role = .Button,
					label = "Edit description",
				},
			) {
				if n.body == "" {
					txt("Add a description", 14, dui.here(ui).hovered ? FG : MUTED, lh = 1.55)
				} else {
					for para in strings.split(n.body, "\n", context.temp_allocator) {
						if para == "" do continue
						txt(para, 14, FG, lh = 1.55, width = dui.grow(), wrap = true)
					}
				}
			}
			if dui.interact(ui, ui.last_id).clicked {
				app.desc_editing = true
				set_ui(&app.desc, n.body)
				focus_field(fid)
			}
			return
		}
		save, cancel := false, false
		if dui.column(ui, {width = dui.grow(), padding = {24, 0, 0, 0}, gap = 8}) {
			if dui.box(
				ui,
				{
					width = dui.grow(),
					padding = {12, 10, 12, 10},
					radius = 8,
					fill = CARD,
					border = RING,
					border_width = 1,
				},
			) {
				f := edit_field(fid, app.desc, {size = 14, color = FG, lh = 1.55, multiline = true})
				if f.changed do set_ui(&app.desc, f.text)
				save, cancel = f.submitted, f.cancelled
			}
			if dui.row(ui, {gap = 8}) {
				if button("Save", primary = true).clicked do save = true
				if button("Cancel").clicked do cancel = true
			}
		}
		if save do set_text(&n.body, strings.trim_space(app.desc))
		if save || cancel {
			app.desc_editing = false
			blur_field()
		}
	}
}

@(private = "file")
sheet_checklist :: proc(c: Card_Id) {
	if dui.column(ui, {width = dui.grow(), gap = 4}) {
		if dui.row(ui, {width = dui.grow(), gap = 10, align = .Center}) do section_head(.Checklist, "Checklist")
		if dui.column(ui, {width = dui.grow(), padding = {18, 0, 0, 0}}) {
			items := items_of(c)
			res: dui.Reorder
			if dui.reorder(ui, &res, {width = dui.grow()}, {threshold = 6}) {
				for it, i in items {
					if dui.reorder_item(ui, i, {width = dui.grow(), key = u64(it)}) do check_item(it)
				}
			}
			if res.moved && res.from >= 0 && res.from < len(items) do move_item(items[res.from], res.to)

			fid := id("add-item", int(c))
			if app.adding_item {
				if dui.box(
					ui,
					{
						width = dui.grow(),
						padding = {10, 8, 10, 8},
						radius = 7,
						fill = CARD,
						border = RING,
						border_width = 1,
					},
				) {
					f := edit_field(fid, app.draft, {size = 13.5, color = FG})
					if f.changed do set_ui(&app.draft, f.text)
					if f.submitted && strings.trim_space(app.draft) != "" {
						add_item(c, strings.trim_space(app.draft))
						set_ui(&app.draft, "")
						edit_set(fid, "")
					}
					if f.cancelled || (f.submitted && app.draft == "") || !focused(fid) {
						app.adding_item = false
						blur_field()
					}
				}
			} else if add_row("Add an item") {
				app.adding_item = true
				set_ui(&app.draft, "")
				focus_field(fid)
			}
		}
	}
}

@(private = "file")
check_item :: proc(it: int) {
	item := &db.items[it]
	if dui.row(ui, {width = dui.grow(), height = dui.fixed(32), padding = {6, 0, 6, 0}, gap = 10, align = .Center}) {
		if checkbox(item.done) {
			item.done = !item.done
			touch()
		}
		fid := id("item", it)
		if app.item_editing == it {
			f := edit_field(fid, item.text, {size = 13.5, color = FG})
			if f.changed do set_text(&item.text, f.text)
			if f.submitted || f.cancelled || !focused(fid) {
				if item.text == "" {
					item.deleted = true
					touch()
				}
				app.item_editing = 0
				blur_field()
			}
		} else {
			if dui.box(ui, {width = dui.grow(), clickable = true, cursor = .Text, role = .Button, label = item.text}) {
				txt(item.text, 13.5, FG, width = dui.grow())
			}
			if dui.interact(ui, ui.last_id).clicked {
				app.item_editing = it
				focus_field(fid)
			}
		}
	}
}

@(private = "file")
sheet_files :: proc(c: Card_Id) {
	if dui.column(ui, {width = dui.grow(), gap = 6}) {
		if dui.row(ui, {width = dui.grow(), gap = 10, align = .Center}) {
			section_head(.Clip, "Attachments")
			if button("Add", Icon.Plus).clicked do dui.show_file_panel(ui, {kind = .Open, multiple = true})
		}
		files := files_of(c)
		if len(files) == 0 do return
		if dui.column(ui, {width = dui.grow(), padding = {18, 0, 0, 0}}) {
			for f in files do file_row(c, f)
		}
	}
}

@(private = "file")
file_row :: proc(c: Card_Id, i: int) {
	f := &db.files[i]
	if dui.row(
		ui,
		{
			width = dui.grow(),
			padding = dui.all(6),
			gap = 12,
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
		row := ui.last_id
		thumb(i, 88, 60)
		if dui.column(ui, {width = dui.grow(), gap = 3}) {
			if app.file_rename == i {
				fid := id("file-name", i)
				f2 := edit_field(fid, f.name, {size = 13.5, color = FG, w = .Medium})
				if f2.changed do set_text(&f.name, f2.text)
				if f2.submitted || f2.cancelled || !focused(fid) {
					if f.name == "" do set_text(&f.name, "Untitled")
					app.file_rename = 0
					blur_field()
				}
			} else {
				txt(f.name, 13.5, FG, .Medium, width = dui.grow())
			}
			txt(file_meta(i), 12, MUTED, width = dui.grow())
		}
		more := icon_button(.Dots, 28, "File menu")
		if dui.menu(ui, more, {align = .End}) {
			if dui.menu_item(ui, "Reveal in Finder") do reveal(i)
			if dui.menu_item(ui, "Rename") {
				app.file_rename = i
				focus_field(id("file-name", i), all = true)
			}
			if f.kind == .Image {
				is_cover := card(c).cover == i32(i)
				if dui.menu_item(ui, is_cover ? "Remove cover" : "Make cover") {
					card(c).cover = is_cover ? 0 : i32(i)
					touch()
				}
			}
			dui.menu_separator(ui)
			if dui.menu_item(ui, "Remove") {
				f.deleted = true
				if card(c).cover == i32(i) do card(c).cover = 0
				touch()
			}
		}
		if dui.interact(ui, row).clicked && app.file_rename != i do open_file(i)
	}
}

// thumb is a file's picture: the image itself, a video's first frame
// with a play mark, or the icon of its kind.
thumb :: proc(i: int, w, h: f32) {
	f := db.files[i]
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
	if dui.column(ui, {width = dui.grow(), gap = 14}) {
		if dui.row(ui, {width = dui.grow(), gap = 10, align = .Center}) do section_head(.Comment, "Comments")
		if dui.column(ui, {width = dui.grow(), padding = {24, 0, 0, 0}, gap = 14}) {
			fid := id("comment", int(c))
			if dui.box(
				ui,
				{
					width = dui.grow(),
					padding = {12, 10, 12, 10},
					radius = 8,
					fill = CARD,
					border = focused(fid) ? RING : INPUT,
					border_width = 1,
				},
			) {
				f := edit_field(
					fid,
					app.comment,
					{size = 13.5, color = FG, lh = 1.45, placeholder = "Write a comment…"},
				)
				if f.changed do set_ui(&app.comment, f.text)
				if f.submitted && strings.trim_space(app.comment) != "" {
					add_comment(c, strings.trim_space(app.comment))
					set_ui(&app.comment, "")
					edit_set(fid, "")
				}
				if f.cancelled do blur_field()
			}
			for e in events_of(c) {
				if db.events[e].kind == .Comment do comment(e)
				else do activity_row(e)
			}
		}
	}
}

@(private = "file")
comment :: proc(e: int) {
	ev := &db.events[e]
	if dui.column(ui, {width = dui.grow(), gap = 5, key = u64(e)}) {
		txt(ago(ev.at), 12, MUTED)
		fid := id("comment-edit", e)
		editing := app.comment_edit == e
		if dui.box(
			ui,
			{
				width = dui.grow(),
				padding = {11, 8, 11, 8},
				radius = 8,
				fill = SECONDARY,
				border = editing ? RING : BORDER,
				border_width = 1,
				clickable = !editing,
				cursor = .Text,
				role = .Button,
				label = ev.text,
			},
		) {
			if editing {
				f := edit_field(fid, ev.text, {size = 13.5, color = FG, lh = 1.45})
				if f.changed do set_text(&ev.text, f.text)
				if f.submitted || f.cancelled || !focused(fid) {
					if strings.trim_space(ev.text) == "" {
						ev.deleted = true
						touch()
					}
					app.comment_edit = 0
					blur_field()
				}
			} else {
				txt(ev.text, 13.5, FG, lh = 1.45, width = dui.grow(), wrap = true)
			}
		}
		if !editing && dui.interact(ui, ui.last_id).clicked {
			app.comment_edit = e
			focus_field(fid)
		}
	}
}

@(private = "file")
activity_row :: proc(e: int) {
	ev := db.events[e]
	if dui.row(ui, {width = dui.grow(), padding = {2, 0, 0, 0}, gap = 10, align = .Center, key = u64(e)}) {
		if dui.box(ui, {width = dui.fixed(20), justify = .Center, align = .Center}) do icon(.Move, 14, MUTED)
		txt(ev.text, 12.5, MUTED, lh = 1.4, width = dui.grow())
		txt(ago(ev.at), 12, MUTED)
	}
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
	if card(c).deleted {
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
		padding      = dui.all(6),
		gap          = 2,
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

	if dui.box(ui, {padding = {8, 2, 8, 4}}) do txt("LABELS", 11, MUTED, .Semibold)
	q := strings.trim_space(app.label_query)
	if dui.box(
		ui,
		{width = dui.grow(), padding = {10, 8, 10, 8}, radius = 7, fill = CARD, border = INPUT, border_width = 1},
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
			if int(label(found).slot) not_in card(c).labels do toggle_label(c, found)
			set_ui(&app.label_query, "")
			edit_set(id("label-query"), "")
		}
	}
	dui.gap(ui, 4)
	for l in labels_of(b) {
		lb := label(l)
		if q != "" && index_fold(lb.name, q) < 0 do continue
		if app.label_edit == l {
			label_editor(l)
			continue
		}
		on := int(lb.slot) in card(c).labels
		if dui.row(
			ui,
			{
				width = dui.grow(),
				height = dui.fixed(32),
				padding = {8, 0, 4, 0},
				gap = 10,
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
			row := ui.last_id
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
	if dui.column(ui, {width = dui.grow(), padding = dui.all(6), gap = 8, radius = 7, fill = CARD, key = u64(l)}) {
		fid := id("label-name", int(l))
		if dui.box(ui, {width = dui.grow(), padding = {8, 6, 8, 6}, radius = 6, border = RING, border_width = 1}) {
			f := edit_field(fid, lb.name, {size = 13.5, color = FG})
			if f.changed do set_text(&lb.name, f.text)
			if f.submitted || f.cancelled {
				app.label_edit = 0
				focus_field(id("label-query"))
			}
		}
		if dui.row(ui, {gap = 6, align = .Center}) {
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
					lb.tint = t
					touch()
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
