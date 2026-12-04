package systemv2

import "core:strings"
import "libs:dui"

// Text editing. Every editable text is a dui text area. A rich one (lines
// of the day, page bodies) shows its marks styled while nobody edits it,
// and its plain source while focused. A key hook hands the keys an outline
// cares about (arrows at the edges, Tab, Enter, Backspace at the start) to
// whoever drew the field, instead of the field acting on them.

Rich :: enum u8 {
	None,
	Line, // **bold**, *italic*, `code`, [[links]]
	Page, // and also # headings, - bullets and > quotes
}

Ed_Look :: struct {
	size:        f32,
	color:       Color,
	w:           W,
	lh:          f32,
	placeholder: string,
	place_color: Color,
	rich:        Rich,
	multiline:   bool, // Enter makes a new line instead of submitting
	nav:         bool, // an outline row: arrows, Tab and Backspace go to the caller
	strike:      bool,
	width:       dui.Size,
	key:         u64,
}

Ed :: struct {
	id:                     Id,
	text:                   string,
	changed:                bool,
	submitted:              bool, // Enter, on a field that isn't multiline
	cancelled:              bool, // Escape
	focused:                bool,
	up, down:               bool, // arrows past the first or last line
	shift_up, shift_down:   bool,
	alt_up, alt_down:       bool, // Alt-Shift and an arrow
	tab, shift_tab:         bool,
	shift_enter, cmd_enter: bool,
	backspace_empty:        bool,
	backspace_start:        bool, // with the caret at the start of a field with text
	link:                   string, // a link was clicked, to this title
	rect:                   Rect,
}

@(private = "file")
Field_Buf :: struct {
	b:     strings.Builder,
	frame: u64,
}

@(private = "file")
Hook :: struct {
	fid:  Id,
	look: Ed_Look,
	out:  ^Ed,
	b:    ^strings.Builder,
}

Link_Suggest :: struct {
	field: Id, // the field it's open on, 0 for none
	from:  int, // where the title starts, just after [[
	items: [dynamic]Note_Id,
	at:    int,
	query: string,
	pick:  Note_Id,
	shut:  int, // Escape closed it with the caret here
}

Editing :: struct {
	bufs:     map[Id]Field_Buf,
	want:     Id, // a field to focus as it's drawn
	want_lo:  int,
	want_hi:  int, // -1 for the end
	want_n:   int,
	hook:     Hook,
	wrap:     string, // marks to put around the selection
	link:     Link_Suggest,
	link_hit: string, // a link clicked in a rich view this frame
}

eds: Editing

// focus_field focuses fid as it's next drawn, with the caret at byte at (-1
// for the end), or with everything selected.
focus_field :: proc(fid: Id, at := -1, all := false) {
	eds.want = fid
	eds.want_lo, eds.want_hi = at, at
	if all do eds.want_lo, eds.want_hi = 0, -1
	eds.want_n = 0
}

blur_field :: proc() {
	eds.want = 0
	dui.blur(ui)
}

focused :: proc(fid: Id) -> bool {
	return fid != 0 && (ui.focus == fid || eds.want == fid)
}

// editing_id is the field being edited, or about to be.
editing_id :: proc() -> Id {
	if eds.want != 0 do return eds.want
	if ui.focus in eds.bufs do return ui.focus
	return 0
}

caret_of :: proc(fid: Id) -> int {
	if fid == eds.want do return eds.want_lo
	_, hi := dui.field_selection(ui, fid)
	return hi
}

// edit_set replaces a field's text, for a caller that took it, as the
// composer does on Enter.
edit_set :: proc(fid: Id, text: string) {
	fb, ok := &eds.bufs[fid]
	if !ok do return
	strings.builder_reset(&fb.b)
	strings.write_string(&fb.b, text)
	dui.set_field_selection(ui, fid, len(text), len(text))
}

edit_end_frame :: proc() {
	if eds.want != 0 {
		eds.want_n += 1
		if eds.want_n > 4 do eds.want = 0
	}
	if ui.frame % 120 != 0 do return
	stale := make([dynamic]Id, context.temp_allocator)
	for k, fb in eds.bufs do if fb.frame + 120 < ui.frame && k != ui.focus do append(&stale, k)
	for k in stale {
		fb := eds.bufs[k]
		strings.builder_destroy(&fb.b)
		delete_key(&eds.bufs, k)
	}
}

