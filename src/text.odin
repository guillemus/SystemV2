package systemv2

import "core:strings"
import "core:unicode/utf8"

// Laying out text that wraps, and knowing where each character landed, so
// the same layout draws it, puts the caret and turns a click into a byte.
//
// A doc is source text split into paragraphs, one per line. With rich on, a
// line's start makes it a heading ("# "), a bullet ("- "), a quote ("> ") or
// an embed ("![[name]]"), and inside a line **bold**, `code` and [[links]]
// are styled. The marks themselves take no room, except on the paragraph
// being edited, where they show dimmed, the way Obsidian's live preview does.

Run :: struct {
	lo, hi: int,
	st:     Style,
	hidden: bool,
	mark:   bool,
	link:   bool,
	chip:   bool, // a link to a task, drawn as a mention chip
}

Chip :: struct {
	x0, x1: f32,
	line:   int,
	task:   Note_Id,
}

Placed :: struct {
	byte:  int,
	x, adv: f32,
	line:  i32,
	run:   i32,
	face:  Face,
	glyph: i32,
	r:     rune,
}

Text_Line :: struct {
	first, count: int, // chars
	y, h:         f32,
	base:         f32, // baseline, from the doc's top
	para:         int,
}

Para_Kind :: enum u8 {
	Text,
	Heading,
	Bullet,
	Quote,
	Embed,
}

Para :: struct {
	kind:        Para_Kind,
	lo, hi:      int, // the line in the source, without its newline
	body:        int, // where the text starts, after a prefix like "- "
	x, y, w, h:  f32, // the paragraph's box, from the doc's origin
	text_x:      f32,
	first_line:  int,
	line_count:  int,
	embed:       string,
	revealed:    bool,
}

Doc_Style :: struct {
	base:       Style,
	lh:         f32, // line height, times the size
	rich:       bool,
	wrap:       bool,
	strong:     Color, // bold text and bullets
	link_color: Color,
	heading:    Style,
	quote:      Color,
	chips:      bool, // links to tasks show as mention chips
}

Doc :: struct {
	src:    string,
	ds:     Doc_Style,
	width:  f32,
	chars:  [dynamic]Placed,
	lines:  [dynamic]Text_Line,
	paras:  [dynamic]Para,
	runs:   [dynamic]Run,
	chips:  [dynamic]Chip,
	height: f32,
	widest: f32,
}

plain :: proc(st: Style, lh: f32 = 1.2, wrap := true) -> Doc_Style {
	return {base = st, lh = lh, wrap = wrap}
}

// para_kind reads what a line is from how it starts.
para_kind :: proc(s: string) -> (Para_Kind, int, string) {
	if strings.has_prefix(s, "## ") do return .Heading, 3, ""
	if strings.has_prefix(s, "# ") do return .Heading, 2, ""
	if strings.has_prefix(s, "- ") || strings.has_prefix(s, "* ") do return .Bullet, 2, ""
	if strings.has_prefix(s, "> ") do return .Quote, 2, ""
	if strings.has_prefix(s, "![[") && strings.has_suffix(s, "]]") do return .Embed, len(s), s[3:len(s) - 2]
	return .Text, 0, ""
}

