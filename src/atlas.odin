package systemv2

import "core:slice"

// One texture holds every glyph and icon drawn, rasterized on demand at the
// exact device-pixel size it shows at, and packed in shelves. It holds only
// coverage, a byte a pixel. Its pixels live here too; rows that changed go to
// the GPU once a frame, before drawing.

ATLAS_SIZE :: 2048
ATLAS_PAD :: 1

Shelf :: struct {
	y, h, x: i32,
}

Atlas :: struct {
	tex:     Texture,
	pixels:  []u8, // coverage
	shelves: [dynamic]Shelf,
	top:     i32, // first row no shelf uses yet
	dirty:   [2]i32, // rows to upload, from and to
	full:    bool,
}

atlas: Atlas

atlas_init :: proc() {
	atlas.pixels = make([]u8, ATLAS_SIZE * ATLAS_SIZE)
	atlas.tex = texture_make(ATLAS_SIZE, ATLAS_SIZE, nil, .A8_UNORM)
	atlas.dirty = {ATLAS_SIZE, 0}
}

// atlas_alloc finds room for a w by h bitmap; ok is false once the atlas is
// full, and the caller then draws nothing until the next frame starts over.
atlas_alloc :: proc(w, h: i32) -> (x, y: i32, ok: bool) {
	if w <= 0 || h <= 0 do return 0, 0, true
	bh := (h + 3) &~ 3 // shelves in steps of 4 rows waste little and get reused
	for &s in atlas.shelves {
		if s.h == bh && s.x + w + ATLAS_PAD <= ATLAS_SIZE {
			x, y = s.x, s.y
			s.x += w + ATLAS_PAD
			return x, y, true
		}
	}
	if atlas.top + bh + ATLAS_PAD > ATLAS_SIZE {
		atlas.full = true
		return 0, 0, false
	}
	append(&atlas.shelves, Shelf{y = atlas.top, h = bh, x = w + ATLAS_PAD})
	y = atlas.top
	atlas.top += bh + ATLAS_PAD
	// The GPU texture starts out undefined, so a new shelf uploads whole,
	// padding included, for filtering at glyph edges to read zeros.
	atlas.dirty = {min(atlas.dirty[0], y), max(atlas.dirty[1], atlas.top)}
	return 0, y, true
}

// atlas_put copies a w by h coverage bitmap to x, y.
atlas_put :: proc(x, y, w, h: i32, coverage: []u8) {
	for j in 0 ..< h {
		row := (y + j) * ATLAS_SIZE + x
		copy(atlas.pixels[row:row + w], coverage[j * w:(j + 1) * w])
	}
	atlas.dirty = {min(atlas.dirty[0], y), max(atlas.dirty[1], y + h)}
}

// atlas_reset forgets every glyph and icon, as a change of display density
// or a full atlas asks; they rasterize again as they're drawn.
atlas_reset :: proc() {
	clear(&atlas.shelves)
	atlas.top = 0
	atlas.full = false
	slice.zero(atlas.pixels)
	atlas.dirty = {ATLAS_SIZE, 0}
	clear(&glyph_cache)
	clear(&icon_cache)
}

atlas_flush :: proc() {
	if atlas.dirty[1] <= atlas.dirty[0] do return
	y0, y1 := atlas.dirty[0], atlas.dirty[1]
	texture_update(atlas.tex, 0, y0, ATLAS_SIZE, y1 - y0, atlas.pixels[y0 * ATLAS_SIZE:y1 * ATLAS_SIZE])
	atlas.dirty = {ATLAS_SIZE, 0}
}
