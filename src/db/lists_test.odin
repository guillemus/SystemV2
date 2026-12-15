#+test
package db

import "core:testing"

@(test)
test_list_move_translates_board_labels :: proc(t: ^testing.T) {
	testing.expect(t, open_at(":memory:") == nil)
	defer close()
	a := context.temp_allocator
	work, _ := board_create("Work", 1)
	home, _ := board_create("Home", 2)
	list, _ := list_create(work, "Doing", 2.5)
	list_create(home, "Next", 10)
	c, _ := card_create(list, "First", 1, 0)
	hidden, _ := card_create(list, "Archived", 2, 0)
	card_set_archived(hidden, 20)
	label_create(work, 0, "Bug", .Red)
	label_create(work, 1, "Idea", .Sky)
	label_create(work, 2, "Unused", .Amber)
	label_create(home, 0, "Idea", .Green)
	label_create(home, 1, "Bug", .Red)
	card_set_labels(c, 1)
	card_set_labels(hidden, 3)
	testing.expect_value(t, history_init(), Error.None)

	_, err := list_move_to_board(list, home)
	testing.expect_value(t, err, Error.None)
	moved, _ := list_get(list, a)
	testing.expect_value(t, moved.board, home)
	testing.expect_value(t, moved.pos, f32(11))
	labels, _ := label_list(home, a)
	if testing.expect_value(t, len(labels), 3) {
		testing.expect_value(t, labels[2].name, "Idea")
		testing.expect_value(t, labels[2].tint, Tint.Sky)
	}
	first, _ := card_get(c, a)
	archived, _ := card_get(hidden, a)
	testing.expect_value(t, first.labels, i64(2))
	testing.expect_value(t, archived.labels, i64(6))
	testing.expect_value(t, archived.archived, i64(20))

	end, _ := history_mark()
	_, _, err = history_apply(1, end)
	testing.expect_value(t, err, Error.None)
	back, _ := list_get(list, a)
	testing.expect_value(t, back.board, work)
	testing.expect_value(t, back.pos, f32(2.5))
	restored, _ := card_get(hidden, a)
	testing.expect_value(t, restored.labels, i64(3))
	remaining, _ := label_list(home, a)
	testing.expect_value(t, len(remaining), 2)
}

@(test)
test_list_move_creates_board_in_one_step :: proc(t: ^testing.T) {
	testing.expect(t, open_at(":memory:") == nil)
	defer close()
	a := context.temp_allocator
	work, _ := board_create("Work", 1)
	list, _ := list_create(work, "Doing", 4)
	testing.expect_value(t, history_init(), Error.None)
	_, blank := list_move_to_board(list, 0, "   ")
	testing.expect_value(t, blank, Error.No_Rows)
	b, err := list_move_to_board(list, 0, " Desktop ")
	testing.expect_value(t, err, Error.None)
	created, _ := board_get(b, a)
	testing.expect_value(t, created.title, "Desktop")
	moved, _ := list_get(list, a)
	testing.expect_value(t, moved.board, b)
	testing.expect_value(t, moved.pos, f32(1))

	end, _ := history_mark()
	from, to, undo_err := history_apply(1, end)
	testing.expect_value(t, undo_err, Error.None)
	_, gone := board_get(b, a)
	testing.expect_value(t, gone, Error.No_Rows)
	back, _ := list_get(list, a)
	testing.expect_value(t, back.board, work)
	_, _, redo_err := history_apply(from, to)
	testing.expect_value(t, redo_err, Error.None)
	again, _ := list_get(list, a)
	testing.expect_value(t, again.board, b)
}

@(test)
test_list_move_rolls_back_if_labels_do_not_fit :: proc(t: ^testing.T) {
	testing.expect(t, open_at(":memory:") == nil)
	defer close()
	work, _ := board_create("Work", 1)
	home, _ := board_create("Home", 2)
	list, _ := list_create(work, "Doing", 1)
	c, _ := card_create(list, "First", 1, 0)
	label_create(work, 0, "Bug", .Red)
	label_create(work, 1, "Idea", .Sky)
	card_set_labels(c, 3)
	for i in 0 ..< 63 do label_create(home, u8(i), "Other", .Gray)
	testing.expect_value(t, history_init(), Error.None)

	_, err := list_move_to_board(list, home)
	testing.expect_value(t, err, Error.Constraint)
	unchanged, _ := list_get(list, context.temp_allocator)
	testing.expect_value(t, unchanged.board, work)
	labels, _ := label_list(home, context.temp_allocator)
	testing.expect_value(t, len(labels), 63)
	end, _ := history_mark()
	testing.expect_value(t, end, i64(0))
}