// layout lays src out width wide. Marks show in the paragraphs that overlap
// reveal (bytes), which is where the caret is.
layout :: proc(src: string, ds: Doc_Style, width: f32, reveal: [2]int = {-1, -1}) -> Doc {
	d := Doc {
		src    = src,
		ds     = ds,
		width  = width,
		chars  = make([dynamic]Placed, 0, len(src) + 1, context.temp_allocator),
		lines  = make([dynamic]Text_Line, 0, 8, context.temp_allocator),
		paras  = make([dynamic]Para, 0, 4, context.temp_allocator),
		runs   = make([dynamic]Run, 0, 8, context.temp_allocator),
		chips  = make([dynamic]Chip, 0, 0, context.temp_allocator),
	}

	y: f32 = 0
	lo := 0
	prev_kind := Para_Kind.Text
	for {
		hi := lo
		for hi < len(src) && src[hi] != '\n' do hi += 1
		p := Para {
			lo = lo,
			hi = hi,
		}
		line := src[lo:hi]
		pre := 0
		if ds.rich do p.kind, pre, p.embed = para_kind(line)
		p.body = lo + pre
		p.revealed = reveal[0] <= hi && reveal[1] >= lo && reveal[0] >= 0
		if p.kind == .Embed && p.revealed do p.kind = .Text

		st := ds.base
		lh := ds.lh * st.size
		pad_top, pad_bottom: f32
		indent: f32
		switch p.kind {
		case .Text, .Embed:
		case .Heading:
			st = ds.heading
			lh = ds.lh * ds.heading.size
			pad_top = len(d.paras) == 0 ? 0 : 30
			pad_bottom = 8
		case .Bullet:
			indent = 8 + measure("•", ds.base) + 10
			if prev_kind == .Bullet && len(d.paras) > 0 do pad_top = 3
		case .Quote:
			indent = 3 + 14
			pad_top, pad_bottom = 12 + 2, 2 + 12
			st.color = ds.quote
		}
		p.x = 0
		p.text_x = indent
		p.y = y
		p.w = width

		if p.kind == .Embed {
			p.h = embed_height(p.embed, width)
			p.first_line = len(d.lines)
			p.line_count = 0
		} else {
			y += pad_top
			place_para(&d, &p, st, lh, indent, y, width)
			y += f32(p.line_count) * lh + pad_bottom
			p.h = y - p.y
		}
		if p.kind == .Embed do y += p.h
		append(&d.paras, p)
		prev_kind = p.kind
		if hi >= len(src) do break
		lo = hi + 1
	}
	d.height = y
	return d
}

// single_star is a * on its own, not half of a **.
@(private = "file")
single_star :: proc(src: string, i, lo, hi: int) -> bool {
	return src[i] == '*' && !(i + 1 < hi && src[i + 1] == '*') && !(i > lo && src[i - 1] == '*')
}

@(private = "file")
next_single_star :: proc(src: string, from, lo, hi: int) -> bool {
	for j in from ..< hi do if single_star(src, j, lo, hi) && src[j - 1] != ' ' do return true
	return false
}

