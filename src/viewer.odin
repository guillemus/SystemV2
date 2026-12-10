package systemv2

import "core:fmt"
import "libs:dui"

// The viewer: a card's images full size, ← → stepping through its images
// and videos. A video plays in the app macOS picks.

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
			box = {width = dui.grow(), height = dui.grow(), fill = {0, 0, 0, 255}, role = .Dialog, label = f.name},
		},
	)
	defer dui.layer_end(ui)

	dui.window_drag_area(ui, {0, 0, ui.size.x, 56})
	leading, _ := dui.titlebar_inset(ui)
	if dui.row(
		ui,
		{
			width = dui.grow(),
			height = dui.fixed(56),
			padding = {leading > 0 ? leading + TIGHT : INSET, 0, INSET, 0},
			gap = RELATED,
			align = .Center,
		},
	) {
		txt(f.name, 13.5, FG, .Medium, width = dui.fit(0, 500))
		meta := fmt.tprintf("%d of %d · %s", at + 1, len(media), file_kind_name(f.kind))
		if f.kind == .Image && f.w > 0 do meta = fmt.tprintf("%s · %d×%d", meta, f.w, f.h)
		txt(meta, 13, MUTED)
		dui.spacer(ui)
		if button("Reveal in Finder", Icon.Folder).clicked do reveal(i)
		if icon_button(.X, 30, "Close", fill = SECONDARY).clicked do app.viewer = 0
	}
	if dui.box(
		ui,
		{width = dui.grow(), height = dui.grow(), padding = {180, 34, 180, 110}, align = .Center, justify = .Center},
	) {
		switch f.kind {
		case .Image:
			dui.image(ui, f.path, {width = dui.grow(), height = dui.grow(), fit = .Contain, alt = f.name})
		case .Video:
			if dui.box(
				ui,
				{
					width = dui.grow(),
					height = dui.grow(),
					image = video_thumb(i),
					fit = .Contain,
					align = .Center,
					justify = .Center,
					clickable = true,
					cursor = .Pointer,
					role = .Button,
					label = "Play",
				},
			) {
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
			if dui.interact(ui, ui.last_id).clicked do run({"open", f.path})
		case .File, .Folder:
		}
	}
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
