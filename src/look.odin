package systemv2

import "core:fmt"
import "core:hash"
import "core:strings"
import "libs:dui"

// The look: the SystemV2 theme from the designs, fonts, icons and the small
// parts every screen is made of. Black and white; colour only on labels.

Color :: dui.Color
Vec2 :: dui.Vec2
Rect :: dui.Rect
Id :: dui.Id

// Spacing says how related two things are: the closer, the more they read as
// one. Gaps and paddings use these and nothing else.
FUSED :: 4 // a name and its detail, an icon and its count
TIGHT :: 8 // parts of one thing
RELATED :: 12 // things in one group
INSET :: 16 // from the edge of a screen or panel to what's in it
SECTION :: 32 // separate groups

BG :: Color{0x0a, 0x0a, 0x0a, 255}
MUTED_BG :: Color{0x10, 0x10, 0x10, 255}
CARD :: Color{0x14, 0x14, 0x14, 255}
CARD_HOVER :: Color{0x19, 0x19, 0x19, 255}
POPOVER :: Color{0x17, 0x17, 0x17, 255}
SECONDARY :: Color{0x1f, 0x1f, 0x1f, 255}
ACCENT :: Color{0x26, 0x26, 0x26, 255}
BORDER :: Color{0x24, 0x24, 0x24, 255}
INPUT :: Color{0x30, 0x30, 0x30, 255}
FG :: Color{0xed, 0xed, 0xed, 255}
MUTED :: Color{0x8a, 0x8a, 0x8a, 255}
SECONDARY_FG :: Color{0xc9, 0xc9, 0xc9, 255}
PRIMARY :: FG
PRIMARY_HOVER :: Color{0xff, 0xff, 0xff, 255}
RING :: FG
SELECTION :: Color{0xed, 0xed, 0xed, 60}
POP_SHADOW :: dui.Shadow {
	color  = {0, 0, 0, 140},
	offset = {0, 16},
	blur   = 40,
}
SHEET_SHADOW :: dui.Shadow {
	color  = {0, 0, 0, 153},
	offset = {0, 30},
	blur   = 80,
}

TINTS := [Tint]Color {
	.Gray  = {0xa3, 0xa3, 0xa3, 255},
	.Amber = {0xf5, 0xa5, 0x24, 255},
	.Sky   = {0x38, 0xbd, 0xf8, 255},
	.Green = {0x34, 0xd3, 0x99, 255},
	.Pink  = {0xf4, 0x72, 0xb6, 255},
	.Red   = {0xef, 0x4b, 0x5a, 255},
}

with_alpha :: proc(c: Color, a: f32) -> Color {
	return {c.r, c.g, c.b, u8(f32(c.a) * a)}
}

// Ids for things found by name, such as a field to focus before it's drawn.
id :: proc(name: string, n: int = 0) -> Id {
	h := hash.fnv64a(transmute([]u8)name)
	return Id(h ~ (u64(n) * 0x9E3779B97F4A7C15) | 1)
}

// Fonts: Inter at 400, 500 and 600, the designs' weights.

FONT_DATA := [?][]u8 {
	#load("../assets/fonts/Inter-Regular.ttf"),
	#load("../assets/fonts/Inter-Medium.ttf"),
	#load("../assets/fonts/Inter-SemiBold.ttf"),
}

load_fonts :: proc(ui: ^dui.UI, renderer: ^dui.Renderer, _: rawptr) {
	names := [?]string{"inter-regular", "inter-medium", "inter-semibold"}
	weights := [?]int{400, 500, 600}
	f: [len(FONT_DATA)]dui.Font
	for data, i in FONT_DATA do f[i] = dui.font_load_bytes(renderer, names[i], data, weights[i], false)
	ui.fonts = {
		regular     = f[0],
		medium      = f[1],
		bold        = f[2],
		mono        = f[0],
		italic      = f[0],
		bold_italic = f[2],
	}
}

W :: enum u8 {
	Regular,
	Medium,
	Semibold,
}

ts :: proc(size: f32, color: Color, w := W.Regular, lh: f32 = 1.3) -> dui.Text_Style {
	s := dui.Text_Style {
		size        = size,
		color       = color,
		line_height = size * lh,
	}
	switch w {
	case .Regular:
		s.weight = .Regular
	case .Medium:
		s.weight = .Medium
	case .Semibold:
		s.weight = .Bold
	}
	return s
}

