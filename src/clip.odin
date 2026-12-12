package systemv2

import "core:fmt"
import "core:slice"
import "core:strings"
import "libs:dui"

// Copying. What goes on the clipboard is a reference to paste to a coding agent, which the
// `systemv2` CLI understands. Copied cards and lists can also be pasted back into the app, for
// as long as the clipboard still holds their references.

@(private = "file")
QUOTE_LIMIT :: 80

@(private = "file")
Yank :: struct {
	text:  string,
	cards: [dynamic]Card_Id,
	list:  List_Id,
}

@(private = "file")
yank: Yank

@(private = "file")
quoted :: proc(s: string) -> string {
	line, _ := strings.replace_all(untitled(s), "\n", " ", context.temp_allocator)

	count := 0
	for _, i in line {
		if count == QUOTE_LIMIT do return fmt.tprintf("\"%s…\"", line[:i])

		count += 1
	}
	return fmt.tprintf("\"%s\"", line)
}

board_reference :: proc(b: Board_Id) -> string {
	return fmt.tprintf("SystemV2 board b%d %s", b, quoted(board(b).title))
}

list_reference :: proc(l: List_Id) -> string {
	return fmt.tprintf("SystemV2 list l%d %s", l, quoted(list(l).title))
}

card_reference :: proc(c: Card_Id) -> string {
	return fmt.tprintf("SystemV2 card c%d %s", c, quoted(card(c).title))
}

item_reference :: proc(i: int) -> string {
	entry := item(i)
	return fmt.tprintf(
		"SystemV2 checklist item i%d %s on card c%d %s",
		i,
		quoted(entry.text),
		entry.card,
		quoted(card(entry.card).title),
	)
}

comment_reference :: proc(e: int) -> string {
	entry := event(e)
	return fmt.tprintf(
		"SystemV2 comment e%d %s on card c%d %s",
		e,
		quoted(entry.text),
		entry.card,
		quoted(card(entry.card).title),
	)
}

@(private = "file")
clipboard_write :: proc(text: string, message: string) {
	if ui.host.clipboard_set == nil do return

	ui.host.clipboard_set(ui.host.user, text)
	dui.toast(ui, message, {duration = 2})
}

reference_copy :: proc(text: string) {
	clipboard_write(text, "Copied reference")
}

@(private = "file")
yank_set :: proc(text: string, message: string) {
	delete(yank.text)
	yank.text = strings.clone(text)
	yank.list = 0
	clear(&yank.cards)
	clipboard_write(text, message)
}

cards_copy :: proc(cards: []Card_Id) {
	if len(cards) == 0 do return

	lines := make([]string, len(cards), context.temp_allocator)
	for c, i in cards {
		lines[i] = card_reference(c)
	}

	message := "Copied card"
	if len(cards) > 1 {
		message = fmt.tprintf("Copied %d cards", len(cards))
	}
	yank_set(strings.join(lines, "\n", context.temp_allocator), message)
	append(&yank.cards, ..cards)
}

list_copy :: proc(l: List_Id) {
	yank_set(list_reference(l), "Copied list")
	yank.list = l
}

// What the keys or else the pointer are on, which copy and paste act on.
@(private = "file")
target :: proc() -> (c: Card_Id, l: List_Id) {
	spot, on := nav_spot()
	if on {
		#partial switch spot.kind {
		case .Card:
			c = Card_Id(spot.id)
			l = card(c).list
		case .List, .Add_Card:
			l = List_Id(spot.id)
		}
		return c, l
	}

	c = hovered_card()
	if c != 0 do return c, card(c).list

	return 0, hovered_list()
}

// clip_copy copies the open card, the selected cards, or what's under the keys or the pointer.
clip_copy :: proc() {
	if app.card != 0 {
		cards_copy({app.card})
		return
	}

	if pick_active() {
		cards_copy(pick_ordered())
		return
	}

	c, l := target()
	if c != 0 {
		cards_copy({c})
	} else if l != 0 {
		list_copy(l)
	}
}

// clip_paste puts a copy of what was copied after the card or list the keys or pointer are on.
clip_paste :: proc() {
	if app.screen != .Board || app.card != 0 || ui.host.clipboard_get == nil do return

	if yank.text == "" || ui.host.clipboard_get(ui.host.user, context.temp_allocator) != yank.text do return

	at_card, at_list := target()

	if yank.list != 0 {
		list_paste(yank.list, at_list)
		return
	}

	if at_list == 0 do return

	index := len(cards_of(at_list))
	if at_card != 0 {
		found := slice.linear_search(cards_of(at_list), at_card) or_else index - 1
		index = found + 1
	}

	pasted: Card_Id
	for source in yank.cards {
		if card(source).id == 0 do continue

		pasted = duplicate_card(source, at_list, index)
		index += 1
	}
	if pasted != 0 do nav_to_card(pasted)
}

@(private = "file")
list_paste :: proc(source, after: List_Id) {
	if list(source).id == 0 do return

	lists := lists_of(app.board)
	index := len(lists)
	if after != 0 {
		found := slice.linear_search(lists, after) or_else index - 1
		index = found + 1
	}

	pasted := new_list(app.board, list(source).title, index)
	for c, i in cards_of(source) {
		duplicate_card(c, pasted, i)
	}
	nav_to_list(pasted)
}
