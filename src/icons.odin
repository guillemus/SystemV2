package systemv2

import "core:math"
import "core:strconv"

// The designs' icons are SVG strokes on a 24-unit grid (Lucide's style). Each
// is kept as its SVG elements, flattened to polylines once, and rasterized on
// demand at the device size it shows at, from the distance of each pixel to
// the stroke: round caps and joins come out of that for free, butt caps are
// cut flat.

Icon :: enum u8 {
	Logo,
	Search,
	Plus,
	Chevron_Down,
	Chevron_Right,
	Board,
	Note,
	Note_Lines, // the note icon without its short top line
	Note_Bare, // just its outline
	Folder,
	Inbox,
	Sun,
	Check,
	Star,
	Subtasks,
	Attach,
	Link,
	Image,
	Bookmark,
	Filter,
	List,
	Table,
	Grip,
	Expand,
	Close,
	Status,
	Tag,
	Calendar,
	Eye_Off,
	More,
	Play,
	Graph,
	Code,
	Trash,
}

Icon_Def :: struct {
	svg:        string, // elements, ; apart: "p:<path d>", "c:cx cy r", "r:x y w h rx", "f:cx cy r" a filled circle
	round_cap:  bool,
	vb:         Vec2,
}

ICONS := [Icon]Icon_Def {
	.Logo          = {svg = "p:m15 14 5-5-5-5;p:M20 9H9.5A5.5 5.5 0 0 0 4 14.5 5.5 5.5 0 0 0 9.5 20H13", round_cap = true},
	.Search        = {svg = "c:11 11 7;p:m20 20-3.5-3.5", round_cap = true},
	.Plus          = {svg = "p:M12 5v14M5 12h14", round_cap = true},
	.Chevron_Down  = {svg = "p:m6 9 6 6 6-6", round_cap = true},
	.Chevron_Right = {svg = "p:m9 6 6 6-6 6", round_cap = true},
	.Board         = {svg = "r:3 3 18 18 2;p:M8 7v7M12 7v4M16 7v9"},
	.Note          = {svg = "p:M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7z;p:M14 2v5h5M8 13h8M8 17h8M8 9h2"},
	.Note_Lines    = {svg = "p:M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7z;p:M14 2v5h5M8 13h8M8 17h8"},
	.Note_Bare     = {svg = "p:M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7z"},
	.Inbox         = {svg = "p:M22 12h-6l-2 3h-4l-2-3H2;p:M5.45 5.11 2 12v6a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-6l-3.45-6.89A2 2 0 0 0 16.76 4H7.24a2 2 0 0 0-1.79 1.11z"},
	.Folder        = {svg = "p:M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z"},
	.Sun           = {svg = "c:12 12 4;p:M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M6.3 17.7l-1.4 1.4M19.1 4.9l-1.4 1.4", round_cap = true},
	.Check         = {svg = "p:M5 12l5 5 9-10", round_cap = true},
	.Star          = {svg = "p:M12 2l3.1 6.3 6.9 1-5 4.9 1.2 6.8L12 17.8 5.8 21l1.2-6.8-5-4.9 6.9-1z"},
	.Subtasks      = {svg = "p:M11 6h10M11 12h10M11 18h10M3 6l1.5 1.5L7 5M3 12l1.5 1.5L7 11", round_cap = true},
	.Attach        = {svg = "p:m21 11-9 9a5 5 0 0 1-7-7l9-9a3.5 3.5 0 0 1 5 5l-9 9a2 2 0 0 1-3-3l8-8", round_cap = true},
	.Link          = {svg = "p:M10 13a5 5 0 0 0 7 0l3-3a5 5 0 0 0-7-7l-1 1M14 11a5 5 0 0 0-7 0l-3 3a5 5 0 0 0 7 7l1-1", round_cap = true},
	.Image         = {svg = "r:3 3 18 18 2;c:9 9 2;p:m21 15-5-5L5 21"},
	.Bookmark      = {svg = "p:M6 3h12v18l-6-4-6 4z"},
	.Filter        = {svg = "p:M4 6h16M7 12h10M10 18h4", round_cap = true},
	.List          = {svg = "p:M8 6h13M8 12h13M8 18h13M3 6h1M3 12h1M3 18h1", round_cap = true},
	.Table         = {svg = "r:3 3 18 18 2;p:M3 9h18M3 15h18M9 3v18"},
	.Grip          = {svg = "f:2 2 1;f:2 6 1;f:2 10 1;f:6 2 1;f:6 6 1;f:6 10 1", vb = {8, 12}},
	.Expand        = {svg = "p:M15 3h6v6M9 21H3v-6M21 3l-7 7M3 21l7-7", round_cap = true},
	.Close         = {svg = "p:M6 6l12 12M18 6 6 18", round_cap = true},
	.Status        = {svg = "c:12 12 9;c:12 12 1"},
	.Tag           = {svg = "p:M12 2H2v10l9.3 9.3a2.4 2.4 0 0 0 3.4 0l6.6-6.6a2.4 2.4 0 0 0 0-3.4z"},
	.Calendar      = {svg = "r:3 4 18 18 2;p:M16 2v4M8 2v4M3 10h18"},
	.Eye_Off       = {svg = "p:M10.7 5.1A10 10 0 0 1 22 12a13 13 0 0 1-1.7 2.7M6.6 6.6A13.5 13.5 0 0 0 2 12s3.6 7 10 7a9.7 9.7 0 0 0 5.4-1.6M2 2l20 20M9.9 9.9a3 3 0 0 0 4.2 4.2", round_cap = true},
	.More          = {svg = "f:5 12 1.5;f:12 12 1.5;f:19 12 1.5"},
	.Play          = {svg = "p:M7 4l13 8-13 8z"},
	.Graph         = {svg = "c:12 5 2.5;c:5 19 2.5;c:19 19 2.5;p:M12 7.5v4M12 11.5 6.5 17M12 11.5l5.5 5.5"},
	.Code          = {svg = "p:m8 7-5 5 5 5M16 7l5 5-5 5", round_cap = true},
	.Trash         = {svg = "p:M3 6h18M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6", round_cap = true},
}