@(private = "file")
field_style :: proc(look: Ed_Look) -> dui.Field_Style {
	st := ui.styles.field
	st.height = 0
	st.padding = {}
	st.radius = 0
	st.border_width = 0
	st.fill, st.border, st.hover_fill, st.hover_border, st.focus_fill, st.focus_border, st.ring =
		{}, {}, {}, {}, {}, {}, {}
	st.ring_spread = 0
	st.text = ts(look.size, look.color, look.w, look.lh == 0 ? 1.2 : look.lh)
	st.placeholder = look.place_color.a > 0 ? look.place_color : FAINT
	st.caret = TEXT
	st.selection_pad = 0
	return st
}

// edit_field draws fid's text and edits it when focused. The caller writes
// changed text back.
edit_field :: proc(fid: Id, text: string, look: Ed_Look, loc := #caller_location) -> Ed {
	r := Ed {
		id   = fid,
		text = text,
	}
	look := look
	if look.lh == 0 do look.lh = 1.2
	if look.width == {} do look.width = dui.grow()

	if look.rich != .None && !focused(fid) {
		clicked: bool
		r.rect, clicked = rich_view(text, look, u64(fid))
		if eds.link_hit != "" {
			r.link = eds.link_hit
			eds.link_hit = ""
		} else if clicked {
			focus_field(fid)
		}
		return r
	}

	fb, ok := &eds.bufs[fid]
	if !ok {
		eds.bufs[fid] = {}
		fb = &eds.bufs[fid]
		strings.builder_init(&fb.b)
	}
	fb.frame = ui.frame
	if ui.focus != fid || eds.want == fid {
		if strings.to_string(fb.b) != text {
			strings.builder_reset(&fb.b)
			strings.write_string(&fb.b, text)
		}
	}

	eds.hook = {fid, look, &r, &fb.b}
	st := field_style(look)
	res := dui.text_area(
		ui,
		&fb.b,
		{
			id = fid,
			rows = 1,
			max_rows = 1 << 20,
			borderless = true,
			style = &st,
			placeholder = look.placeholder,
			width = look.width,
			key_hook = ed_hook,
			hook_data = &eds.hook,
			paste_hook = look.multiline ? nil : one_line_paste,
			substitutions = .Off,
		},
		loc,
	)
	eds.hook = {}
	r.rect = res.rect
	r.focused = ui.focus == fid

	if eds.want == fid {
		n := len(fb.b.buf)
		lo := eds.want_lo < 0 ? n : min(eds.want_lo, n)
		hi := eds.want_hi < 0 ? n : min(eds.want_hi, n)
		dui.set_field_selection(ui, fid, lo, hi)
		if r.focused do eds.want = 0
		else do dui.focus(ui, fid)
	}

	if r.focused && eds.wrap != "" {
		wrap_marks(fid, &fb.b, eds.wrap)
		eds.wrap = ""
	}
	if r.focused && look.rich != .None {
		if eds.link.pick != 0 && eds.link.field == fid do link_pick(fid, &fb.b, eds.link.pick)
		eds.link.pick = 0
		link_query(fid, strings.to_string(fb.b))
		if eds.link.field == fid do link_suggest_draw(fid, &fb.b, r.rect)
	}
	r.text = strings.to_string(fb.b)
	r.changed = r.text != text
	if r.cancelled do blur_field()
	return r
}

@(private = "file")
one_line_paste :: proc(data: rawptr, text: string) -> (string, bool) {
	if !strings.contains_any(text, "\r\n") do return "", false
	s, _ := strings.replace_all(text, "\r\n", " ", context.temp_allocator)
	s, _ = strings.replace_all(s, "\n", " ", context.temp_allocator)
	return s, true
}

