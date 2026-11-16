package systemv2

import "core:math"
import sdl "vendor:sdl3"

// 2D drawing, in points from the window's top left. Calls only queue
// vertices; the GPU draws them all at the end of the frame, in order, split
// where the texture or the clip changes. Rounded shapes carry their distance
// to the edge, which smooths it in the shader.

Vec2 :: [2]f32
Vec4 :: [4]f32

Rect :: struct {
	x, y, width, height: f32,
}

Color :: struct {
	r, g, b, a: u8,
}

Vertex :: struct {
	pos:   Vec2,
	uv:    Vec2,
	color: Color,
	local: Vec2, // from the shape's centre
	shape: Vec4, // half width, half height, corner radius, stroke
	mode:  Vec4, // kind (see the shader), blur sigma
}

Draw_Cmd :: struct {
	tex:   ^sdl.GPUTexture,
	clip:  Rect, // zero means the whole window
	first: u32,
	count: u32,
	turn:  Vec4, // turned about (x, y) by an angle of this sine and cosine; zero for none
}

Batch :: struct {
	verts: [dynamic]Vertex,
	cmds:  [dynamic]Draw_Cmd,
	clips: [dynamic]Rect,
	clip:  Rect,
	alpha: f32, // multiplies every colour, for things drawn faded
}

batch: Batch

draw_begin :: proc() {
	clear(&batch.verts)
	clear(&batch.cmds)
	clear(&batch.clips)
	batch.clip = {}
	batch.alpha = 1
}

@(private = "file")
cmd_for :: proc(tex: ^sdl.GPUTexture) {
	n := len(batch.cmds)
	if n > 0 {
		c := &batch.cmds[n - 1]
		if c.tex == tex && c.clip == batch.clip && c.turn == {} do return
		if c.count == 0 && c.turn == {} {
			c.tex, c.clip = tex, batch.clip
			return
		}
	}
	append(&batch.cmds, Draw_Cmd{tex = tex, clip = batch.clip, first = u32(len(batch.verts))})
}

@(private = "file")
fade :: #force_inline proc(c: Color) -> Color {
	if batch.alpha >= 1 do return c
	return {c.r, c.g, c.b, u8(f32(c.a) * batch.alpha + 0.5)}
}

@(private = "file")
quad :: proc(p: [4]Vec2, uv: [4]Vec2, c: [4]Color, local: [4]Vec2, shape: Vec4, mode: Vec4, tex: ^sdl.GPUTexture = nil) {
	cmd_for(tex)
	v :: #force_inline proc(i: int, p, uv: [4]Vec2, c: [4]Color, local: [4]Vec2, shape, mode: Vec4) -> Vertex {
		return {p[i], uv[i], fade(c[i]), local[i], shape, mode}
	}
	append(
		&batch.verts,
		v(0, p, uv, c, local, shape, mode),
		v(1, p, uv, c, local, shape, mode),
		v(2, p, uv, c, local, shape, mode),
		v(0, p, uv, c, local, shape, mode),
		v(2, p, uv, c, local, shape, mode),
		v(3, p, uv, c, local, shape, mode),
	)
	batch.cmds[len(batch.cmds) - 1].count += 6
}

corners :: proc(r: Rect) -> [4]Vec2 {
	return {{r.x, r.y}, {r.x + r.width, r.y}, {r.x + r.width, r.y + r.height}, {r.x, r.y + r.height}}
}

fill :: proc(r: Rect, c: Color) {
	if r.width <= 0 || r.height <= 0 || c.a == 0 do return
	quad(corners(r), {}, {c, c, c, c}, {}, {}, {})
}

@(private = "file")
sdf_rect :: proc(r: Rect, radius, stroke: f32, c: [4]Color) {
	if r.width <= 0 || r.height <= 0 do return
	hw, hh := r.width / 2, r.height / 2
	pad: f32 = 1
	o := Rect{r.x - pad, r.y - pad, r.width + 2 * pad, r.height + 2 * pad}
	l := Rect{-hw - pad, -hh - pad, o.width, o.height}
	quad(corners(o), {}, c, corners(l), {hw, hh, clamp(radius, 0, min(hw, hh)), stroke}, {1, 0, 0, 0})
}

