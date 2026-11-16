package systemv2

// The small parts every screen is made of, sized and coloured as the
// designs' components are. Each draws at x and a vertical centre or top, and
// returns its width, so rows lay out by adding widths and gaps as flexbox does.

BG :: Color{0x0c, 0x0d, 0x10, 255}
SURFACE :: Color{0x13, 0x14, 0x19, 255}
CARD :: Color{0x1a, 0x1b, 0x21, 255}
RAISED :: Color{0x20, 0x22, 0x2a, 255}
MENU_HOVER :: Color{0x23, 0x25, 0x2d, 255}
LINE :: Color{0x26, 0x28, 0x2f, 255}
PEEK_LINE :: Color{0x1d, 0x1f, 0x25, 255}
PEEK_BG :: Color{0x0e, 0x0f, 0x12, 255}
TEXT :: Color{0xe8, 0xe9, 0xed, 255}
MUTED :: Color{0x8b, 0x8e, 0x99, 255}
FAINT :: Color{0x5d, 0x60, 0x69, 255}
BOX :: Color{0x5a, 0x5d, 0x67, 255}
ACCENT :: Color{0x8b, 0x7c, 0xf6, 255}
GREEN :: Color{0x3e, 0xcf, 0x8e, 255}
AMBER :: Color{0xf5, 0xa5, 0x24, 255}
LINK :: Color{0xc9, 0xc1, 0xff, 255}
HOVER :: Color{0x17, 0x18, 0x1e, 255}

// mid_text draws one line of s centred on cy, in a line box lh times its size.
mid_text :: proc(x, cy: f32, s: string, st: Style, lh: f32 = 1.2) -> f32 {
	return text(x, cy - lh * st.size / 2, s, st, lh) - x
}

Check_Size :: enum u8 {
	Default, // 16
	Small, // 14
	Mention, // 12
	Search, // 13
	Peek, // 20
	Page, // 22, a 2px border
}

// checkbox draws a task's box at x, centred on cy, and says whether it was
// clicked.
checkbox :: proc(cid: Id, x, cy: f32, done: bool, size: Check_Size = .Default) -> bool {
	s, radius, border: f32 = 16, 5, 1.5
	switch size {
	case .Default:
	case .Small:
		s, radius = 14, 4
	case .Mention:
		s, radius = 12, 4
	case .Search:
		s, radius = 13, 4
	case .Peek:
		s, radius = 20, 6
	case .Page:
		s, radius, border = 22, 6, 2
	}
	r := Rect{x, cy - s / 2, s, s}
	hit := Rect{r.x - 4, r.y - 4, r.width + 8, r.height + 8}
	c := cid != 0 && clicked(cid, hit)
	h := cid != 0 && ui.hot == cid
	if done {
		rrect(r, radius, GREEN)
		cs := min(s * 0.69, 11 * s / 16 + 0.5)
		draw_icon(.Check, x + (s - cs) / 2, cy - cs / 2, cs, cs, BG, 3.5)
	} else {
		stroke(r, radius, border, h ? MUTED : BOX)
		if h do draw_icon(.Check, x + (s - 11) / 2, cy - 5.5, 11, 11, with_alpha(MUTED, 0.6), 3)
	}
	return c
}

list_pill :: proc(x, y: f32, label: string, tint: Tint) -> f32 {
	st := style(.Regular, 11.5, MUTED)
	w := 7 + 6 + 5 + measure(label, st) + 7
	rrect({x, y, w, 20}, 5, SURFACE)
	circle({x + 10, y + 10}, 3, TINTS[tint])
	mid_text(x + 18, y + 10, label, st)
	return w
}

Status_Kind :: enum u8 {
	Today,
	Open,
	Done,
}

status :: proc(x, cy: f32, s: Status_Kind) -> f32 {
	label := s == .Today ? "Today" : s == .Open ? "Open" : "Done"
	r := Rect{x, cy - 4, 8, 8}
	switch s {
	case .Today:
		rrect(r, 4, with_alpha(ACCENT, 0.451))
		stroke(r, 4, 1.5, ACCENT)
	case .Open:
		stroke(r, 4, 1.5, MUTED)
	case .Done:
		rrect(r, 4, GREEN)
	}
	return 14 + mid_text(x + 14, cy, label, style(.Medium, 13, TEXT))
}

// kbd draws a key hint, its text 11px medium, padded 5 a side.
kbd :: proc(x, cy: f32, label: string, color: Color, bg: Color, border: Color = {}, pad_y: f32 = 1) -> f32 {
	st := style(.Medium, 11, color)
	w := measure(label, st) + 10
	h := 11 * 1.2 + pad_y * 2 + (border.a > 0 ? 2 : 0)
	r := Rect{x, cy - h / 2, w + (border.a > 0 ? 2 : 0), h}
	rrect(r, 4, bg)
	if border.a > 0 do stroke(r, 4, 1, border)
	mid_text(x + 5 + (border.a > 0 ? 1 : 0), cy, label, st)
	return r.width
}

// icon_button is a square hit area with an icon in its middle.
icon_button :: proc(bid: Id, r: Rect, icon: Icon, size: f32, color: Color, stroke_w: f32 = 1.75, radius: f32 = 6) -> bool {
	c := clicked(bid, r)
	if ui.hot == bid do rrect(r, radius, RAISED)
	draw_icon(icon, r.x + (r.width - size) / 2, r.y + (r.height - size) / 2, size, size, ui.hot == bid ? TEXT : color, stroke_w)
	return c
}

// section_label draws an uppercase heading the way the sidebar and the rails
// do: 11px semibold, spaced out.
section_label :: proc(x, y: f32, label: string, color := FAINT) -> f32 {
	return text(x, y, upper(label), style(.Semibold, 11, color, 0.88)) - x
}