// txt is one line of text, or a paragraph that wraps when wrap is set.
txt :: proc(
	s: string,
	size: f32,
	color: Color,
	w := W.Regular,
	lh: f32 = 1.3,
	width: dui.Size = {},
	wrap := false,
	key: u64 = 0,
	loc := #caller_location,
) -> dui.Result {
	st := ts(size, color, w, lh)
	return dui.text(
		ui,
		s,
		{
			size = st.size,
			color = st.color,
			weight = st.weight,
			line_height = st.line_height,
			nowrap = !wrap,
			ellipsis = !wrap && width != {},
			width = width,
			key = key,
		},
		loc,
	)
}

untitled :: proc(s: string) -> string {
	return s == "" ? "Untitled" : s
}

styles :: proc() -> dui.Styles {
	s := dui.default_styles()
	s.background = BG
	s.text = ts(13, FG)
	s.selection = SELECTION
	s.focus_ring.color = with_alpha(RING, 0.5)
	s.drag.fade = 0.95
	s.pointer_on_buttons = true
	s.muted.color = MUTED
	s.divider.color = BORDER

	m := &s.menu
	m.panel = {
		fill         = POPOVER,
		border       = BORDER,
		border_width = 1,
		radius       = 10,
		shadow       = POP_SHADOW,
		padding      = dui.all(FUSED),
	}
	m.min_width = 200
	m.item_height = 30
	m.item_padding = {TIGHT, 0, TIGHT, 0}
	m.item_radius = 6
	m.item_gap = TIGHT
	m.item_text = ts(13, SECONDARY_FG)
	m.highlight = ACCENT
	m.danger = SECONDARY_FG
	m.icon = MUTED
	m.icon_hover = FG
	m.separator = BORDER
	m.label = ts(11, MUTED, .Semibold)

	s.popover.surface = m.panel
	s.tooltip.surface.fill = ACCENT
	s.tooltip.text.color = FG

	s.field.fill = CARD
	s.field.border = INPUT
	s.field.focus_border = RING
	s.field.ring = {}
	s.field.placeholder = MUTED
	s.field.caret = FG
	s.field.selection = SELECTION
	s.field.selection_unfocused = with_alpha(SELECTION, 0.5)

	s.scrollbar.track_width = 8
	s.scrollbar.width = 4
	s.scrollbar.active_width = 6
	s.scrollbar.inset = 1
	s.scrollbar.thumb = {255, 255, 255, 30}
	s.scrollbar.thumb_hover = {255, 255, 255, 70}
	s.scrollbar.band = {255, 255, 255, 8}
	return s
}

// Icons: the designs' strokes on a 24-unit grid, drawn in the current color.

Icon :: enum u8 {
	Search,
	Plus,
	Dots,
	Board,
	Comment,
	Text,
	Checklist,
	X,
	Archive,
	Clip,
	Image,
	Video,
	Folder,
	File,
	Play,
	Back,
	Next,
	Pencil,
	Check,
	Trash,
	Finder,
	Restore,
	Link,
	Download,
	Star,
	Star_Filled,
}

@(private = "file")
ICONS := [Icon]string {
	.Search      = `<circle cx="11" cy="11" r="7"/><path d="m20 20-4-4"/>`,
	.Plus        = `<path d="M5 12h14M12 5v14"/>`,
	.Dots        = `<circle cx="5" cy="12" r="1"/><circle cx="12" cy="12" r="1"/><circle cx="19" cy="12" r="1"/>`,
	.Board       = `<rect x="3" y="3" width="18" height="18" rx="2"/><path d="M8 7v7M12 7v4M16 7v9"/>`,
	.Comment     = `<path d="M21 12a8 8 0 0 1-11.6 7.1L4 20l1-4.6A8 8 0 1 1 21 12Z"/>`,
	.Text        = `<path d="M4 6h16M4 12h16M4 18h10"/>`,
	.Checklist   = `<path d="m3 7 2 2 4-4M3 17l2 2 4-4M13 7h8M13 17h8"/>`,
	.X           = `<path d="M6 6l12 12M18 6 6 18"/>`,
	.Archive     = `<rect x="3" y="4" width="18" height="5" rx="1"/><path d="M5 9v10a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1V9M10 13h4"/>`,
	.Clip        = `<path d="m21 11-8.5 8.5a5 5 0 0 1-7-7L14 4a3.5 3.5 0 0 1 5 5l-8.5 8.5a2 2 0 0 1-3-3L15 7"/>`,
	.Image       = `<rect x="3" y="3" width="18" height="18" rx="2"/><circle cx="9" cy="9" r="2"/><path d="m21 15-5-5L5 21"/>`,
	.Video       = `<rect x="2" y="5" width="14" height="14" rx="2"/><path d="m16 10 6-3v10l-6-3"/>`,
	.Folder      = `<path d="M3 6a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z"/>`,
	.File        = `<path d="M14 3H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V9Z"/><path d="M14 3v6h6"/>`,
	.Play        = `<path d="M8 5v14l11-7Z" fill="currentColor"/>`,
	.Back        = `<path d="m15 18-6-6 6-6"/>`,
	.Next        = `<path d="m9 18 6-6-6-6"/>`,
	.Pencil      = `<path d="M4 20h4L19 9l-4-4L4 16Z"/>`,
	.Check       = `<path d="m5 12 5 5 9-10"/>`,
	.Trash       = `<path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13"/>`,
	.Finder      = `<path d="M14 4h6v6M20 4l-9 9M18 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h5"/>`,
	.Restore     = `<path d="M3 12a9 9 0 1 0 3-6.7L3 8M3 3v5h5"/>`,
	.Link        = `<path d="M10 14a4 4 0 0 0 6 0l3-3a4 4 0 0 0-6-6l-1 1M14 10a4 4 0 0 0-6 0l-3 3a4 4 0 0 0 6 6l1-1"/>`,
	.Download    = `<path d="M12 4v11M7 11l5 5 5-5M5 20h14"/>`,
	.Star        = `<path d="m12 3 2.7 5.6 6.1.8-4.5 4.2 1.2 6-5.5-3-5.5 3 1.2-6L3.2 9.4l6.1-.8Z"/>`,
	.Star_Filled = `<path d="m12 3 2.7 5.6 6.1.8-4.5 4.2 1.2 6-5.5-3-5.5 3 1.2-6L3.2 9.4l6.1-.8Z" fill="currentColor"/>`,
}

