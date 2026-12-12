package systemv2

import "core:fmt"
import "libs:dui"

// dd deletes what the keys, or else the pointer, are on. Boards, lists and cards go to the
// archive; checklist items, comments, files and descriptions are removed. U takes it back.

delete_pressed :: proc() {
	if app.viewer != 0 {
		viewer_delete_shown()
		delete_say("Deleted file")
		return
	}

	if pick_active() {
		cards := pick_ordered()
		for c in cards {
			archive_card(c)
		}
		pick_clear()

		what := "Archived card"
		if len(cards) > 1 {
			what = fmt.tprintf("Archived %d cards", len(cards))
		}
		delete_say(what)
		return
	}

	target := nav_target()
	#partial switch target.kind {
	case .Board:
		archive_board(Board_Id(target.id))
		delete_say("Archived board")
	case .List:
		archive_list(List_Id(target.id))
		delete_say("Archived list")
	case .Card:
		archive_card(Card_Id(target.id))
		delete_say("Archived card")
	case .Title:
		archive_card(Card_Id(target.id))
		close_card()
		delete_say("Archived card")
	case .Description:
		c := Card_Id(target.id)
		if card(c).body == "" do return

		set_card_body(c, "")
		delete_say("Deleted description")
	case .Check, .Item_Text:
		delete_item(target.id)
		delete_say("Deleted item")
	case .File:
		delete_file(target.id)
		delete_say("Deleted file")
	case .Comment:
		delete_event(target.id)
		delete_say("Deleted comment")
	}
}

@(private = "file")
delete_say :: proc(what: string) {
	dui.toast(ui, fmt.tprintf("%s. Press u to undo.", what), {duration = 3})
}
