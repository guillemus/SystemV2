package systemv2

import "core:fmt"
import "core:hash"
import "core:strings"
import "libs:dui"

// The app's look: its colors, fonts, dui styles, icons, and the small parts
// every screen is made of.

Color :: dui.Color
Vec2 :: dui.Vec2
Rect :: dui.Rect
Id :: dui.Id

BG :: Color{0x0c, 0x0d, 0x10, 255}
SURFACE :: Color{0x13, 0x14, 0x19, 255}
CARD :: Color{0x1a, 0x1b, 0x21, 255}
CARD_HOVER :: Color{0x1f, 0x20, 0x28, 255}
RAISED :: Color{0x20, 0x22, 0x2a, 255}
MENU_HOVER :: Color{0x23, 0x25, 0x2d, 255}
LINE :: Color{0x26, 0x28, 0x2f, 255}
TEXT :: Color{0xe8, 0xe9, 0xed, 255}
MUTED :: Color{0x8b, 0x8e, 0x99, 255}
FAINT :: Color{0x5d, 0x60, 0x69, 255}
BOX :: Color{0x5a, 0x5d, 0x67, 255}
ACCENT :: Color{0x8b, 0x7c, 0xf6, 255}
ACCENT_HOVER :: Color{0x9a, 0x8d, 0xf7, 255}
GREEN :: Color{0x3e, 0xcf, 0x8e, 255}
LINK :: Color{0xc9, 0xc1, 0xff, 255}
HOVER :: Color{0x17, 0x18, 0x1e, 255}
SELECTION :: Color{139, 124, 246, 82}
SHADOW :: Color{0, 0, 0, 130}

hex :: proc(v: u32, a: f32 = 1) -> Color {
	return {u8(v >> 16), u8(v >> 8), u8(v), u8(a * 255)}
}

with_alpha :: proc(c: Color, a: f32) -> Color {
	return {c.r, c.g, c.b, u8(f32(c.a) * a)}
}

// Ids for things found by name, such as a field to focus before it's drawn.
id :: proc(name: string, n: int = 0) -> Id {
	h := hash.fnv64a(transmute([]u8)name)
	return Id(h ~ (u64(n) * 0x9E3779B97F4A7C15) | 1)
}

id2 :: proc(name: string, a, b: int) -> Id {
	return id(name, a * 100003 + b)
}

// Fonts. dui's Bold is Inter SemiBold, the designs' usual heavy weight;
// Inter Bold is its own font, for the big titles.

FONT_DATA := [?][]u8 {
	#load("../assets/fonts/Inter-Regular.ttf"),
	#load("../assets/fonts/Inter-Medium.ttf"),
	#load("../assets/fonts/Inter-SemiBold.ttf"),
	#load("../assets/fonts/Inter-Bold.ttf"),
	#load("../assets/fonts/JetBrainsMono-Regular.ttf"),
	#load("../assets/fonts/Inter-MediumItalic.ttf"),
}

font_bold: dui.Font

load_fonts :: proc(ui: ^dui.UI, renderer: ^dui.Renderer, _: rawptr) {
	names := [?]string {
		"inter-regular",
		"inter-medium",
		"inter-semibold",
		"inter-bold",
		"jetbrains-mono",
		"inter-medium-italic",
	}
	weights := [?]int{400, 500, 600, 700, 400, 500}
	f: [len(FONT_DATA)]dui.Font
	for data, i in FONT_DATA do f[i] = dui.font_load_bytes(renderer, names[i], data, weights[i], i == 5)
	ui.fonts = {
		regular     = f[0],
		medium      = f[1],
		bold        = f[2],
		mono        = f[4],
		italic      = f[5],
		bold_italic = f[5],
	}
	font_bold = f[3]
}

W :: enum u8 {
	Regular,
	Medium,
	Semibold,
	Bold,
}

// ts is a text style: size, color, weight and line height times the size.
ts :: proc(size: f32, color: Color, w := W.Regular, lh: f32 = 1.2) -> dui.Text_Style {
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
	case .Bold:
		s.font = font_bold
		s.weight = .Bold
	}
	return s
}

// txt is one line of text, or a paragraph that wraps when width is set.
txt :: proc(
	s: string,
	size: f32,
	color: Color,
	w := W.Regular,
	lh: f32 = 1.2,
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
			font = st.font,
			line_height = st.line_height,
			nowrap = !wrap,
			ellipsis = !wrap && width != {},
			width = width,
			key = key,
		},
		loc,
	)
}