@(private = "file")
icon_markup: map[[2]int]string

icon_svg :: proc(ic: Icon, stroke_w: f32 = 1.8) -> string {
	k := [2]int{int(ic), int(stroke_w * 100)}
	if s, ok := icon_markup[k]; ok do return s
	s := fmt.aprintf(
		`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="%.2f" stroke-linecap="round" stroke-linejoin="round">%s</svg>`,
		stroke_w,
		ICONS[ic],
	)
	icon_markup[k] = s
	return s
}

// A color that brightens on hover and eases there like box colors do.
hover_c :: proc(on: bool, base := MUTED, loc := #caller_location) -> Color {
	return dui.tween(ui, on ? FG : base, loc = loc)
}

icon :: proc(ic: Icon, size: f32, color: Color, stroke_w: f32 = 1.8, key: u64 = 0, loc := #caller_location) {
	dui.svg(
		ui,
		icon_svg(ic, stroke_w),
		{width = dui.fixed(size), height = dui.fixed(size), color = color, key = key},
		loc,
	)
}

// The logo: the app icon's mark on its light tile.
@(private = "file")
LOGO_SVG :: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 400"><rect width="400" height="400" rx="92" fill="#F3F3F1"/><g fill="#111318"><path d="M81.0 75.0 L205.0 75.0 A6.0 6.0 0 0 1 211.0 81.0 L211.0 132.0 A6.0 6.0 0 0 1 205.0 138.0 L195.0 138.0 A6.0 6.0 0 0 1 189.0 132.0 L189.0 103.0 A6.0 6.0 0 0 0 183.0 97.0 L103.0 97.0 A6.0 6.0 0 0 0 97.0 103.0 L97.0 183.0 A6.0 6.0 0 0 0 103.0 189.0 L132.0 189.0 A6.0 6.0 0 0 1 138.0 195.0 L138.0 205.0 A6.0 6.0 0 0 1 132.0 211.0 L81.0 211.0 A6.0 6.0 0 0 1 75.0 205.0 L75.0 81.0 A6.0 6.0 0 0 1 81.0 75.0 Z"/><path d="M81.0 75.0 L205.0 75.0 A6.0 6.0 0 0 1 211.0 81.0 L211.0 132.0 A6.0 6.0 0 0 1 205.0 138.0 L195.0 138.0 A6.0 6.0 0 0 1 189.0 132.0 L189.0 103.0 A6.0 6.0 0 0 0 183.0 97.0 L103.0 97.0 A6.0 6.0 0 0 0 97.0 103.0 L97.0 183.0 A6.0 6.0 0 0 0 103.0 189.0 L132.0 189.0 A6.0 6.0 0 0 1 138.0 195.0 L138.0 205.0 A6.0 6.0 0 0 1 132.0 211.0 L81.0 211.0 A6.0 6.0 0 0 1 75.0 205.0 L75.0 81.0 A6.0 6.0 0 0 1 81.0 75.0 Z" transform="rotate(180 200 200)"/><rect x="160" y="160" width="80" height="80" rx="6"/></g></svg>`