@(private = "file")
ed_hook :: proc(data: rawptr, k: dui.Key, mods: dui.Mods) -> bool {
	h := (^Hook)(data)
	r := h.out
	text := strings.to_string(h.b^)
	lo, hi := dui.field_selection(ui, h.fid)
	m := mods & {.Shift, .Cmd, .Alt, .Ctrl}

	if eds.link.field == h.fid && len(eds.link.items) > 0 {
		n := len(eds.link.items)
		switch {
		case (k == .Down && (m == {} || m == {.Ctrl})) || (k == .N && m == {.Ctrl}):
			eds.link.at = (eds.link.at + 1) % n
			return true
		case (k == .Up && (m == {} || m == {.Ctrl})) || (k == .P && m == {.Ctrl}):
			eds.link.at = (eds.link.at + n - 1) % n
			return true
		case (k == .Enter || k == .Tab) && m == {}:
			eds.link.pick = eds.link.items[eds.link.at]
			return true
		case k == .Escape && m == {}:
			eds.link.field = 0
			eds.link.shut = hi
			return true
		}
	}

	#partial switch k {
	case .Enter:
		switch {
		case m == {.Cmd}:
			r.cmd_enter = true
			return true
		case m == {.Shift} && !h.look.multiline:
			r.shift_enter = true
			return true
		case m == {} && !h.look.multiline:
			r.submitted = true
			return true
		}
	case .Escape:
		if m == {} {
			r.cancelled = true
			return true
		}
	case .Tab:
		if !h.look.nav do break
		if m == {} {
			r.tab = true
			return true
		}
		if m == {.Shift} {
			r.shift_tab = true
			return true
		}
	case .Backspace:
		if !h.look.nav || m != {} do break
		if len(text) == 0 {
			r.backspace_empty = true
			return true
		}
		if lo == 0 && hi == 0 {
			r.backspace_start = true
			return true
		}
	case .Up, .Down:
		up := k == .Up
		if !h.look.nav do break
		if m == {.Alt, .Shift} {
			if up do r.alt_up = true
			else do r.alt_down = true
			return true
		}
		if m != {} && m != {.Shift} do break
		edge := up ? hi == 0 : lo == len(text)
		// A row on one line leaves at once, wherever its caret is.
		rect := dui.interact(ui, h.fid).rect
		if !strings.contains(text, "\n") && rect.h < h.look.size * h.look.lh * 1.5 do edge = true
		if !edge do break
		switch {
		case m == {.Shift} && up:
			r.shift_up = true
		case m == {.Shift}:
			r.shift_down = true
		case up:
			r.up = true
		case:
			r.down = true
		}
		return true
	case .B, .I:
		if m == {.Cmd} && h.look.rich != .None {
			eds.wrap = k == .B ? "**" : "*"
			return true
		}
	}
	return false
}

// wrap_marks puts mark around the selection, or takes it off when it's
// already there; with nothing selected the caret lands between the two.
@(private = "file")
wrap_marks :: proc(fid: Id, b: ^strings.Builder, mark: string) {
	s := strings.clone(strings.to_string(b^), context.temp_allocator)
	lo, hi := dui.field_selection(ui, fid)
	n := len(mark)
	out: string
	a, c: int
	if lo >= n &&
	   hi + n <= len(s) &&
	   s[lo - n:lo] == mark &&
	   s[hi:hi + n] == mark &&
	   (n == 2 || !(lo >= 2 && s[lo - 2] == '*')) {
		out = strings.concatenate({s[:lo - n], s[lo:hi], s[hi + n:]}, context.temp_allocator)
		a, c = lo - n, hi - n
	} else {
		out = strings.concatenate({s[:lo], mark, s[lo:hi], mark, s[hi:]}, context.temp_allocator)
		a, c = lo + n, hi + n
	}
	strings.builder_reset(b)
	strings.write_string(b, out)
	dui.set_field_selection(ui, fid, a, c)
}

// para_range is the line around byte at.
para_range :: proc(s: string, at: int) -> (lo, hi: int) {
	lo, hi = at, at
	for lo > 0 && s[lo - 1] != '\n' do lo -= 1
	for hi < len(s) && s[hi] != '\n' do hi += 1
	return
}

Para_Kind :: enum u8 {
	Text,
	Heading,
	Bullet,
	Quote,
}

