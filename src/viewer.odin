package systemv2

import "core:fmt"
import "core:slice"
import "libs:dui"

// The viewer: a preview of a card's images over it, ← → stepping through its
// images and videos. A video plays in the app macOS picks.

@(private = "file")
VIEWER_TOP :: 56
@(private = "file")
VIEWER_BOTTOM :: 130
@(private = "file")
VIEWER_SIDE :: 120

viewer :: proc() {
	i := app.viewer
	if i == 0 do return
	if file(i).id == 0 {
		app.viewer = 0
		return
	}
	f := file(i)
	media := media_of(f.card)
	at := 0
	for m, k in media do if m == i do at = k
	step :: proc(media: []int, at, by: int) {
		if k := at + by; k >= 0 && k < len(media) do app.viewer = media[k]
	}
	if dui.key_pressed(ui, .Left) || dui.key_pressed(ui, .H) do step(media, at, -1)
	if dui.key_pressed(ui, .Right) || dui.key_pressed(ui, .L) do step(media, at, 1)

	lid := id("viewer")
	dui.layer_begin(
		ui,
		lid,
		{
			anchor = {mode = .Fill},
			modal = true,
			box = {width = dui.grow(), height = dui.grow(), fill = {0, 0, 0, 242}, role = .Dialog, label = f.name},
		},
	)
	defer dui.layer_end(ui)

	dui.window_drag_area(ui, {0, 0, ui.size.x, VIEWER_TOP})
	if dui.row(
		ui,
		{
			width = dui.grow(),
			height = dui.fixed(VIEWER_TOP),
			padding = {INSET, 0, INSET, 0},
			align = .Center,
			justify = .End,
		},
	) {
		if icon_button(.X, 30, "Close", fill = SECONDARY).clicked do app.viewer = 0
	}

	// A click around the picture closes the preview.
	around := dui.Box {
		width     = dui.grow(),
		height    = dui.grow(),
		align     = .Center,
		justify   = .Center,
		clickable = true,
		label     = "Close preview",
	}
	if dui.box(ui, around) {
		room := Vec2{ui.size.x - 2 * VIEWER_SIDE, ui.size.y - VIEWER_TOP - VIEWER_BOTTOM}
		path := f.path
		if f.kind == .Video do path = video_thumb(i)

		natural := dui.image_info(ui, path).size
		size := room
		if natural.x > 0 && natural.y > 0 {
			scale := min(1, room.x / natural.x, room.y / natural.y)
			size = natural * scale
		}

		picture := dui.Box {
			width     = dui.fixed(size.x),
			height    = dui.fixed(size.y),
			image     = path,
			fit       = .Contain,
			align     = .Center,
			justify   = .Center,
			clickable = true,
			role      = .Image,
			label     = f.name,
		}
		if f.kind == .Video {
			picture.cursor = .Pointer
			picture.role = .Button
			picture.label = "Play"
		}
		if dui.box(ui, picture) {
			if f.kind == .Video do play_mark()
		}
		if f.kind == .Video && dui.interact(ui, ui.last_id).clicked do run({"open", f.path})
	}
	if dui.interact(ui, ui.last_id).clicked do app.viewer = 0

	viewer_foot(i, at, len(media))

	nav :: proc(ic: Icon, side: f32, label: string) -> bool {
		if dui.box(
			ui,
			{
				position = .Absolute,
				anchor = {side, 0.5},
				pivot = {side, 0.5},
				offset = {side == 0 ? 48 : -48, 0},
				width = dui.fixed(38),
				height = dui.fixed(38),
				radius = 19,
				align = .Center,
				justify = .Center,
				fill = SECONDARY,
				hover = {fill = ACCENT},
				clickable = true,
				cursor = .Pointer,
				role = .Button,
				label = label,
			},
		) {
			icon(ic, 16, FG)
		}
		return dui.interact(ui, ui.last_id).clicked
	}
	if at > 0 && nav(.Back, 0, "Previous") do step(media, at, -1)
	if at < len(media) - 1 && nav(.Next, 1, "Next") do step(media, at, 1)
}

@(private = "file")
play_mark :: proc() {
	if dui.box(
		ui,
		{
			width = dui.fixed(64),
			height = dui.fixed(64),
			radius = 32,
			align = .Center,
			justify = .Center,
			fill = {0, 0, 0, 150},
		},
	) {
		icon(.Play, 26, {255, 255, 255, 255})
	}
}

// The file's name, what it is, and what can be done with it.
@(private = "file")
viewer_foot :: proc(i, at, count: int) {
	f := file(i)
	if dui.column(
		ui,
		{width = dui.grow(), height = dui.fixed(VIEWER_BOTTOM), align = .Center, justify = .Center, gap = TIGHT},
	) {
		txt(f.name, 17, FG, .Semibold, width = dui.fit(0, 700))

		meta := fmt.tprintf("Added %s · %s", date_text(f.added), size_text(f.size))
		if f.kind == .Image && f.w > 0 do meta = fmt.tprintf("%s · %d×%d", meta, f.w, f.h)
		if count > 1 do meta = fmt.tprintf("%s · %d of %d", meta, at + 1, count)
		txt(meta, 12.5, MUTED)

		if dui.row(ui, {gap = TIGHT, align = .Center}) {
			if button("Reveal in Finder", Icon.Finder).clicked do reveal(i)
			if button("Download", Icon.Download).clicked do download(i)
			if f.kind == .Image {
				is_cover := card(f.card).cover == i
				label := "Make cover"
				if is_cover do label = "Remove cover"
				if button(label, Icon.Image).clicked {
					cover := i
					if is_cover do cover = 0
					set_card_cover(f.card, cover)
				}
			}
			if button("Delete", Icon.Trash).clicked do viewer_delete(i, at)
		}
	}
}

viewer_delete_shown :: proc() {
	at := slice.linear_search(media_of(file(app.viewer).card), app.viewer) or_else 0
	viewer_delete(app.viewer, at)
}

// Deleting shows the file next to it, if the card has one.
@(private = "file")
viewer_delete :: proc(i, at: int) {
	card_id := file(i).card
	delete_file(i)

	rest := media_of(card_id)
	app.viewer = 0
	if len(rest) > 0 do app.viewer = rest[min(at, len(rest) - 1)]
}