logo :: proc(size: f32) {
	dui.svg(ui, LOGO_SVG, {width = dui.fixed(size), height = dui.fixed(size)})
}

// icon_button is a square button with an icon in its middle.
icon_button :: proc(
	ic: Icon,
	box: f32,
	label: string,
	size: f32 = 14,
	color := MUTED,
	fill := Color{},
	radius: f32 = 6,
	key: u64 = 0,
	loc := #caller_location,
) -> dui.Result {
	if dui.box(
		ui,
		{
			width = dui.fixed(box),
			height = dui.fixed(box),
			align = .Center,
			justify = .Center,
			radius = radius,
			fill = fill,
			hover = {fill = ACCENT},
			clickable = true,
			cursor = .Pointer,
			role = .Button,
			label = label,
			key = key,
		},
		loc,
	) {
		icon(ic, size, hover_c(dui.here(ui).hovered, color))
	}
	return dui.interact(ui, ui.last_id)
}

// button is the designs' Button: secondary, or primary for the one that
// commits.
button :: proc(
	label: string,
	ic: Maybe(Icon) = nil,
	primary := false,
	key: u64 = 0,
	ring := false,
	disabled := false,
	loc := #caller_location,
) -> dui.Result {
	fill := primary ? PRIMARY : SECONDARY
	if dui.row(
		ui,
		{
			height = dui.fixed(30),
			padding = {RELATED, 0, RELATED, 0},
			gap = TIGHT,
			align = .Center,
			radius = 7,
			fill = fill,
			border = ring ? RING : {},
			border_width = ring ? 1.5 : 0,
			hover = {fill = primary ? PRIMARY_HOVER : ACCENT},
			disabled = disabled,
			opacity = disabled ? 0.35 : 1,
			clickable = true,
			cursor = .Pointer,
			role = .Button,
			label = label,
			key = key,
		},
		loc,
	) {
		color := primary ? BG : SECONDARY_FG
		if i, ok := ic.?; ok do icon(i, 14, color)
		txt(label, 13, color, primary ? .Semibold : .Medium)
	}
	return dui.interact(ui, ui.last_id)
}

// label_chip is a card's label: its name on its colour.
label_chip :: proc(name: string, tint: Tint, key: u64 = 0, loc := #caller_location) {
	if dui.box(ui, {padding = {TIGHT, FUSED, TIGHT, FUSED}, radius = 4, fill = TINTS[tint], key = key}, loc) {
		txt(name, 11, BG, .Semibold, 1)
	}
}

// badge is an icon and a count under a card's title.
badge :: proc(ic: Icon, text: string, key: u64 = 0, loc := #caller_location) {
	if dui.row(ui, {gap = FUSED, align = .Center, key = key}, loc) {
		icon(ic, 14, MUTED)
		if text != "" do txt(text, 12, MUTED)
	}
}

// checkbox is a 16px box, white with a tick when on.
checkbox :: proc(on: bool, key: u64 = 0, ring := false, loc := #caller_location) -> bool {
	b := dui.Box {
		width     = dui.fixed(16),
		height    = dui.fixed(16),
		radius    = 4,
		align     = .Center,
		justify   = .Center,
		clickable = true,
		cursor    = .Pointer,
		role      = .Checkbox,
		label     = on ? "Done" : "Not done",
		key       = key,
	}
	if on do b.fill = PRIMARY
	else do b.border, b.border_width, b.hover = INPUT, 1.5, {
			border = MUTED,
		}
	if ring do b.border, b.border_width, b.hover = RING, 1.5, {}
	if dui.box(ui, b, loc) {
		if on do icon(.Check, 12, BG, 2.6)
	}
	return dui.interact(ui, ui.last_id).clicked
}

// key_hint is a key cap, as in the search pill.
key_hint :: proc(label: string) {
	if dui.box(ui, {padding = {FUSED, FUSED, FUSED, FUSED}, radius = 4, fill = SECONDARY}) do txt(label, 11, MUTED, .Medium, 1.2)
}