rrect :: proc(r: Rect, radius: f32, c: Color) {
	if c.a == 0 do return
	if radius <= 0 {
		fill(r, c)
		return
	}
	sdf_rect(r, radius, 0, {c, c, c, c})
}

// stroke outlines r from inside, as a CSS border does.
stroke :: proc(r: Rect, radius, width: f32, c: Color) {
	if c.a == 0 do return
	sdf_rect(r, radius, width, {c, c, c, c})
}

// gradient fills r with a CSS linear-gradient at angle degrees (0 points up,
// 90 right) between two colours. A two-stop gradient is linear in position,
// so colours at the corners interpolate to it exactly.
gradient :: proc(r: Rect, radius, angle: f32, a, b: Color) {
	rad := angle * math.PI / 180
	dir := Vec2{math.sin(rad), -math.cos(rad)}
	length := abs(r.width * dir.x) + abs(r.height * dir.y)
	c := Vec2{r.x + r.width / 2, r.y + r.height / 2}
	pad: f32 = 1
	o := Rect{r.x - pad, r.y - pad, r.width + 2 * pad, r.height + 2 * pad}
	cols: [4]Color
	for p, i in corners(o) {
		t := clamp(((p.x - c.x) * dir.x + (p.y - c.y) * dir.y) / length + 0.5, 0, 1)
		cols[i] = mix(a, b, t)
	}
	sdf_rect(r, max(radius, 0.01), 0, cols)
}

Stop :: struct {
	at:    f32,
	color: Color,
}

// gradient_stops is gradient with any number of stops. Past two it isn't
// linear in position any more, so it's drawn as a grid of cells, each
// interpolating its corners, all cut by the one rounded rectangle.
gradient_stops :: proc(r: Rect, radius, angle: f32, stops: []Stop) {
	rad := angle * math.PI / 180
	dir := Vec2{math.sin(rad), -math.cos(rad)}
	length := abs(r.width * dir.x) + abs(r.height * dir.y)
	c := Vec2{r.x + r.width / 2, r.y + r.height / 2}
	at :: proc(stops: []Stop, t: f32) -> Color {
		if t <= stops[0].at do return stops[0].color
		for i in 1 ..< len(stops) {
			if t <= stops[i].at {
				a, b := stops[i - 1], stops[i]
				return mix(a.color, b.color, (t - a.at) / max(b.at - a.at, 1e-6))
			}
		}
		return stops[len(stops) - 1].color
	}
	pad: f32 = 1
	o := Rect{r.x - pad, r.y - pad, r.width + 2 * pad, r.height + 2 * pad}
	hw, hh := r.width / 2, r.height / 2
	shape := Vec4{hw, hh, clamp(radius, 0.01, min(hw, hh)), 0}
	NX, NY :: 24, 14
	for j in 0 ..< NY {
		for i in 0 ..< NX {
			cell := Rect{o.x + o.width * f32(i) / NX, o.y + o.height * f32(j) / NY, o.width / NX, o.height / NY}
			pts := corners(cell)
			cols: [4]Color
			local: [4]Vec2
			for p, k in pts {
				t := ((p.x - c.x) * dir.x + (p.y - c.y) * dir.y) / length + 0.5
				cols[k] = at(stops, t)
				local[k] = p - c
			}
			quad(pts, {}, cols, local, shape, {1, 0, 0, 0})
		}
	}
}

mix :: proc(a, b: Color, t: f32) -> Color {
	l :: proc(x, y: u8, t: f32) -> u8 {return u8(f32(x) + (f32(y) - f32(x)) * t + 0.5)}
	return {l(a.r, b.r, t), l(a.g, b.g, t), l(a.b, b.b, t), l(a.a, b.a, t)}
}

