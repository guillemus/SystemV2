package systemv2

import "core:c"
import "core:hash"
import "core:math"
import "core:strings"
import "core:unicode/utf8"

// Text as Designobo's canvas draws it, so screens match the designs: HarfBuzz
// shapes it (kerning and all), FreeType rasterizes each glyph unhinted from
// its outline at the exact device size, in four horizontal subpixel
// positions, sizes are CSS sizes (the em square), and a line box puts its
// baseline where Blink does.

Face :: enum u8 {
	Regular,
	Medium,
	Semibold,
	Bold,
	Italic, // Inter Medium Italic, the only italic the designs use
	Mono,
}

FONT_DATA := [Face][]u8 {
	.Regular  = #load("../assets/fonts/Inter-Regular.ttf"),
	.Medium   = #load("../assets/fonts/Inter-Medium.ttf"),
	.Semibold = #load("../assets/fonts/Inter-SemiBold.ttf"),
	.Bold     = #load("../assets/fonts/Inter-Bold.ttf"),
	.Italic   = #load("../assets/fonts/Inter-MediumItalic.ttf"),
	.Mono     = #load("../assets/fonts/JetBrainsMono-Regular.ttf"),
}

Font :: struct {
	face:     FT_Face,
	hb:       Hb_Font,
	inv_upem: f32,
	ascent:   f32, // in ems
	descent:  f32, // in ems, positive
	ul_pos:   f32, // underline, below the baseline, in ems
	ul_thick: f32,
	has:      map[rune]bool,
}

fonts: [Face]Font
ft_lib: FT_Library
hb_buf: Hb_Buffer
latin: u32

Glyph_Key :: struct {
	face:  Face,
	glyph: i32,
	px:    u16, // size in quarter device pixels
	bin:   u8, // subpixel position, in quarters
}

Glyph_Slot :: struct {
	rec: Rect, // in the atlas
	off: Vec2, // from the pen on the baseline to the bitmap's corner, device px
}

glyph_cache: map[Glyph_Key]Glyph_Slot

SUBPIXEL_BINS :: 4

font_init :: proc() {
	if FT_Init_FreeType(&ft_lib) != 0 do die("FT_Init_FreeType")
	hb_buf = hb_buffer_create()
	latin = hb_script_from_iso15924_tag(hb_tag("Latn"))
	for &f, face in fonts {
		data := FONT_DATA[face]
		if FT_New_Memory_Face(ft_lib, raw_data(data), c.long(len(data)), 0, &f.face) != 0 do die("FT_New_Memory_Face")
		blob := hb_blob_create(raw_data(data), c.uint(len(data)), HB_MEMORY_MODE_READONLY, nil, nil)
		f.hb = hb_font_create(hb_face_create(blob, 0))
		f.inv_upem = 1 / f32(f.face.units_per_em)
		f.ascent = f32(f.face.ascender) * f.inv_upem
		f.descent = f32(-f.face.descender) * f.inv_upem
		f.ul_pos = -f32(f.face.underline_position) * f.inv_upem
		f.ul_thick = f32(f.face.underline_thickness) * f.inv_upem
	}
}

@(private = "file")
has_glyph :: proc(face: Face, r: rune) -> bool {
	f := &fonts[face]
	if v, ok := f.has[r]; ok do return v
	g: u32
	v := bool(hb_font_get_nominal_glyph(f.hb, r, &g))
	f.has[r] = v
	return v
}

// face_for picks the face that draws r, falling back across them for what
// one lacks, as a browser falls back across fonts.
@(private = "file")
face_for :: proc(face: Face, r: rune) -> Face {
	if r < 0x80 || has_glyph(face, r) do return face
	if has_glyph(.Regular, r) do return .Regular
	if has_glyph(.Mono, r) do return .Mono
	return face
}

// A run is text in one style; it's what's measured and drawn.
Style :: struct {
	face:      Face,
	size:      f32,
	color:     Color,
	spacing:   f32, // CSS letter-spacing, in points
	underline: bool,
	strike:    bool,
}

style :: proc(face: Face, size: f32, color: Color, spacing: f32 = 0) -> Style {
	return {face = face, size = size, color = color, spacing = spacing}
}

// One shaped glyph, its advance in ems; byte is where its cluster starts.
Shaped_Em :: struct {
	face:   Face,
	glyph:  i32,
	byte:   i32,
	adv:    f32,
	ox, oy: f32,
}

Shape_Key :: struct {
	face:    Face,
	no_liga: bool,
	h:       u64,
	n:       int,
}

shape_cache: map[Shape_Key][]Shaped_Em