Polyline :: struct {
	pts:    [dynamic]Vec2,
	closed: bool,
}

Icon_Shape :: struct {
	lines: [dynamic]Polyline,
	dots:  [dynamic]Vec4, // filled circles: x, y, r
}

icon_shapes: [Icon]Icon_Shape

Icon_Key :: struct {
	icon:   Icon,
	w, h:   u16, // device pixels
	stroke: u16, // hundredths of a unit
}

icon_cache: map[Icon_Key]Rect

icons_init :: proc() {
	for &def, icon in ICONS {
		if def.vb == {} do def.vb = {24, 24}
		sh := &icon_shapes[icon]
		s := def.svg
		for len(s) > 0 {
			el := s
			if i := index_byte(s, ';'); i >= 0 {
				el, s = s[:i], s[i + 1:]
			} else do s = ""
			kind, rest := el[0], el[2:]
			n := numbers(rest)
			switch kind {
			case 'p':
				parse_path(rest, &sh.lines)
			case 'c':
				pl := Polyline{closed = true}
				for i in 0 ..< 48 {
					a := f32(i) / 48 * 2 * math.PI
					append(&pl.pts, Vec2{n[0] + n[2] * math.cos(a), n[1] + n[2] * math.sin(a)})
				}
				append(&sh.lines, pl)
			case 'r':
				append(&sh.lines, rounded_rect_line(n[0], n[1], n[2], n[3], n[4]))
			case 'f':
				append(&sh.dots, Vec4{n[0], n[1], n[2], 0})
			}
		}
	}
}

@(private = "file")
index_byte :: proc(s: string, b: u8) -> int {
	for i in 0 ..< len(s) do if s[i] == b do return i
	return -1
}

@(private = "file")
numbers :: proc(s: string) -> [8]f32 {
	out: [8]f32
	n := 0
	i := 0
	for i < len(s) && n < 8 {
		v, used, ok := number_at(s, i)
		if !ok {
			i += 1
			continue
		}
		out[n] = v
		n += 1
		i += used
	}
	return out
}

// number_at reads an SVG number at s[i:], skipping separators before it.
@(private = "file")
number_at :: proc(s: string, i: int) -> (v: f32, used: int, ok: bool) {
	j := i
	for j < len(s) && (s[j] == ' ' || s[j] == ',') do j += 1
	start := j
	if j < len(s) && (s[j] == '-' || s[j] == '+') do j += 1
	dot := false
	for j < len(s) {
		c := s[j]
		if c >= '0' && c <= '9' {
			j += 1
		} else if c == '.' && !dot {
			dot = true
			j += 1
		} else do break
	}
	if j == start || (j == start + 1 && (s[start] == '-' || s[start] == '+')) do return 0, j - i, false
	f, _ := strconv.parse_f32(s[start:j])
	return f, j - i, true
}

@(private = "file")
rounded_rect_line :: proc(x, y, w, h, r: f32) -> Polyline {
	pl := Polyline{closed = true}
	corner :: proc(pl: ^Polyline, c: Vec2, r: f32, a0: f32) {
		for i in 0 ..= 8 {
			a := a0 + f32(i) / 8 * math.PI / 2
			append(&pl.pts, Vec2{c.x + r * math.cos(a), c.y + r * math.sin(a)})
		}
	}
	corner(&pl, {x + w - r, y + r}, r, -math.PI / 2)
	corner(&pl, {x + w - r, y + h - r}, r, 0)
	corner(&pl, {x + r, y + h - r}, r, math.PI / 2)
	corner(&pl, {x + r, y + r}, r, math.PI)
	return pl
}