// add_row is a quiet "+ label" row.
add_row :: proc(label: string, height: f32 = 32, key: u64 = 0, ring := false, loc := #caller_location) -> bool {
	if dui.row(
		ui,
		{
			width = dui.grow(),
			height = dui.fixed(height),
			padding = {TIGHT, 0, TIGHT, 0},
			gap = TIGHT,
			align = .Center,
			radius = 7,
			border = ring ? RING : {},
			border_width = ring ? 1.5 : 0,
			hover = {fill = with_alpha(ACCENT, 0.6)},
			clickable = true,
			cursor = .Pointer,
			role = .Button,
			label = label,
			key = key,
		},
		loc,
	) {
		c := hover_c(dui.here(ui).hovered)
		if dui.box(ui, {width = dui.fixed(16), align = .Center}) do icon(.Plus, 14, c)
		txt(label, 13, c)
	}
	return dui.interact(ui, ui.last_id).clicked
}

// section_label is an uppercase group heading, as search has.
section_label :: proc(label: string) {
	if dui.box(ui, {padding = {TIGHT, INSET, TIGHT, TIGHT}}) do txt(strings.to_upper(label, context.temp_allocator), 11, MUTED, .Semibold)
}

// top_bar is the bar over every screen: the logo and "Boards" on the
// Boards screen, or the way back to it and where you are, then the search
// pill, with the pinned boards at its end.
TOP :: 52

top_bar :: proc(title := "") {
	home := title == ""
	dui.window_drag_area(ui, {0, 0, ui.size.x, TOP})
	leading, _ := dui.titlebar_inset(ui)
	if dui.row(
		ui,
		{
			width = dui.grow(),
			height = dui.fixed(TOP),
			padding = {INSET, 0, INSET, 0},
			gap = INSET,
			align = .Center,
			fill = BG,
			border = BORDER,
			border_width = 1,
			border_sides = {0, 0, 0, 1},
		},
	) {
		// Both sides get the same width, so search sits on the middle of the screen.
		search := clamp(ui.size.x * 0.4 - 120, 200, 520)
		side := max((ui.size.x - search - 4 * INSET) / 2, 0)
		left := dui.Box {
			width   = dui.fixed(side),
			padding = {leading, 0, 0, 0},
			gap     = TIGHT,
			align   = .Center,
			clip    = true,
		}
		if dui.row(ui, left) do crumbs(title, home, side - leading)
		search_pill(search)
		right := dui.Box {
			width   = dui.fixed(side),
			justify = .End,
			align   = .Center,
			clip    = true,
		}
		if dui.row(ui, right) do pins_bar(side)
	}
}

@(private = "file")
crumbs :: proc(title: string, home: bool, room: f32) {
	logo(26)
	// The same box on every screen, so "Boards" doesn't move when it
	// stops being a link.
	if dui.box(
		ui,
		{
			height = dui.fixed(30),
			padding = {TIGHT, 0, TIGHT, 0},
			justify = .Center,
			radius = 8,
			hover = home ? {} : {fill = SECONDARY},
			clickable = !home,
			cursor = home ? .Default : .Pointer,
			role = home ? .None : .Link,
			label = "Boards",
		},
	) {
		txt("Boards", 15, hover_c(home || dui.here(ui).hovered), .Semibold)
	}
	if home do return

	if dui.interact(ui, ui.last_id).clicked do go_boards()
	txt("/", 15, INPUT)

	if app.screen != .Board {
		txt(untitled(title), 15, FG, .Semibold, width = dui.fit(0, 600))
		return
	}

	b := app.board
	// What the logo, "Boards", the slash, the star and the gaps take.
	title_room := max(room - 170, 40)
	if dui.box(ui, {width = dui.fit(0, title_room), height = dui.fixed(30), justify = .Center}) {
		txt(untitled(title), 15, FG, .Semibold, width = dui.fit(0, title_room))
	}
	if dui.context_menu(ui, {id = id("crumb-menu")}) {
		if dui.menu_item(ui, "Copy reference") do reference_copy(board_reference(b))
	}

	star := Icon.Star
	label := "Pin board"
	if board(b).pinned != 0 {
		star = .Star_Filled
		label = "Unpin board"
	}
	if icon_button(star, 26, label).clicked do pin_toggle(b)
}

search_pill :: proc(w: f32) {
	if dui.row(
		ui,
		{
			width = dui.fixed(w),
			height = dui.fixed(36),
			padding = {RELATED, 0, TIGHT, 0},
			gap = TIGHT,
			align = .Center,
			radius = 8,
			fill = CARD,
			border = BORDER,
			border_width = 1,
			hover = {fill = SECONDARY},
			clickable = true,
			cursor = .Pointer,
			role = .Button,
			label = "Search",
		},
	) {
		icon(.Search, 15, MUTED)
		txt("Search", 14, MUTED, width = dui.grow())
		key_hint("⌘K")
	}
	if dui.interact(ui, ui.last_id).clicked do open_search()
}