// shadow draws a CSS box-shadow of r: offset, blur radius and spread as CSS
// has them, the blur a Gaussian of half the radius.
shadow :: proc(r: Rect, radius: f32, offset: Vec2, blur, spread: f32, c: Color) {
	s := Rect{r.x + offset.x - spread, r.y + offset.y - spread, r.width + 2 * spread, r.height + 2 * spread}
	sigma := max(blur / 2, 0.01)
	pad := blur * 1.5 + 1
	o := Rect{s.x - pad, s.y - pad, s.width + 2 * pad, s.height + 2 * pad}
	hw, hh := s.width / 2, s.height / 2
	l := Rect{-hw - pad, -hh - pad, o.width, o.height}
	quad(corners(o), {}, {c, c, c, c}, corners(l), {hw, hh, clamp(radius + spread, 0, min(hw, hh)), 0}, {3, sigma, 0, 0})
}

circle :: proc(center: Vec2, radius: f32, c: Color) {
	rrect({center.x - radius, center.y - radius, 2 * radius, 2 * radius}, radius, c)
}

// image draws the src pixels of tex into dst, tinted by c; kind 2 draws a
// glyph's coverage instead.
image :: proc(tex: Texture, src: Rect, dst: Rect, c: Color, kind: f32 = 0) {
	tw, th := f32(tex.width), f32(tex.height)
	u0, v0 := src.x / tw, src.y / th
	u1, v1 := (src.x + src.width) / tw, (src.y + src.height) / th
	quad(corners(dst), {{u0, v0}, {u1, v0}, {u1, v1}, {u0, v1}}, {c, c, c, c}, {}, {}, {kind, 0, 0, 0}, tex.gpu)
}

// rotate turns what was drawn since vertex first by deg degrees around c,
// as a card lifted off the board tilts. Its clips can't turn with it as
// scissors, so its commands carry the turn and the shader clips them.
rotate :: proc(first: int, c: Vec2, deg: f32) {
	if deg == 0 do return
	rad := deg * math.PI / 180
	sn, cs := math.sin(rad), math.cos(rad)
	for &v in batch.verts[first:] {
		d := v.pos - c
		v.pos = c + {d.x * cs - d.y * sn, d.x * sn + d.y * cs}
	}
	f := u32(first)
	for i := 0; i < len(batch.cmds); i += 1 {
		cmd := &batch.cmds[i]
		if cmd.first + cmd.count <= f do continue
		if cmd.first < f {
			rest := cmd^
			rest.first, rest.count = f, cmd.first + cmd.count - f
			cmd.count = f - cmd.first
			inject_at(&batch.cmds, i + 1, rest)
			continue
		}
		cmd.turn = {c.x, c.y, sn, cs}
	}
}

// clip_push limits drawing to r, within the clip already set, until clip_pop.
clip_push :: proc(r: Rect) {
	append(&batch.clips, batch.clip)
	n := r
	if batch.clip != {} do n = intersect(batch.clip, r)
	if n.width <= 0 || n.height <= 0 do n = {0, 0, 0.0001, 0.0001}
	batch.clip = n
}

clip_pop :: proc() {
	batch.clip = pop(&batch.clips)
}

intersect :: proc(a, b: Rect) -> Rect {
	x0, y0 := max(a.x, b.x), max(a.y, b.y)
	x1, y1 := min(a.x + a.width, b.x + b.width), min(a.y + a.height, b.y + b.height)
	return {x0, y0, max(x1 - x0, 0), max(y1 - y0, 0)}
}

contains :: proc(r: Rect, p: Vec2) -> bool {
	return p.x >= r.x && p.x < r.x + r.width && p.y >= r.y && p.y < r.y + r.height
}

hex :: proc(v: u32, a: f32 = 1) -> Color {
	return {u8(v >> 16), u8(v >> 8), u8(v), u8(a * 255 + 0.5)}
}

with_alpha :: proc(c: Color, a: f32) -> Color {
	return {c.r, c.g, c.b, u8(f32(c.a) * a + 0.5)}
}

snap :: #force_inline proc(v: f32) -> f32 {
	return math.round(v * plat.density) / plat.density
}