// parse_path flattens an SVG path's d into polylines.
@(private = "file")
parse_path :: proc(d: string, out: ^[dynamic]Polyline) {
	cur, start, last_ctrl: Vec2
	cmd: u8 = 0
	pl: Polyline
	i := 0

	flush :: proc(pl: ^Polyline, out: ^[dynamic]Polyline) {
		if len(pl.pts) > 1 do append(out, pl^)
		pl^ = {}
	}
	num :: proc(d: string, i: ^int) -> f32 {
		v, used, _ := number_at(d, i^)
		i^ += used
		return v
	}
	flag :: proc(d: string, i: ^int) -> bool {
		for i^ < len(d) && (d[i^] == ' ' || d[i^] == ',') do i^ += 1
		f := d[i^] == '1'
		i^ += 1
		return f
	}

	for i < len(d) {
		c := d[i]
		if c == ' ' || c == ',' {
			i += 1
			continue
		}
		if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') {
			cmd = c
			i += 1
			if cmd == 'z' || cmd == 'Z' {
				pl.closed = true
				cur = start
				flush(&pl, out)
				pl.pts = {}
			}
			continue
		}
		rel := cmd >= 'a'
		base := rel ? cur : Vec2{}
		prev := cur
		switch cmd {
		case 'M', 'm':
			flush(&pl, out)
			cur = base + Vec2{num(d, &i), num(d, &i)}
			start = cur
			append(&pl.pts, cur)
			cmd = rel ? 'l' : 'L'
		case 'L', 'l':
			cur = base + Vec2{num(d, &i), num(d, &i)}
			append(&pl.pts, cur)
		case 'H', 'h':
			cur.x = (rel ? cur.x : 0) + num(d, &i)
			append(&pl.pts, cur)
		case 'V', 'v':
			cur.y = (rel ? cur.y : 0) + num(d, &i)
			append(&pl.pts, cur)
		case 'C', 'c', 'S', 's':
			c1: Vec2
			if cmd == 'C' || cmd == 'c' {
				c1 = base + Vec2{num(d, &i), num(d, &i)}
			} else {
				c1 = 2 * cur - last_ctrl
			}
			c2 := base + Vec2{num(d, &i), num(d, &i)}
			p := base + Vec2{num(d, &i), num(d, &i)}
			for k in 1 ..= 16 {
				t := f32(k) / 16
				u := 1 - t
				append(&pl.pts, u * u * u * cur + 3 * u * u * t * c1 + 3 * u * t * t * c2 + t * t * t * p)
			}
			last_ctrl = c2
			cur = p
		case 'A', 'a':
			rx, ry := num(d, &i), num(d, &i)
			rot := num(d, &i)
			large, sweep := flag(d, &i), flag(d, &i)
			p := base + Vec2{num(d, &i), num(d, &i)}
			arc(&pl, cur, p, rx, ry, rot, large, sweep)
			cur = p
		case:
			i += 1
		}
		if cmd != 'C' && cmd != 'c' && cmd != 'S' && cmd != 's' do last_ctrl = cur
		_ = prev
	}
	flush(&pl, out)
}

