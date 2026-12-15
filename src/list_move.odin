package systemv2

import "app:db"
import "core:fmt"
import "core:strings"
import "libs:dui"

List_Move :: struct {
	list:     List_Id,
	anchor:   Id,
	creating: bool,
	name:     string,
}

open_list_move :: proc(l: List_Id, anchor: Id) {
	close_list_move()
	app.moving = {
		list   = l,
		anchor = anchor,
	}
}

close_list_move :: proc() {
	delete(app.moving.name)
	app.moving = {}
}

list_move_picker :: proc() {
	m := &app.moving
	l := m.list
	if l == 0 do return
	pid := id("move-list")
	if app.search ||
	   list(l).board != app.board ||
	   list(l).archived != 0 ||
	   dui.layer_dismissed(ui, pid) ||
	   dui.key_pressed(ui, .Escape) {
		close_list_move()
		return
	}

	title := m.creating ? "New board" : fmt.tprintf("Move “%s” to…", untitled(list(l).title))
	if dui.layout_text(ui, title, ts(13, FG, .Semibold), 0, ui.temp).width > 200 do title = "Move list to…"
	panel := dui.Box {
		width        = dui.fixed(280),
		padding      = dui.all(TIGHT),
		gap          = FUSED,
		fill         = POPOVER,
		radius       = 10,
		border       = BORDER,
		border_width = 1,
		shadow       = POP_SHADOW,
		role         = .Dialog,
		label        = title,
	}
	dui.layer_begin(
		ui,
		pid,
		{
			anchor = {to = m.anchor, side = .Bottom, align = .Start, offset = FUSED, placement = .Flip_Shift},
			dismissable = true,
			menu = true,
			box = panel,
		},
	)
	defer dui.layer_end(ui)

	if dui.row(ui, {width = dui.grow(), align = .Center, gap = FUSED}) {
		if icon_button(.Back, 26, "Back").clicked {
			if m.creating {
				m.creating = false
				blur_field()
			} else {
				close_list_move()
				dui.open_menu(ui, id("list-menu", int(l)))
			}
			dui.wake(ui, ui.time + 0.01)
			return
		}
		txt(title, 13, FG, .Semibold, width = dui.grow())
		if icon_button(.X, 26, "Close").clicked {
			close_list_move()
			return
		}
	}

	if m.creating {
		new_destination()
		return
	}

	group := id("move-boards")
	dui.roving_begin(ui, group, every = true)
	first: Id
	selected: Board_Id
	if dui.scroll(ui, {width = dui.grow(), height = dui.fit(0, min(300, ui.size.y - 150))}) {
		for b in boards_live() {
			if b == app.board do continue
			if destination_row(b) do selected = b
			if first == 0 do first = ui.last_id
		}
	}
	if first != 0 do dui.leaf(ui, {width = dui.grow(), height = dui.fixed(1), fill = BORDER})
	create := destination_row(0)
	last := ui.last_id
	if first == 0 do first = last
	dui.roving_end(ui, group, {vertical = true, loop = true, home_end = true, typeahead = true})
	// With the picker opened by mouse, the first arrow enters the group.
	if dui.key_pressed(ui, .Down) do dui.focus(ui, first)
	if dui.key_pressed(ui, .Up) do dui.focus(ui, last)
	if selected != 0 {
		finish_list_move(selected)
	} else if create {
		m.creating = true
		focus_field(id("move-board-name"))
		dui.wake(ui, ui.time + 0.01)
	}
}

@(private = "file")
destination_row :: proc(b: Board_Id) -> bool {
	title := b == 0 ? "New board…" : untitled(board(b).title)
	if dui.row(
		ui,
		{
			width = dui.grow(),
			height = dui.fixed(30),
			padding = {TIGHT, 0, TIGHT, 0},
			align = .Center,
			gap = TIGHT,
			radius = 6,
			hover = {fill = ACCENT},
			clickable = true,
			focusable = true,
			cursor = .Pointer,
			role = .Menu_Item,
			label = title,
			key = u64(b),
		},
	) {
		if b == 0 do icon(.Plus, 14, MUTED)
		txt(title, 13, SECONDARY_FG, width = dui.grow())
	}
	return dui.interact(ui, ui.last_id).clicked
}

@(private = "file")
new_destination :: proc() {
	m := &app.moving
	fid := id("move-board-name")
	f: Ed
	if dui.box(
		ui,
		{
			width = dui.grow(),
			padding = dui.all(TIGHT),
			radius = 8,
			fill = CARD,
			border = focused(fid) ? RING : INPUT,
			border_width = 1,
		},
	) {
		f = edit_field(fid, m.name, {size = 14, color = FG, placeholder = "Board name"})
		if f.changed do set_ui(&m.name, f.text)
		if f.cancelled {
			close_list_move()
			blur_field()
			return
		}
	}
	dui.gap(ui, FUSED)
	if dui.row(ui, {width = dui.grow(), justify = .End}) {
		blank := strings.trim_space(m.name) == ""
		create := button("Create and move", primary = true, disabled = blank)
		if !blank && (create.clicked || f.submitted) do finish_list_move(0)
	}
}

@(private = "file")
moved: struct {
	list:                List_Id,
	source, destination: Board_Id,
	step:                i64,
	until:               f64,
}

@(private = "file")
finish_list_move :: proc(destination: Board_Id) {
	l := app.moving.list
	history_commit()
	b, err := db.list_move_to_board(l, destination, app.moving.name)
	if err != nil {
		message := "Couldn’t move the list. Try again."
		if err == .Constraint do message = "This board has no room for the list’s labels. Choose another board."
		dui.toast(ui, message, {alert = true})
		return
	}

	changed()
	close_list_move()
	blur_field()
	history_commit(typing = false)
	moved = {l, app.board, b, latest_step(), ui.time + 6}
	dui.announce(ui, move_message())
}

@(private = "file")
move_message :: proc() -> string {
	target := untitled(board(moved.destination).title)
	message := fmt.tprintf("Moved “%s” to %s", untitled(list(moved.list).title), target)
	if dui.layout_text(ui, message, ts(13, FG, .Medium), 0, ui.temp).width > 400 {
		return fmt.tprintf("Moved list to %s", target)
	}
	return message
}

move_notice :: proc() {
	if moved.list == 0 do return
	if ui.time >= moved.until || latest_step() != moved.step || moved.source != app.board {
		moved = {}
		return
	}
	dui.wake(ui, moved.until)
	if dui.row(
		ui,
		{
			position = .Absolute,
			anchor = {0.5, 1},
			pivot = {0.5, 1},
			offset = {0, -24},
			width = dui.fit(340, 540),
			padding = {INSET, TIGHT, RELATED, TIGHT},
			gap = RELATED,
			align = .Center,
			radius = 10,
			fill = POPOVER,
			border = INPUT,
			border_width = 1,
			shadow = POP_SHADOW,
			block_pointer = true,
			role = .Status,
		},
	) {
		icon(.Check, 14, FG)
		txt(move_message(), 13, FG, .Medium, width = dui.grow())
		if button("Undo").clicked {
			history_commit()
			if latest_step() == moved.step do history_undo()
			moved = {}
		}
	}
}