// para_kind reads what a line is from how it starts.
para_kind :: proc(s: string) -> (Para_Kind, int, string) {
	if strings.has_prefix(s, "## ") do return .Heading, 3, ""
	if strings.has_prefix(s, "# ") do return .Heading, 2, ""
	if strings.has_prefix(s, "- ") || strings.has_prefix(s, "* ") do return .Bullet, 2, ""
	if strings.has_prefix(s, "> ") do return .Quote, 2, ""
	return .Text, 0, ""
}

// Rich views: the text as it reads, marks taken out.

@(private = "file")
Piece :: struct {
	span: dui.Span,
	link: string,
}

// inline_pieces splits a line into styled runs: **bold**, *italic*,
// `code` and [[links]], links to tasks as chips.
@(private = "file")
inline_pieces :: proc(s: string, base: dui.Text_Style) -> []Piece {
	out := make([dynamic]Piece, context.temp_allocator)
	bold, italic, code := false, false, false
	start := 0
	cur :: proc(base: dui.Text_Style, bold, italic, code: bool) -> dui.Text_Style {
		st := base
		if bold {
			st.weight = .Bold
			st.color = TEXT
		}
		if italic do st.italic = true
		if code do st.mono = true
		return st
	}
	emit :: proc(out: ^[dynamic]Piece, s: string, st: dui.Text_Style, code: bool) {
		if s == "" do return
		append(out, Piece{span = {text = s, style = st, fill = code ? RAISED : {}}})
	}
	i := 0
	for i < len(s) {
		switch {
		case !code && strings.has_prefix(s[i:], "[[") && strings.contains(s[i + 2:], "]]"):
			emit(&out, s[start:i], cur(base, bold, italic, code), code)
			end := i + 2 + strings.index(s[i + 2:], "]]")
			title := s[i + 2:end]
			st := cur(base, bold, italic, false)
			st.color = LINK
			t := find_by_title(title)
			chip := t != 0 && note(t).kind == .Task
			append(
				&out,
				Piece {
					span = {
						text = title,
						style = st,
						fill = chip ? with_alpha(ACCENT, 0.16) : {},
						underline = chip ? {} : with_alpha(LINK, 0.4),
					},
					link = title,
				},
			)
			i = end + 2
			start = i
		case s[i] == '`':
			emit(&out, s[start:i], cur(base, bold, italic, code), code)
			code = !code
			i += 1
			start = i
		case !code && strings.has_prefix(s[i:], "**"):
			emit(&out, s[start:i], cur(base, bold, italic, code), code)
			bold = !bold
			i += 2
			start = i
		case !code &&
		     s[i] == '*' &&
		     (italic || (i + 1 < len(s) && s[i + 1] != ' ' && strings.contains(s[i + 1:], "*"))):
			emit(&out, s[start:i], cur(base, bold, italic, code), code)
			italic = !italic
			i += 1
			start = i
		case:
			i += 1
		}
	}
	emit(&out, s[start:], cur(base, bold, italic, code), code)
	return out[:]
}

// rich_view draws src as it reads and says whether it was clicked; a click
// on a link sets eds.link_hit instead.
rich_view :: proc(src: string, look: Ed_Look, key: u64) -> (Rect, bool) {
	if dui.column(ui, {width = look.width, clickable = true, cursor = .Text, key = key}) {
		base := ts(look.size, look.color, look.w, look.lh)
		if src == "" {
			pc := look.place_color.a > 0 ? look.place_color : FAINT
			txt(look.placeholder, look.size, pc, look.w, look.lh, width = dui.grow(), wrap = true)
		}
		lo := 0
		prev := Para_Kind.Text
		for first := true; lo <= len(src) && src != ""; first = false {
			hi := lo
			for hi < len(src) && src[hi] != '\n' do hi += 1
			line := src[lo:hi]
			kind, pre := Para_Kind.Text, 0
			if look.rich == .Page do kind, pre, _ = para_kind(line)
			rich_para(line[pre:], kind, base, look, first, prev)
			prev = kind
			if hi >= len(src) do break
			lo = hi + 1
		}
	}
	res := dui.interact(ui, ui.last_id)
	return res.rect, res.clicked
}

