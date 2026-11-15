package systemv2

import "core:fmt"
import "core:strings"

// Embeds are ![[name]] lines in a doc or a log. There are no real files
// behind them yet, so each kind draws a stand-in picture, the one the designs
// show for it.

// Where there's no room for a picture, as in the peek, it shows as a row
// naming the file.
COMPACT_BELOW :: 480

// Pictures sit in a page, so their text keeps the page's line height.
PAGE_LH :: 1.65

embed_height :: proc(name: string, w: f32) -> f32 {
	if name == "video" do return 202
	if w < COMPACT_BELOW do return 40
	switch name {
	case "comment-pins.png":
		return 18 + 194 + 14 + 12 * PAGE_LH + 10
	case "board-sketch.png":
		return 14 + 202 + 18 + 12 * PAGE_LH + 10
	}
	return 160
}

draw_embed :: proc(name: string, x, y, w: f32) {
	if name == "video" {
		draw_video(x, y)
		return
	}
	if w < COMPACT_BELOW {
		st := style(.Regular, 12.5, MUTED)
		r := Rect{x, y + 4, 12 + 13 + 8 + measure(name, st) + 12, 32}
		rrect(r, 8, SURFACE)
		draw_icon(.Image, r.x + 12, r.y + 9.5, 13, 13, MUTED)
		mid_text(r.x + 33, r.y + 16, name, st, 1.45)
		return
	}
	switch name {
	case "comment-pins.png":
		draw_pins(x, y, w)
		return
	case "board-sketch.png":
		draw_sketch(x, y, w)
		return
	}
	r := Rect{x, y, min(w, 360), 160}
	rrect(r, 10, CARD)
	draw_icon(.Image, r.x + r.width / 2 - 10, r.y + 60, 20, 20, FAINT)
	st := style(.Regular, 12, MUTED)
	mid_text(r.x + (r.width - measure(name, st)) / 2, r.y + 100, name, st)
}

// draw_video is the screen recording on Today: a dimmed app frame, a
// cursor, a play button and the player's bar.
draw_video :: proc(x, y: f32) {
	r := Rect{x, y, 360, 202}
	gradient_stops(r, 10, 160, {{0, hex(0x3b3466)}, {0.35, hex(0x1f1d2e)}, {0.6, hex(0x1a1b21)}})

	ui_r := Rect{x + 18, y + 18, 324, 144}
	rrect(ui_r, 8, {12, 13, 16, 166})
	stroke(ui_r, 8, 1, {255, 255, 255, 20})
	rrect({x + 29, y + 29, 50, 122}, 4, {255, 255, 255, 20})
	rrect({x + 87, y + 29, 244, 122}, 4, {255, 255, 255, 20})

	circle({x + 216, y + 87}, 9, {56, 189, 248, 64})
	circle({x + 216, y + 87}, 5, hex(0x38bdf8))

	play := Rect{x + 153, y + 74, 54, 54}
	shadow(play, 27, {0, 10}, 28, 0, {0, 0, 0, 115})
	rrect(play, 27, {232, 233, 237, 235})
	draw_icon(.Play, play.x + 17, play.y + 17, 20, 20, BG, 2)

	st := style(.Regular, 12, TEXT)
	bh: f32 = 10 + 12 * 1.45 + 10
	bar := Rect{x, y + 202 - bh, 360, bh}
	// The bar's shade, over the whole video so its corners round with it.
	gradient_stops(r, 10, 180, {{(202 - bh) / 202, {0, 0, 0, 0}}, {1, {0, 0, 0, 140}}})
	cy := bar.y + bh / 2
	at := x + 12
	at += mid_text(at, cy, "0:09", st, 1.45) + 10
	t2 := measure("0:42", st)
	track := (x + 360 - 12 - 12 - 10 - t2 - 10) - at
	rrect({at, cy - 1.5, track, 3}, 1.5, {255, 255, 255, 64})
	rrect({at, cy - 1.5, 52, 3}, 1.5, ACCENT)
	at += track + 10
	at += mid_text(at, cy, "0:42", st, 1.45) + 10
	draw_icon(.Expand, at, cy - 6, 12, 12, TEXT, 2)
}