upper :: proc(s: string) -> string {
	return strings.to_upper(s, context.temp_allocator)
}

untitled :: proc(s: string) -> string {
	return s == "" ? "Untitled" : s
}

styles :: proc() -> dui.Styles {
	s := dui.default_styles()
	s.background = BG
	s.text = ts(13, TEXT)
	s.selection = SELECTION
	s.focus_ring.color = with_alpha(ACCENT, 0.7)
	s.muted.color = MUTED
	s.divider.color = LINE
	s.drag.lift.shadow = {
		color  = {0, 0, 0, 150},
		offset = {0, 16},
		blur   = 36,
	}

	v := &s.button.variants
	v[.Default] = {
		fill         = SURFACE,
		border       = LINE,
		border_width = 1,
		hover        = RAISED,
		pressed      = MENU_HOVER,
	}
	v[.Outline] = v[.Default]
	v[.Primary] = {
		fill  = ACCENT,
		text  = BG,
		hover = ACCENT_HOVER,
	}
	v[.Secondary] = {
		fill  = SURFACE,
		hover = RAISED,
	}
	v[.Ghost] = {
		text       = MUTED,
		hover      = RAISED,
		hover_text = TEXT,
		pressed    = MENU_HOVER,
	}
	v[.Link] = {
		text = LINK,
	}

	s.kbd.surface.fill = RAISED
	s.kbd.surface.border = {}
	s.kbd.text.color = MUTED

	popup := &s.menu.panel
	popup.fill = CARD
	popup.border = LINE
	popup.shadow = {
		color  = {0, 0, 0, 120},
		offset = {0, 12},
		blur   = 32,
	}
	s.menu.highlight = MENU_HOVER
	s.menu.chevron = MUTED
	s.menu.shortcut.color = FAINT
	s.menu.separator = LINE
	s.menu.label.color = FAINT
	s.menu.icon = MUTED
	s.popover.surface.fill = CARD
	s.popover.surface.border = LINE
	s.popover.surface.shadow = popup.shadow
	s.dialog.scrim = {0, 0, 0, 115}
	s.dialog.panel.fill = CARD
	s.dialog.panel.border = LINE
	s.tooltip.surface.fill = RAISED
	s.tooltip.text.color = TEXT

	s.field.fill = SURFACE
	s.field.border = LINE
	s.field.focus_border = with_alpha(ACCENT, 0.6)
	s.field.ring = {}
	s.field.placeholder = FAINT
	s.field.caret = TEXT
	s.field.selection = SELECTION
	s.field.selection_unfocused = with_alpha(SELECTION, 0.5)

	s.scrollbar.thumb = {255, 255, 255, 30}
	s.scrollbar.thumb_hover = {255, 255, 255, 70}
	s.scrollbar.band = {255, 255, 255, 8}
	return s
}

// Icons: the designs' SVG strokes on a 24-unit grid, Lucide's style. Each is
// kept as its elements ("p:" a path, "c:" a circle, "r:" a rounded rect, "f:"
// a filled dot) and turned into markup drawn in the current color.

Icon :: enum u8 {
	Search,
	Plus,
	Chevron_Down,
	Chevron_Right,
	Board,
	Note,
	Note_Lines,
	Note_Bare,
	Folder,
	Sun,
	Check,
	Subtasks,
	Table,
	Expand,
	Close,
	More,
	Trash,
}

@(private = "file")
Icon_Def :: struct {
	svg:       string,
	round_cap: bool,
}

@(private = "file")
ICONS := [Icon]Icon_Def {
	.Search        = {"c:11 11 7;p:m20 20-3.5-3.5", true},
	.Plus          = {"p:M12 5v14M5 12h14", true},
	.Chevron_Down  = {"p:m6 9 6 6 6-6", true},
	.Chevron_Right = {"p:m9 6 6 6-6 6", true},
	.Board         = {"r:3 3 18 18 2;p:M8 7v7M12 7v4M16 7v9", false},
	.Note          = {
		"p:M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7z;p:M14 2v5h5M8 13h8M8 17h8M8 9h2",
		false,
	},
	.Note_Lines    = {"p:M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7z;p:M14 2v5h5M8 13h8M8 17h8", false},
	.Note_Bare     = {"p:M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7z", false},
	.Folder        = {
		"p:M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z",
		false,
	},
	.Sun           = {
		"c:12 12 4;p:M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M6.3 17.7l-1.4 1.4M19.1 4.9l-1.4 1.4",
		true,
	},
	.Check         = {"p:M5 12l5 5 9-10", true},
	.Subtasks      = {"p:M11 6h10M11 12h10M11 18h10M3 6l1.5 1.5L7 5M3 12l1.5 1.5L7 11", true},
	.Table         = {"r:3 3 18 18 2;p:M3 9h18M3 15h18M9 3v18", false},
	.Expand        = {"p:M15 3h6v6M9 21H3v-6M21 3l-7 7M3 21l7-7", true},
	.Close         = {"p:M6 6l12 12M18 6 6 18", true},
	.More          = {"f:5 12 1.5;f:12 12 1.5;f:19 12 1.5", false},
	.Trash         = {
		"p:M3 6h18M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6",
		true,
	},
}