@(private = "file")
rich_para :: proc(body: string, kind: Para_Kind, base: dui.Text_Style, look: Ed_Look, first: bool, prev: Para_Kind) {
	st := base
	switch kind {
	case .Text:
		rich_line(body, st, look.strike)
	case .Heading:
		if !first do dui.gap(ui, 30)
		rich_line(body, ts(20, TEXT, .Semibold, 1.65), false)
		dui.gap(ui, 8)
	case .Bullet:
		if prev == .Bullet do dui.gap(ui, 3)
		if dui.row(ui, {width = dui.grow(), gap = 10, padding = {8, 0, 0, 0}}) {
			txt("•", st.size, TEXT, .Regular, st.line_height / st.size)
			rich_line(body, st, false)
		}
	case .Quote:
		dui.gap(ui, 14)
		if dui.row(ui, {width = dui.grow(), gap = 14}) {
			dui.leaf(ui, {width = dui.fixed(3), height = dui.grow(), radius = 1.5, fill = LINE})
			st.color = MUTED
			rich_line(body, st, false)
		}
		dui.gap(ui, 14)
	}
}

@(private = "file")
rich_line :: proc(body: string, st: dui.Text_Style, strike: bool) {
	pieces := inline_pieces(body, st)
	if len(pieces) == 0 {
		dui.gap(ui, st.line_height)
		return
	}
	has_link := false
	for p in pieces do if p.link != "" do has_link = true
	if !has_link {
		spans := make([]dui.Span, len(pieces), context.temp_allocator)
		for p, i in pieces do spans[i] = p.span
		if strike {
			if dui.box(ui, {}) {
				dui.rich_text(ui, spans, {size = st.size, line_height = st.line_height, width = dui.fit()})
				dui.leaf(
					ui,
					{
						position = .Absolute,
						anchor = {0, 0.55},
						pivot = {0, 0.5},
						width = dui.grow(),
						height = dui.fixed(1.2),
						fill = st.color,
					},
				)
			}
			return
		}
		dui.rich_text(ui, spans, {size = st.size, line_height = st.line_height, width = dui.grow()})
		return
	}
	// Links take their own clicks, so the line is laid out a word at a time.
	if dui.row(ui, {width = dui.grow(), wrap = true}) {
		for p, pi in pieces {
			if p.link != "" {
				if dui.box(
					ui,
					{
						radius = 4,
						padding = p.span.fill.a > 0 ? {4, 0, 4, 0} : {},
						fill = p.span.fill,
						hover = {fill = with_alpha(ACCENT, 0.24)},
						clickable = true,
						cursor = .Pointer,
						role = .Link,
						label = p.link,
						key = u64(pi),
					},
				) {
					sp := p.span
					sp.fill = {}
					dui.rich_text(ui, {sp}, {size = st.size, line_height = st.line_height, nowrap = true})
				}
				if dui.interact(ui, ui.last_id).clicked do eds.link_hit = p.link
				continue
			}
			rest := p.span.text
			for w := 0; rest != ""; w += 1 {
				j := strings.index_byte(rest, ' ')
				word := j < 0 ? rest : rest[:j + 1]
				rest = rest[len(word):]
				sp := p.span
				sp.text = word
				dui.rich_text(
					ui,
					{sp},
					{size = st.size, line_height = st.line_height, nowrap = true, key = u64(pi * 4096 + w)},
				)
			}
		}
	}
}

// Typing [[ in a rich field offers the notes and tasks it could link to,
// narrowed as the title is typed; Enter or Tab puts the pick in, closed.

@(private = "file")
link_query :: proc(fid: Id, s: string) {
	lo, hi := dui.field_selection(ui, fid)
	if eds.link.field == fid do eds.link.field = 0
	if lo != hi || hi > len(s) do return
	pl, _ := para_range(s, lo)
	open := strings.last_index(s[pl:lo], "[[")
	if open < 0 do return
	from := pl + open + 2
	q := s[from:lo]
	if strings.contains(q, "]]") || len(q) > 60 do return
	if eds.link.shut == lo && eds.link.from == from do return
	if q != eds.link.query || eds.link.from != from {
		eds.link.at = 0
		eds.link.shut = -1
		delete(eds.link.query)
		eds.link.query = strings.clone(q)
	}
	eds.link.from = from
	clear(&eds.link.items)
	link_matches(q, &eds.link.items, 7)
	if len(eds.link.items) == 0 do return
	eds.link.at = clamp(eds.link.at, 0, len(eds.link.items) - 1)
	eds.link.field = fid
}