// place_para splits the paragraph's text into runs and places each character,
// wrapping at spaces.
@(private = "file")
place_para :: proc(d: ^Doc, p: ^Para, st: Style, lh: f32, indent, top, width: f32) {
	ds := d.ds
	src := d.src
	first_run := len(d.runs)

	mark_style := st
	mark_style.color = with_alpha(st.color, 0.45)
	mark_style.face = st.face == .Semibold || st.face == .Bold ? st.face : .Regular

	if p.body > p.lo do append(&d.runs, Run{lo = p.lo, hi = p.body, st = mark_style, hidden = !p.revealed, mark = true})

	// Inline marks: **bold**, *italic*, `code`, [[link]].
	bold, italic, code, link := false, false, false, false
	start := p.body
	i := p.body
	cur :: proc(st: Style, ds: Doc_Style, bold, italic, code, link: bool) -> Style {
		s := st
		if italic && !bold do s.face = .Italic
		if bold {
			s.face = .Semibold
			if ds.strong.a > 0 do s.color = ds.strong
		}
		if code do s.face = .Mono
		if link {
			s.color = ds.link_color
			s.underline = true
		}
		return s
	}
	emit :: proc(d: ^Doc, lo, hi: int, st: Style, link: bool) {
		if hi > lo do append(&d.runs, Run{lo = lo, hi = hi, st = st, link = link})
	}
	for ds.rich && i < p.hi {
		n := 0
		switch {
		case !code && i + 1 < p.hi && src[i] == '*' && src[i + 1] == '*' && (bold || strings.contains(src[i + 2:p.hi], "**")):
			n = 2
		case !code && single_star(src, i, p.body, p.hi) && (italic || (i + 1 < p.hi && src[i + 1] != ' ' && next_single_star(src, i + 1, p.body, p.hi))):
			n = 1
		case src[i] == '`' && (code || strings.contains(src[i + 1:p.hi], "`")):
			n = 1
		case !code && !link && i + 1 < p.hi && src[i] == '[' && src[i + 1] == '[' && strings.contains(src[i + 2:p.hi], "]]"):
			n = 2
		case !code && link && i + 1 < p.hi && src[i] == ']' && src[i + 1] == ']':
			n = 2
		}
		if n == 0 {
			i += 1
			continue
		}
		emit(d, start, i, cur(st, ds, bold, italic, code, link), link)
		switch src[i] {
		case '*':
			if n == 2 do bold = !bold
			else do italic = !italic
		case '`':
			code = !code
		case '[':
			link = true
		case ']':
			link = false
		}
		append(&d.runs, Run{lo = i, hi = i + n, st = mark_style, hidden = !p.revealed, mark = true})
		i += n
		start = i
	}
	emit(d, start, p.hi, cur(st, ds, bold, italic, code, link), link)
	if ds.chips {
		for &run in d.runs[first_run:] {
			if !run.link || run.hidden do continue
			t := find_by_title(src[run.lo:run.hi])
			if t != 0 && note(t).kind == .Task {
				run.chip = true
				run.st = style(.Medium, 13, TEXT)
			}
		}
	}

	// Place.
	p.first_line = len(d.lines)
	avail := width - indent
	line_first := len(d.chars)
	x: f32 = 0
	brk := -1
	new_line :: proc(d: ^Doc, first: int, top, lh: f32, st: Style, para: int) {
		y := top + f32(len(d.lines) - first) * lh
		append(&d.lines, Text_Line{first = len(d.chars), y = y, h = lh, base = y + baseline_in(st, lh), para = para})
	}
	para_index := len(d.paras)
	new_line(d, p.first_line, top, lh, st, para_index)

	for ri in first_run ..< len(d.runs) {
		run := d.runs[ri]
		sh: []Shaped
		if !run.hidden do sh = shape(src[run.lo:run.hi], run.st)
		gi := 0
		at := run.lo
		chip_at := -1
		if run.chip {
			x += 2
			append(&d.chips, Chip{x0 = indent + x, line = len(d.lines) - 1, task = find_by_title(src[run.lo:run.hi])})
			chip_at = len(d.chips) - 1
			x += 22
		}
		for at < run.hi {
			r, n := utf8.decode_rune_in_string(src[at:])
			face := run.st.face
			g: i32 = -1
			adv: f32 = 0
			first := true
			for gi < len(sh) && sh[gi].byte <= at - run.lo {
				if first {
					g, face = sh[gi].glyph, sh[gi].face
					first = false
				}
				adv += sh[gi].adv
				gi += 1
			}
			if ds.wrap && r != ' ' && x + adv > avail && x > 0 {
				ln := &d.lines[len(d.lines) - 1]
				if brk > ln.first && brk < len(d.chars) {
					// Move the word that overflows to a new line.
					shift := d.chars[brk].x - indent
					ln.count = brk - ln.first
					new_line(d, p.first_line, top, lh, st, para_index)
					d.lines[len(d.lines) - 1].first = brk
					for k in brk ..< len(d.chars) {
						d.chars[k].x -= shift
						d.chars[k].line = i32(len(d.lines) - 1)
					}
					x -= shift
				} else {
					ln.count = len(d.chars) - ln.first
					new_line(d, p.first_line, top, lh, st, para_index)
					x = 0
				}
				brk = -1
			}
			append(&d.chars, Placed{byte = at, x = indent + x, adv = adv, line = i32(len(d.lines) - 1), run = i32(ri), face = face, glyph = g, r = r})
			x += adv
			if r == ' ' && !run.hidden do brk = len(d.chars)
			at += n
		}
		if chip_at >= 0 {
			x += 8
			d.chips[chip_at].x1 = indent + x
		}
	}
	ln := &d.lines[len(d.lines) - 1]
	ln.count = len(d.chars) - ln.first
	p.line_count = len(d.lines) - p.first_line
	for li in p.first_line ..< len(d.lines) {
		l := d.lines[li]
		if l.count > 0 {
			c := d.chars[l.first + l.count - 1]
			d.widest = max(d.widest, c.x + c.adv)
		}
	}
	_ = line_first
}