@(private = "file")
icon_markup: map[[2]int]string

// icon_svg is an icon's markup with its strokes stroke_w units wide.
icon_svg :: proc(icon: Icon, stroke_w: f32 = 1.75) -> string {
	k := [2]int{int(icon), int(stroke_w * 100)}
	if s, ok := icon_markup[k]; ok do return s
	def := ICONS[icon]
	b := strings.builder_make()
	cap := def.round_cap ? "round" : "butt"
	fmt.sbprintf(
		&b,
		`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="%.2f" stroke-linecap="%s" stroke-linejoin="round">`,
		stroke_w,
		cap,
	)
	for el in strings.split(def.svg, ";", context.temp_allocator) {
		body := el[2:]
		switch el[0] {
		case 'p':
			fmt.sbprintf(&b, `<path d="%s"/>`, body)
		case 'c', 'f':
			n := strings.fields(body, context.temp_allocator)
			extra := el[0] == 'f' ? ` fill="currentColor" stroke="none"` : ""
			fmt.sbprintf(&b, `<circle cx="%s" cy="%s" r="%s"%s/>`, n[0], n[1], n[2], extra)
		case 'r':
			n := strings.fields(body, context.temp_allocator)
			fmt.sbprintf(&b, `<rect x="%s" y="%s" width="%s" height="%s" rx="%s"/>`, n[0], n[1], n[2], n[3], n[4])
		}
	}
	strings.write_string(&b, "</svg>")
	s := strings.to_string(b)
	icon_markup[k] = s
	return s
}

icon :: proc(icon: Icon, size: f32, color: Color, stroke_w: f32 = 1.75, key: u64 = 0, loc := #caller_location) {
	dui.svg(
		ui,
		icon_svg(icon, stroke_w),
		{width = dui.fixed(size), height = dui.fixed(size), color = color, key = key},
		loc,
	)
}

