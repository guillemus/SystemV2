#+test
package systemv2

import "app:db"
import "core:os"
import "core:testing"
import "libs:dui"
import dt "libs:dui/testing"

// A reorder keeps a layout node for the gap. Count painted text, since the
// layout and the final order can both be right even with two visible copies.
@(private = "file")
painted_once :: proc(t: ^testing.T, h: ^dt.Harness, label: string) -> Rect {
	rect: Rect
	count := 0
	for cmd in h.out.commands {
		if cmd.kind == .Text && cmd.text == label {
			rect = cmd.rect
			count += 1
		}
	}
	testing.expectf(t, count == 1, "%q painted %d times", label, count)
	return rect
}

@(test)
drag_preview :: proc(t: ^testing.T) {
	if !testing.expect(t, os.set_env("SV2_DB", ":memory:") == nil && db.open() == nil) do return
	defer db.close()
	context.allocator = context.temp_allocator
	b := new_board("First board")
	new_board("Second board")
	l := new_list(b, "First list")
	new_list(b, "Second list")
	c := new_card(l, "First card")
	it := add_item(c, "First item")
	add_item(c, "Second item")
	add_item(c, "Third item")

	h: dt.Harness
	dt.start(&h, drag_screen, size = {1440, 900})
	defer dt.stop(&h)
	h.ui.styles = styles()

	drag_label(t, &h, "First board", {440, 80})
	testing.expect_value(t, boards_live()[1], b)

	app.at = {
		screen = .Board,
		board  = b,
	}
	drag_label(t, &h, "First list", {440, 80})
	testing.expect_value(t, lists_of(b)[1], l)

	drag_label(t, &h, "First card", {-290, 40}, cancel = true)
	testing.expect_value(t, card(c).list, l)

	app.card = c
	// Release over the Add row, one row past the last insertion slot.
	drag_label(t, &h, "First item", {0, 96})
	testing.expect_value(t, items_of(c)[2], it)

	pin_drag(t)
}

@(private = "file")
drag_screen :: proc(u: ^dui.UI, _: rawptr) {
	ui = u
	if app.card != 0 {
		card_modal()
	} else if app.board != 0 {
		board_screen()
	} else {
		boards_screen()
	}
}

@(private = "file")
drag_label :: proc(t: ^testing.T, h: ^dt.Harness, label: string, delta: Vec2, cancel := false) {
	dt.frame(h)
	dt.advance(h, 1)
	start := painted_once(t, h, label)
	from := Vec2{start.x + 8, start.y + 6}
	dt.move(h, from)
	dt.press(h, from)
	// Change direction before the neighbouring items finish moving.
	offsets := []Vec2{delta, {120, 0}, delta}
	for offset in offsets {
		dt.move(h, from + offset)
		held := painted_once(t, h, label)
		testing.expectf(
			t,
			abs(held.x - start.x - offset.x) < 2 && abs(held.y - start.y - offset.y) < 2,
			"%q moved from %v to %v for a pointer delta of %v",
			label,
			start,
			held,
			offset,
		)
	}
	dt.advance(h, 0.3)
	painted_once(t, h, label)
	if _, dragging := dui.dragging(ui, Card_Drag); dragging {
		width: f32
		for cmd in h.out.commands {
			if cmd.kind == .Rect && cmd.color == CARD_HOVER do width = cmd.rect.w
		}
		testing.expect_value(t, width, ui.drag.rect.w)
	}
	if cancel do dt.key(h, .Escape)
	dt.release(h, from + delta)
	released := painted_once(t, h, label)
	dt.advance(h, 0.3)
	settled := painted_once(t, h, label)
	if app.card != 0 do testing.expect_value(t, released, settled)
}

// The model's cache lives on the first test's temp allocator, so this runs inside it.
@(private = "file")
pin_drag :: proc(t: ^testing.T) {
	alpha := new_board("Alpha")
	beta := new_board("Beta")
	gamma := new_board("Gamma")
	pin_toggle(alpha)
	pin_toggle(beta)
	pin_toggle(gamma)

	h: dt.Harness
	dt.start(&h, pins_screen, size = {1440, 900})
	defer dt.stop(&h)
	h.ui.styles = styles()

	dt.frame(&h)
	dt.advance(&h, 1)
	start := painted_once(t, &h, "Alpha")
	last := painted_once(t, &h, "Gamma")
	from := Vec2{start.x + 8, start.y + 6}
	to := Vec2{last.x + last.w, from.y}
	dt.move(&h, from)
	dt.press(&h, from)
	dt.move(&h, from + {20, 0})
	dt.move(&h, to)
	dt.advance(&h, 0.3)
	dt.release(&h, to)
	dt.advance(&h, 0.3)

	testing.expect_value(t, board(beta).pinned, 1)
	testing.expect_value(t, board(gamma).pinned, 2)
	testing.expect_value(t, board(alpha).pinned, 3)
}

@(private = "file")
pins_screen :: proc(u: ^dui.UI, _: rawptr) {
	ui = u
	top_bar()
}