// doc_draw draws d with its origin at x, y.
doc_draw :: proc(d: ^Doc, x, y: f32, draw_embeds := true) {
	clip := batch.clip
	for p in d.paras {
		if clip != {} && (y + p.y > clip.y + clip.height || y + p.y + p.h < clip.y) do continue
		switch p.kind {
		case .Embed:
			if draw_embeds do draw_embed(p.embed, x, y + p.y, p.w)
			continue
		case .Bullet:
			if p.line_count > 0 {
				l := d.lines[p.first_line]
				bullet := d.ds.base
				bullet.color = d.ds.strong.a > 0 ? d.ds.strong : d.ds.base.color
				if !p.revealed do draw_run(x + 8, y + l.base, "•", bullet)
			}
		case .Quote:
			fill({x, y + p.y + 12, 3, p.h - 24}, d.ds.link_color.a > 0 ? hex(0x8b7cf6) : d.ds.base.color)
		case .Text, .Heading:
		}
		for li in p.first_line ..< p.first_line + p.line_count {
			l := d.lines[li]
			if clip != {} && (y + l.y > clip.y + clip.height || y + l.y + l.h < clip.y) do continue
			for c in d.chips {
				if c.line != li do continue
				cr := Rect{x + c.x0, y + l.y + (l.h - 22) / 2, c.x1 - c.x0, 22}
				hv := contains(cr, plat.mouse)
				rrect(cr, 6, hv ? RAISED : SURFACE)
				checkbox(0, cr.x + 5, cr.y + 11, note(c.task).done, .Mention)
			}
			for ci in l.first ..< l.first + l.count {
				c := d.chars[ci]
				if c.adv == 0 || c.r == ' ' do continue
				st := d.runs[c.run].st
				base := l.base
				// A chip's label sits in its own line box, centred on the line.
				if d.runs[c.run].chip do base = l.y + l.h / 2 - st.size * 0.8 + baseline_in(st, st.size * 1.6)
				draw_glyph(c.face, c.glyph, x + c.x, y + base, st.size, st.color)
			}
			// Underlines, one per run per line.
			ci := l.first
			for ci < l.first + l.count {
				run := d.runs[d.chars[ci].run]
				cj := ci
				for cj < l.first + l.count && d.chars[cj].run == d.chars[ci].run do cj += 1
				if (run.st.underline || run.st.strike) && !run.hidden && !run.chip {
					x0 := d.chars[ci].x
					x1 := d.chars[cj - 1].x + d.chars[cj - 1].adv
					off, th := underline_at(run.st)
					if run.st.underline do fill({x + x0, snap(y + l.base + off), x1 - x0, th}, run.st.color)
					if run.st.strike do fill({x + x0, snap(y + l.base - strike_at(run.st)), x1 - x0, th}, run.st.color)
				}
				ci = cj
			}
		}
	}
}

// char_index finds the first placed character at or after byte b.
char_index :: proc(d: ^Doc, b: int) -> int {
	lo, hi := 0, len(d.chars)
	for lo < hi {
		m := (lo + hi) / 2
		if d.chars[m].byte < b do lo = m + 1
		else do hi = m
	}
	return lo
}

para_of :: proc(d: ^Doc, b: int) -> int {
	for p, i in d.paras do if b <= p.hi do return i
	return len(d.paras) - 1
}