@(private = "file")
link_pick :: proc(fid: Id, b: ^strings.Builder, nid: Note_Id) {
	s := strings.clone(strings.to_string(b^), context.temp_allocator)
	_, end := dui.field_selection(ui, fid)
	from := min(eds.link.from, end)
	close := strings.has_prefix(s[end:], "]]")
	title := note(nid).title
	out := strings.concatenate({s[:from], title, close ? "" : "]]", s[end:]}, context.temp_allocator)
	strings.builder_reset(b)
	strings.write_string(b, out)
	at := from + len(title) + 2
	dui.set_field_selection(ui, fid, at, at)
	eds.link.field = 0
	eds.link.shut = at
}

// link_matches finds what a link could point to: notes and boards, then
// open tasks, then done ones; titles that start with q first.
link_matches :: proc(q: string, out: ^[dynamic]Note_Id, limit: int) {
	ql := strings.to_lower(q, context.temp_allocator)
	pass :: proc(ql: string, out: ^[dynamic]Note_Id, limit: int, prefix: bool) {
		for want in 0 ..< 3 {
			for &n, i in db.notes {
				if len(out) >= limit do return
				if i == 0 || n.deleted || n.title == "" || n.kind == .List do continue
				group := n.kind == .Task ? (n.done ? 2 : 1) : 0
				if group != want do continue
				tl := strings.to_lower(n.title, context.temp_allocator)
				hit := prefix ? strings.has_prefix(tl, ql) : (strings.contains(tl, ql) && !strings.has_prefix(tl, ql))
				if hit do append(out, Note_Id(i))
			}
		}
	}
	pass(ql, out, limit, true)
	pass(ql, out, limit, false)
}

@(private = "file")
link_suggest_draw :: proc(fid: Id, b: ^strings.Builder, at: Rect) {
	anchor := dui.Anchor {
		mode   = .Rect,
		rect   = at,
		side   = .Bottom,
		align  = .Start,
		offset = 6,
	}
	panel := dui.Box {
		width = dui.fixed(340),
		padding = dui.all(6),
		radius = 10,
		fill = CARD,
		border = LINE,
		border_width = 1,
		shadow = {color = {0, 0, 0, 110}, offset = {0, 12}, blur = 32},
	}
	if dui.layer(ui, {anchor = anchor, keep_focus = true, box = panel}) {
		for nid, i in eds.link.items {
			n := note(nid)
			if dui.row(
				ui,
				{
					width = dui.grow(),
					height = dui.fixed(32),
					padding = {10, 0, 10, 0},
					gap = 9,
					align = .Center,
					radius = 6,
					fill = i == eds.link.at ? MENU_HOVER : {},
					clickable = true,
					cursor = .Pointer,
					key = u64(nid),
				},
			) {
				switch n.kind {
				case .Task:
					checkbox(n.done, .Search, false)
				case .Board:
					icon(.Board, 15, MUTED)
				case .Page, .List:
					icon(.Note, 15, MUTED)
				}
				txt(n.title, 13.5, TEXT, width = dui.grow())
				loc := ""
				if n.kind == .Task {
					if _, l := board_of(nid); l != 0 do loc = note(l).title
				} else if n.parent != 0 {
					loc = note(n.parent).title
				}
				if loc != "" do txt(loc, 12, FAINT, width = dui.fit(0, 120))
			}
			res := dui.interact(ui, ui.last_id)
			if res.hovered && dui.pointer_moved(ui) do eds.link.at = i
			if res.clicked {
				link_pick(fid, b, nid)
				return
			}
		}
	}
}

// field_text is what a field holds now, while it's edited.
field_text :: proc(fid: Id) -> (string, bool) {
	fb, ok := &eds.bufs[fid]
	if !ok do return "", false
	return strings.to_string(fb.b), true
}