// arc flattens an SVG elliptical arc, by the endpoint to centre conversion
// of the SVG spec's implementation notes.
@(private = "file")
arc :: proc(pl: ^Polyline, p0, p1: Vec2, rx_, ry_, rot: f32, large, sweep: bool) {
	rx, ry := abs(rx_), abs(ry_)
	if rx == 0 || ry == 0 {
		append(&pl.pts, p1)
		return
	}
	phi := rot * math.PI / 180
	cs, sn := math.cos(phi), math.sin(phi)
	dx, dy := (p0.x - p1.x) / 2, (p0.y - p1.y) / 2
	x1 := cs * dx + sn * dy
	y1 := -sn * dx + cs * dy
	lam := (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
	if lam > 1 {
		s := math.sqrt(lam)
		rx *= s
		ry *= s
	}
	num := rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
	den := rx * rx * y1 * y1 + ry * ry * x1 * x1
	co := math.sqrt(max(num / den, 0))
	if large == sweep do co = -co
	cx1 := co * rx * y1 / ry
	cy1 := -co * ry * x1 / rx
	cx := cs * cx1 - sn * cy1 + (p0.x + p1.x) / 2
	cy := sn * cx1 + cs * cy1 + (p0.y + p1.y) / 2

	angle :: proc(u, v: Vec2) -> f32 {
		a := math.atan2(u.x * v.y - u.y * v.x, u.x * v.x + u.y * v.y)
		return a
	}
	u := Vec2{(x1 - cx1) / rx, (y1 - cy1) / ry}
	v := Vec2{(-x1 - cx1) / rx, (-y1 - cy1) / ry}
	t0 := angle({1, 0}, u)
	dt := angle(u, v)
	if !sweep && dt > 0 do dt -= 2 * math.PI
	if sweep && dt < 0 do dt += 2 * math.PI

	steps := max(int(abs(dt) / (math.PI / 16)), 4)
	for k in 1 ..= steps {
		t := t0 + dt * f32(k) / f32(steps)
		x := rx * math.cos(t)
		y := ry * math.sin(t)
		append(&pl.pts, Vec2{cs * x - sn * y + cx, sn * x + cs * y + cy})
	}
}

@(private = "file")
icon_raster :: proc(icon: Icon, w, h: i32, stroke_w: f32) -> (Rect, bool) {
	key := Icon_Key{icon, u16(w), u16(h), u16(stroke_w * 100 + 0.5)}
	if r, ok := icon_cache[key]; ok do return r, true
	if atlas.full do return {}, false
	ax, ay, ok := atlas_alloc(w, h)
	if !ok do return {}, false

	def := ICONS[icon]
	sh := &icon_shapes[icon]
	// preserveAspectRatio's default: fit and centre the view box.
	scale := min(f32(w) / def.vb.x, f32(h) / def.vb.y)
	off := Vec2{(f32(w) - def.vb.x * scale) / 2, (f32(h) - def.vb.y * scale) / 2}
	hw := stroke_w / 2

	buf := make([]u8, int(w * h), context.temp_allocator)
	for j in 0 ..< h {
		for i in 0 ..< w {
			p := (Vec2{f32(i) + 0.5, f32(j) + 0.5} - off) / scale
			best: f32 = 1e9
			for d in sh.dots {
				best = min(best, (math.sqrt((p.x - d.x) * (p.x - d.x) + (p.y - d.y) * (p.y - d.y)) - d.z) * scale)
			}
			for pl in sh.lines {
				n := len(pl.pts)
				segs := pl.closed ? n : n - 1
				for k in 0 ..< segs {
					a := pl.pts[k]
					b := pl.pts[(k + 1) % n]
					butt_a := !def.round_cap && !pl.closed && k == 0
					butt_b := !def.round_cap && !pl.closed && k == segs - 1
					best = min(best, segment_sdf(p, a, b, butt_a, butt_b, hw) * scale)
				}
			}
			buf[j * w + i] = u8(clamp(0.5 - best, 0, 1) * 255 + 0.5)
		}
	}
	atlas_put(ax, ay, w, h, buf)
	r := Rect{f32(ax), f32(ay), f32(w), f32(h)}
	icon_cache[key] = r
	return r, true
}

// segment_sdf is p's signed distance to the stroke of segment ab, hw wide on
// each side; a butt end cuts it flat there instead of rounding it.
@(private = "file")
segment_sdf :: proc(p, a, b: Vec2, butt_a, butt_b: bool, hw: f32) -> f32 {
	ab := b - a
	l2 := ab.x * ab.x + ab.y * ab.y
	if l2 == 0 do return math.sqrt((p.x - a.x) * (p.x - a.x) + (p.y - a.y) * (p.y - a.y)) - hw
	t := ((p.x - a.x) * ab.x + (p.y - a.y) * ab.y) / l2
	l := math.sqrt(l2)
	if (t < 0 && butt_a) || (t > 1 && butt_b) {
		along := t < 0 ? -t * l : (t - 1) * l
		perp := abs((p.x - a.x) * ab.y - (p.y - a.y) * ab.x) / l - hw
		return math.sqrt(max(along, 0) * max(along, 0) + max(perp, 0) * max(perp, 0)) + min(max(along, perp), 0)
	}
	tc := clamp(t, 0, 1)
	q := a + ab * tc
	return math.sqrt((p.x - q.x) * (p.x - q.x) + (p.y - q.y) * (p.y - q.y)) - hw
}

// draw_icon draws icon into a w by h box at x, y (points), stroked stroke
// units wide on its view box, in colour c.
draw_icon :: proc(icon: Icon, x, y, w, h: f32, c: Color, stroke_w: f32 = 1.75) {
	d := plat.density
	pw, ph := i32(math.round(w * d)), i32(math.round(h * d))
	if pw <= 0 || ph <= 0 do return
	r, ok := icon_raster(icon, pw, ph, stroke_w)
	if !ok do return
	px := math.round(x * d) / d
	py := math.round(y * d) / d
	image(atlas.tex, r, {px, py, f32(pw) / d, f32(ph) / d}, c)
}