// shape_em shapes s, cached, since the same strings are drawn every frame.
shape_em :: proc(s: string, face: Face, no_liga: bool) -> []Shaped_Em {
	key := Shape_Key{face, no_liga, hash.fnv64a(transmute([]u8)s), len(s)}
	if v, ok := shape_cache[key]; ok do return v
	if len(shape_cache) > 8192 {
		for _, v in shape_cache do delete(v)
		clear(&shape_cache)
	}

	out := make([dynamic]Shaped_Em, 0, len(s))
	features := [2]Hb_Feature{{hb_tag("liga"), 0, 0, max(u32)}, {hb_tag("clig"), 0, 0, max(u32)}}
	from := 0
	for from < len(s) {
		r, _ := utf8.decode_rune_in_string(s[from:])
		seg := face_for(face, r)
		to := from
		for to < len(s) {
			r2, n := utf8.decode_rune_in_string(s[to:])
			if face_for(face, r2) != seg do break
			to += n
		}
		f := &fonts[seg]
		hb_buffer_clear_contents(hb_buf)
		hb_buffer_add_utf8(hb_buf, raw_data(s), c.int(len(s)), c.uint(from), c.int(to - from))
		hb_buffer_set_direction(hb_buf, HB_DIRECTION_LTR)
		hb_buffer_set_script(hb_buf, latin)
		hb_shape(f.hb, hb_buf, no_liga ? raw_data(features[:]) : nil, no_liga ? 2 : 0)
		count: c.uint
		info := hb_buffer_get_glyph_infos(hb_buf, &count)
		pos := hb_buffer_get_glyph_positions(hb_buf, &count)
		for i in 0 ..< int(count) {
			append(
				&out,
				Shaped_Em {
					face = seg,
					glyph = i32(info[i].codepoint),
					byte = i32(info[i].cluster),
					adv = f32(pos[i].x_advance) * f.inv_upem,
					ox = f32(pos[i].x_offset) * f.inv_upem,
					oy = f32(pos[i].y_offset) * f.inv_upem,
				},
			)
		}
		from = to
	}
	v := out[:]
	shape_cache[key] = v
	return v
}

// Shaped is a glyph placed in points: pen is where it starts from the run's
// start, letter-spacing included, as CSS adds it after each character.
Shaped :: struct {
	face:   Face,
	glyph:  i32,
	byte:   int,
	pen:    f32,
	adv:    f32,
	ox, oy: f32,
}

shape :: proc(s: string, st: Style) -> []Shaped {
	em := shape_em(s, st.face, st.spacing != 0)
	out := make([]Shaped, len(em), context.temp_allocator)
	pen: f32 = 0
	for g, i in em {
		adv := g.adv * st.size
		if i + 1 == len(em) || em[i + 1].byte != g.byte do adv += st.spacing
		if g.byte < i32(len(s)) && s[g.byte] == '\t' do adv = st.size * 2
		out[i] = {g.face, g.glyph, int(g.byte), pen, adv, g.ox * st.size, g.oy * st.size}
		pen += adv
	}
	return out
}

measure :: proc(s: string, st: Style) -> f32 {
	w: f32 = 0
	for g in shape(s, st) do w += g.adv
	return w
}

// baseline_in gives the baseline's distance from the top of a line box lh
// tall: Blink rounds ascent and descent to whole pixels and centres them.
baseline_in :: proc(st: Style, lh: f32) -> f32 {
	f := &fonts[st.face]
	asc := math.round(f.ascent * st.size)
	desc := math.round(f.descent * st.size)
	return math.floor((lh - (asc + desc)) * 0.5) + asc
}