// caption is the line under a pasted picture: its name, size and the day
// it was pasted, from the owning note's files.
@(private = "file")
caption :: proc(name: string, x, cy: f32) {
	label := name
	for f in file_lines(note(embed_owner)) {
		if f.name != name do continue
		if i := strings.last_index(f.meta, " · "); i >= 0 {
			label = fmt.tprintf("%s · %s · pasted %s", name, f.meta[:i], f.meta[i + len(" · "):])
		} else if f.meta != "" {
			label = fmt.tprintf("%s · %s", name, f.meta)
		}
	}
	draw_icon(.Image, x, cy - 6.5, 13, 13, MUTED)
	mid_text(x + 21, cy, label, style(.Regular, 12, MUTED), PAGE_LH)
}

// draw_pins is the sketch of comments pinned to elements, not pixels.
@(private = "file")
draw_pins :: proc(x, y, w: f32) {
	h := embed_height("comment-pins.png", w)
	rrect({x, y, w, h}, 10, SURFACE)
	m := Rect{x + 18, y + 18, w - 36, 194}
	rrect(m, 8, hex(0x0f1014))
	stroke(m, 8, 1, LINE)
	ox, oy := m.x + 1, m.y + 1
	rrect({ox + 14, oy + 14, 120, 9}, 4, LINE)
	rrect({ox + 14, oy + 34, 220, 80}, 4, LINE)
	rrect({ox + 250, oy + 34, 160, 80}, 4, LINE)
	rrect({ox + 14, oy + 126, 396, 40}, 4, LINE)
	pin :: proc(x, y: f32, label: string) {
		r := Rect{x, y, 24, 24}
		rrect(r, 12, ACCENT)
		stroke(r, 12, 2, hex(0x3b3466))
		st := style(.Bold, 11, BG)
		mid_text(x + 12 - measure(label, st) / 2, y + 12, label, st, 1.45)
	}
	pin(ox + 208, oy + 24, "1")
	pin(ox + 372, oy + 112, "2")
	tip := Rect{ox + 421, oy + 22, 190, 0}
	body := "Stays on the button when the layout reflows."
	bst := style(.Regular, 11, MUTED)
	bh := text_height(170, body, bst, 1.45)
	tip.height = 1 + 8 + 11 * 1.45 + 2 + bh + 8 + 1
	shadow(tip, 7, {0, 10}, 24, 0, {0, 0, 0, 102})
	rrect(tip, 7, CARD)
	stroke(tip, 7, 1, LINE)
	text(tip.x + 11, tip.y + 9, "Pinned to .hero-cta", style(.Semibold, 11, TEXT), 1.45)
	text_block(tip.x + 11, tip.y + 9 + 11 * 1.45 + 2, 170, body, bst, 1.45)
	text(ox + 420, oy + 112, "← pixels: drifts on resize", style(.Italic, 12, AMBER), PAGE_LH)
	caption("comment-pins.png", x + 18, m.y + 194 + 14 + 12 * PAGE_LH / 2)
}

// draw_sketch is the board sketch: three lists of cards and notes on it.
@(private = "file")
draw_sketch :: proc(x, y, w: f32) {
	h := embed_height("board-sketch.png", w)
	rrect({x, y, w, h}, 10, SURFACE)
	top := y + 14
	counts := [3]int{4, 2, 3}
	for c, i in counts {
		l := Rect{x + 22 + f32(i) * 132, top, 120, 202}
		rrect(l, 6, hex(0x0f1014))
		stroke(l, 6, 1, LINE)
		cy := l.y + 1 + 8
		rrect({l.x + 9, cy, 52, 5}, 2.5, LINE)
		cy += 5 + 8
		for k in 0 ..< c {
			card := Rect{l.x + 9, cy, 102, 24}
			if i == 0 && k == 0 {
				rrect(card, 5, hex(0x16161f))
				stroke(card, 5, 1, ACCENT)
			} else {
				rrect(card, 5, hex(0x1d1e24))
			}
			cy += 24 + 8
		}
	}
	nst := style(.Italic, 12, AMBER)
	nx := x + 22 + 3 * 132 + 12
	ny := top + 22
	for line in ([]string{"lists of lists ✓", "same notes → list / table", "card = a note, opens as a page"}) {
		text(nx, ny, line, nst, PAGE_LH)
		ny += 12 * PAGE_LH + 6
	}
	caption("board-sketch.png", x + 22, top + 202 + 18 + 12 * PAGE_LH / 2)
}