// caret_at gives where the caret before byte b stands: its x and its line.
caret_at :: proc(d: ^Doc, b: int) -> (x: f32, line: int) {
	pi := para_of(d, b)
	p := d.paras[pi]
	if p.line_count == 0 do return 0, -1
	ci := char_index(d, b)
	if ci < len(d.chars) && d.chars[ci].byte == b && b < p.hi {
		c := d.chars[ci]
		return c.x, int(c.line)
	}
	// At the end of the paragraph: after its last character.
	last := p.first_line + p.line_count - 1
	l := d.lines[last]
	if l.count == 0 do return p.text_x, last
	c := d.chars[l.first + l.count - 1]
	return c.x + c.adv, last
}

// line_at finds the line nearest y.
line_at :: proc(d: ^Doc, y: f32) -> int {
	best, bd := -1, f32(1e9)
	for l, i in d.lines {
		if y >= l.y && y < l.y + l.h do return i
		dist := min(abs(y - l.y), abs(y - (l.y + l.h)))
		if dist < bd {
			best, bd = i, dist
		}
	}
	return best
}

// hit turns a point (from the doc's origin) into the byte the caret goes to.
hit :: proc(d: ^Doc, p: Vec2) -> int {
	// An embed is picked whole, from its start.
	for pa in d.paras {
		if pa.kind == .Embed && p.y >= pa.y && p.y < pa.y + pa.h do return p.x < pa.w / 2 ? pa.lo : pa.hi
	}
	li := line_at(d, p.y)
	if li < 0 do return 0
	return hit_line(d, li, p.x)
}

hit_line :: proc(d: ^Doc, li: int, x: f32) -> int {
	l := d.lines[li]
	pa := d.paras[l.para]
	for ci in l.first ..< l.first + l.count {
		c := d.chars[ci]
		if c.adv == 0 do continue
		if x < c.x + c.adv / 2 do return c.byte
	}
	last_line := li == pa.first_line + pa.line_count - 1
	if last_line || l.count == 0 do return pa.hi
	return d.chars[l.first + l.count - 1].byte
}

// line_span gives the bytes a visual line covers.
line_span :: proc(d: ^Doc, li: int) -> (lo, hi: int) {
	l := d.lines[li]
	pa := d.paras[l.para]
	lo = l.count > 0 ? d.chars[l.first].byte : pa.hi
	if li == pa.first_line do lo = pa.lo
	if li == pa.first_line + pa.line_count - 1 do hi = pa.hi
	else do hi = d.chars[l.first + l.count - 1].byte
	return
}

// text_block draws s wrapped to w from top, returning its height.
text_block :: proc(x, top, w: f32, s: string, st: Style, lh: f32 = 1.2) -> f32 {
	d := layout(s, plain(st, lh), w)
	doc_draw(&d, x, top)
	return d.height
}

text_height :: proc(w: f32, s: string, st: Style, lh: f32 = 1.2) -> f32 {
	d := layout(s, plain(st, lh), w)
	return d.height
}

// link_at finds the link under p (from the doc's origin), giving its title.
link_at :: proc(d: ^Doc, p: Vec2) -> (string, bool) {
	li := line_at(d, p.y)
	if li < 0 do return "", false
	l := d.lines[li]
	if p.y < l.y || p.y >= l.y + l.h do return "", false
	for c in d.chips {
		if c.line == li && p.x >= c.x0 && p.x < c.x1 do return note(c.task).title, true
	}
	for ci in l.first ..< l.first + l.count {
		c := d.chars[ci]
		run := d.runs[c.run]
		if run.link && !run.hidden && p.x >= c.x && p.x < c.x + c.adv do return d.src[run.lo:run.hi], true
	}
	return "", false
}

// text_centered draws s wrapped to w with each line centred, as
// text-align: center does, and returns its height.
text_centered :: proc(x, top, w: f32, s: string, st: Style, lh: f32 = 1.2) -> f32 {
	d := layout(s, plain(st, lh), w)
	for l, li in d.lines {
		lo, hi := line_span(&d, li)
		line := strings.trim_space(s[lo:hi])
		draw_run(x + (w - measure(line, st)) / 2, top + l.base, line, st)
	}
	return d.height
}