// raster rasterizes a glyph's outline as Designobo does: loaded unhinted in
// font units, scaled and shifted in 26.6, and covered by FreeType's exact
// area rasterizer.
@(private = "file")
raster :: proc(face: Face, g: i32, px: f32, bin: u8) -> (Glyph_Slot, bool) {
	key := Glyph_Key{face, g, u16(px * 4 + 0.5), bin}
	if s, ok := glyph_cache[key]; ok do return s, true
	if atlas.full do return {}, false

	f := &fonts[face]
	if FT_Load_Glyph(f.face, c.uint(g), FT_LOAD_NO_SCALE | FT_LOAD_NO_HINTING | FT_LOAD_NO_BITMAP | FT_LOAD_IGNORE_TRANSFORM) != 0 {
		glyph_cache[key] = {}
		return {}, true
	}
	src := &f.face.glyph.outline
	if f.face.glyph.format != hb_tag("outl") || src.n_points == 0 || src.n_contours == 0 {
		glyph_cache[key] = {}
		return {}, true
	}
	scale := px * f.inv_upem
	shift := f32(bin) / SUBPIXEL_BINS
	lo := [2]f32{max(f32), max(f32)}
	hi := [2]f32{min(f32), min(f32)}
	for p in src.points[:src.n_points] {
		lo = {min(lo.x, f32(p.x)), min(lo.y, f32(p.y))}
		hi = {max(hi.x, f32(p.x)), max(hi.y, f32(p.y))}
	}
	x0 := i32(math.floor(lo.x * scale + shift)) - 1
	x1 := i32(math.ceil(hi.x * scale + shift)) + 2
	y0 := i32(math.floor(-hi.y * scale)) - 1
	y1 := i32(math.ceil(-lo.y * scale)) + 1
	w, h := x1 - x0, y1 - y0
	ax, ay, ok := atlas_alloc(w, h)
	if !ok do return {}, false

	n := int(src.n_points)
	pts := make([]FT_Vector, n, context.temp_allocator)
	tags := make([]u8, n, context.temp_allocator)
	contours := make([]u16, int(src.n_contours), context.temp_allocator)
	// 26.6 px with the cell's bottom left at the origin: FreeType's bitmaps
	// are y up from there.
	sx, sy := (shift - f32(x0)) * 64, f32(y0 + h) * 64
	s := scale * 64
	for i in 0 ..< n {
		v := src.points[i]
		pts[i] = {c.long(math.round(f32(v.x) * s + sx)), c.long(math.round(f32(v.y) * s + sy))}
	}
	copy(tags, src.tags[:n])
	copy(contours, src.contours[:src.n_contours])
	outline := FT_Outline {
		n_contours = src.n_contours,
		n_points   = src.n_points,
		points     = raw_data(pts),
		tags       = raw_data(tags),
		contours   = raw_data(contours),
	}
	buf := make([]u8, int(w * h), context.temp_allocator)
	target := FT_Bitmap {
		rows       = c.uint(h),
		width      = c.uint(w),
		pitch      = c.int(w),
		buffer     = raw_data(buf),
		num_grays  = 256,
		pixel_mode = FT_PIXEL_MODE_GRAY,
	}
	params := FT_Raster_Params {
		target = &target,
		source = &outline,
		flags  = FT_RASTER_FLAG_AA,
	}
	_ = FT_Outline_Render(ft_lib, &outline, &params)
	atlas_put(ax, ay, w, h, buf)

	slot := Glyph_Slot{{f32(ax), f32(ay), f32(w), f32(h)}, {f32(x0), f32(y0)}}
	glyph_cache[key] = slot
	return slot, true
}

// draw_glyph draws one glyph with its pen at x on the baseline.
draw_glyph :: proc(face: Face, g: i32, x, baseline, size: f32, c: Color) {
	if g <= 0 do return
	d := plat.density
	gx := x * d
	whole := math.floor(gx)
	bin := u8(math.floor((gx - whole) * SUBPIXEL_BINS))
	if bin >= SUBPIXEL_BINS do bin = SUBPIXEL_BINS - 1
	slot, ok := raster(face, g, size * d, bin)
	if !ok || slot.rec.width == 0 do return
	by := math.round(baseline * d)
	image(atlas.tex, slot.rec, {(whole + slot.off.x) / d, (by + slot.off.y) / d, slot.rec.width / d, slot.rec.height / d}, c, 2)
}

underline_at :: proc(st: Style) -> (offset, thickness: f32) {
	f := &fonts[st.face]
	return f.ul_pos * st.size, max(math.round(f.ul_thick * st.size * plat.density), 1) / plat.density
}

// strike_at is how far above the baseline a line-through's top sits: the
// fonts' OS/2 strikeout position, 0.328 em for Inter.
strike_at :: proc(st: Style) -> f32 {
	return (st.face == .Mono ? 0.32 : 0.328) * st.size
}

// draw_run draws s with its baseline at y, and returns where it ends.
draw_run :: proc(x, baseline: f32, s: string, st: Style) -> f32 {
	end := x
	for g in shape(s, st) {
		if s[g.byte] != ' ' do draw_glyph(g.face, g.glyph, x + g.pen + g.ox, baseline - g.oy, st.size, st.color)
		end = x + g.pen + g.adv
	}
	if st.underline || st.strike {
		off, th := underline_at(st)
		if st.underline do fill({x, snap(baseline + off), end - x - st.spacing, th}, st.color)
		if st.strike do fill({x, snap(baseline - strike_at(st)), end - x - st.spacing, th}, st.color)
	}
	return end
}

// text draws one line of s in a line box lh times the size tall, from top.
text :: proc(x, top: f32, s: string, st: Style, lh: f32 = 1.2) -> f32 {
	return draw_run(x, top + baseline_in(st, lh * st.size), s, st)
}

// text_fit draws s cut to width w with an ellipsis, as text-overflow does.
text_fit :: proc(x, top: f32, s: string, st: Style, w: f32, lh: f32 = 1.2) -> f32 {
	return text(x, top, fit(s, st, w), st, lh)
}

fit :: proc(s: string, st: Style, w: f32) -> string {
	if measure(s, st) <= w do return s
	limit := w - measure("…", st)
	for g in shape(s, st) {
		if g.pen + g.adv > limit {
			return strings.concatenate({strings.trim_right_space(s[:g.byte]), "…"}, context.temp_allocator)
		}
	}
	return s
}

upper :: proc(s: string) -> string {
	return strings.to_upper(s, context.temp_allocator)
}