// The app icon's mark (assets/icon.svg) without its tile, in one color.
@(private = "file")
LOGO_SVG :: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="287 287 450 450" fill="currentColor"><path d="M297.8 287H521a10.8 10.8 0 0 1 10.8 10.8v91.8a10.8 10.8 0 0 1-10.8 10.8h-18a10.8 10.8 0 0 1-10.8-10.8v-52.2a10.8 10.8 0 0 0-10.8-10.8h-144a10.8 10.8 0 0 0-10.8 10.8v144a10.8 10.8 0 0 0 10.8 10.8h52.2a10.8 10.8 0 0 1 10.8 10.8v18a10.8 10.8 0 0 1-10.8 10.8h-91.8A10.8 10.8 0 0 1 287 521V297.8A10.8 10.8 0 0 1 297.8 287z"/><path d="M726.2 737H503a10.8 10.8 0 0 1-10.8-10.8v-91.8a10.8 10.8 0 0 1 10.8-10.8h18a10.8 10.8 0 0 1 10.8 10.8v52.2a10.8 10.8 0 0 0 10.8 10.8h144a10.8 10.8 0 0 0 10.8-10.8v-144a10.8 10.8 0 0 0-10.8-10.8h-52.2a10.8 10.8 0 0 1-10.8-10.8v-18a10.8 10.8 0 0 1 10.8-10.8h91.8A10.8 10.8 0 0 1 737 503v223.2a10.8 10.8 0 0 1-10.8 10.8z"/><rect x="440" y="440" width="144" height="144" rx="10.8"/></svg>`

logo :: proc(size: f32, color: Color) {
	dui.svg(ui, LOGO_SVG, {width = dui.fixed(size), height = dui.fixed(size), color = color})
}

// icon_button is a square button with an icon in its middle; it brightens
// under the pointer.
icon_button :: proc(
	ic: Icon,
	size: f32,
	box: f32,
	color: Color,
	label: string,
	stroke_w: f32 = 1.75,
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
			hover = {fill = RAISED},
			clickable = true,
			cursor = .Pointer,
			role = .Button,
			label = label,
			key = key,
		},
		loc,
	) {
		icon(ic, size, dui.here(ui).hovered ? TEXT : color, stroke_w)
	}
	return dui.interact(ui, ui.last_id)
}

Check_Size :: enum u8 {
	Default, // 16
	Small, // 14
	Search, // 13
	Page, // 22, a 2px border
}

// checkbox is a task's box; it says whether it was clicked. A box with
// active off only shows.
checkbox :: proc(
	done: bool,
	size := Check_Size.Default,
	active := true,
	key: u64 = 0,
	loc := #caller_location,
) -> bool {
	s, radius, border: f32 = 16, 5, 1.5
	switch size {
	case .Default:
	case .Small:
		s, radius = 14, 4
	case .Search:
		s, radius = 13, 4
	case .Page:
		s, radius, border = 22, 6, 2
	}
	b := dui.Box {
		width     = dui.fixed(s),
		height    = dui.fixed(s),
		radius    = radius,
		align     = .Center,
		justify   = .Center,
		clickable = active,
		cursor    = active ? .Pointer : .Default,
		role      = .Checkbox,
		label     = done ? "Done" : "Not done",
		key       = key,
	}
	if done {
		b.fill = GREEN
	} else {
		b.border = BOX
		b.border_width = border
		b.hover = {
			border = MUTED,
		}
	}
	if dui.box(ui, b, loc) {
		h := active && dui.here(ui).hovered
		cs := min(s * 0.69, 11 * s / 16 + 0.5)
		if done do icon(.Check, cs, BG, 3.5)
		else if h do icon(.Check, 11, with_alpha(MUTED, 0.6), 3)
	}
	return active && dui.interact(ui, ui.last_id).clicked
}

// pill is a small rounded label, such as a list's name with its color.
list_pill :: proc(label: string, tint: Tint, clickable := false, key: u64 = 0, loc := #caller_location) -> bool {
	if dui.row(
		ui,
		{
			height = dui.fixed(20),
			padding = {7, 0, 7, 0},
			gap = 6,
			align = .Center,
			radius = 5,
			fill = SURFACE,
			hover = clickable ? {fill = RAISED} : {},
			clickable = clickable,
			cursor = clickable ? .Pointer : .Default,
			key = key,
		},
		loc,
	) {
		dui.leaf(ui, {width = dui.fixed(6), height = dui.fixed(6), radius = 3, fill = TINTS[tint]})
		txt(label, 11.5, MUTED)
	}
	return clickable && dui.interact(ui, ui.last_id).clicked
}

Status_Kind :: enum u8 {
	Today,
	Open,
	Done,
}

status :: proc(s: Status_Kind) {
	label := s == .Today ? "Today" : s == .Open ? "Open" : "Done"
	if dui.row(ui, {gap = 6, align = .Center}) {
		dot := dui.Box {
			width  = dui.fixed(8),
			height = dui.fixed(8),
			radius = 4,
		}
		switch s {
		case .Today:
			dot.fill = with_alpha(ACCENT, 0.451)
			dot.border, dot.border_width = ACCENT, 1.5
		case .Open:
			dot.border, dot.border_width = MUTED, 1.5
		case .Done:
			dot.fill = GREEN
		}
		dui.leaf(ui, dot)
		txt(label, 13, TEXT, .Medium)
	}
}

// kbd is a key hint.
kbd :: proc(label: string, color, bg: Color, border: Color = {}) {
	if dui.box(
		ui,
		{padding = {5, 1, 5, 1}, radius = 4, fill = bg, border = border, border_width = border.a > 0 ? 1 : 0},
	) {
		txt(label, 11, color, .Medium)
	}
}

// section_label is an uppercase heading, as the sidebar and rails have.
section_label :: proc(label: string, color := FAINT) {
	txt(upper(label), 11, color, .Semibold, 1.45)
}

// add_row is a quiet "+ label" row that does something when clicked.
add_row :: proc(label: string, size: f32 = 13.5, key: u64 = 0, loc := #caller_location) -> bool {
	if dui.row(
		ui,
		{
			gap = 10,
			padding = {4, 5, 8, 5},
			align = .Center,
			clickable = true,
			cursor = .Pointer,
			role = .Button,
			label = label,
			key = key,
		},
		loc,
	) {
		c := dui.here(ui).hovered ? MUTED : FAINT
		icon(.Plus, 16, c, 2)
		txt(label, size, c, .Regular, 1.45)
	}
	return dui.interact(ui, ui.last_id).clicked
}
