package systemv2

import "app:db"
import "core:fmt"
import "core:os"
import "core:strings"

// Made-up stores for development, dated from now back. "sample" is the
// boards in the designs; "big" is enough cards to be slow; "edge" is text
// that's awkward to lay out. Production starts empty.

SCENARIOS :: []string{"sample", "empty", "big", "edge"}

HOUR :: Time(3600)
DAY :: 24 * HOUR

seed :: proc(scenario: string) -> bool {
	check(db.begin())
	defer check(db.commit())
	switch scenario {
	case "sample":
		seed_sample()
	case "empty":
	case "big":
		seed_big()
	case "edge":
		seed_edge()
	case:
		return false
	}
	return true
}

@(private = "file")
Seed_Card :: struct {
	title:    string,
	labels:   []string,
	body:     string,
	items:    []string, // done ones start with "x "
	comments: int,
	files:    int,
}

@(private = "file")
put_card :: proc(l: List_Id, s: Seed_Card, age: Time) -> Card_Id {
	c := new_card(l, s.title)
	created := now() - age
	check(db.card_set_created(c, created))
	for e in events_of(c) do check(db.event_set_at(e, created))
	changed()
	set_card_body(c, s.body)
	b := list(l).board
	for name in s.labels {
		found: Label_Id
		for lb in labels_of(b) do if label(lb).name == name do found = lb
		if found == 0 do found = new_label(b, name)
		toggle_label(c, found)
	}
	for t in s.items {
		it := add_item(c, strings.trim_prefix(t, "x "))
		set_item_done(it, strings.has_prefix(t, "x "))
	}
	for i in 0 ..< s.comments do comment_at(c, fmt.tprintf("Note %d on this.", i + 1), now() - Time(i + 1) * 5 * HOUR)
	repo := repo_dir()
	for i in 0 ..< s.files do file_at(c, fmt.tprintf("%s/src/%s", repo, SOURCES[i % len(SOURCES)]), "", now() - Time(i + 2) * HOUR)
	return c
}

@(private = "file")
SOURCES := []string{"board.odin", "card.odin", "look.odin", "model.odin", "search.odin", "main.odin"}

@(private = "file")
repo_dir :: proc() -> string {
	cwd, _ := os.get_working_directory(context.temp_allocator)
	return cwd
}

@(private = "file")
comment_at :: proc(c: Card_Id, text: string, at: Time) {
	_, err := db.event_create(c, .Comment, text, at)
	check(err)
	changed()
}

@(private = "file")
activity_at :: proc(c: Card_Id, text: string, at: Time) {
	_, err := db.event_create(c, .Activity, text, at)
	check(err)
	changed()
}

@(private = "file")
file_at :: proc(c: Card_Id, path, name: string, at: Time) -> int {
	i := attach(c, path)
	if i == 0 do return 0
	check(db.file_set_added(i, at))
	changed()
	if name != "" do set_file_name(i, name)
	return i
}

@(private = "file")
lists :: proc(b: Board_Id, names: ..string) -> []List_Id {
	out := make([]List_Id, len(names), context.temp_allocator)
	for n, i in names do out[i] = new_list(b, n)
	return out
}

@(private = "file")
seed_sample :: proc() {
	repo := repo_dir()

	work := new_board("Work")
	wl := lists(work, "Next", "Doing", "Waiting", "Done")
	put_card(
		wl[0],
		{
			title = "Export a day as markdown",
			labels = {"Feature"},
			body = "One file a day, in the folder picked.",
			items = {"Pick the folder", "Write the file", "Open it after"},
		},
		6 * DAY,
	)
	put_card(wl[0], {title = "Quick capture window", labels = {"Feature", "Design"}, comments = 2}, 9 * DAY)
	put_card(wl[0], {title = "Light theme", labels = {"Design"}, files = 4}, 12 * DAY)

	sb := put_card(
		wl[1],
		{
			title = "Scrollbars everywhere",
			labels = {"Bug", "Scrolling"},
			body = "Every scrolling surface gets the same thin bar: the board sideways, lists, the card modal and search results. It shows while scrolling and on hover, then fades.\nShift and the wheel scroll the board sideways.",
			items = {"x Horizontal bar on the board", "Vertical bar in lists and the card modal"},
		},
		25 * DAY,
	)
	for e in events_of(sb) do set_event_text(e, "Added to Next")
	activity_at(sb, "Moved from Next to Doing", now() - 3 * DAY)
	comment_at(sb, "Shift and the wheel went left instead of right. Fixed.", now() - DAY - 2 * HOUR)
	comment_at(sb, "Board one is done. Lists next, then the modal.", now() - 2 * HOUR)
	comment_at(sb, "Checked on a trackpad too.", now() - 3 * HOUR)
	file_at(sb, fmt.tprintf("%s/assets/icon.png", repo), "board-scrollbar.png", now() - 2 * HOUR)
	file_at(sb, fmt.tprintf("%s/src/look.odin", repo), "scrollbar.odin", now() - 2 * HOUR)
	file_at(sb, fmt.tprintf("%s/assets", repo), "screens", now() - 2 * HOUR)
	put_card(wl[1], {title = "Right-click menu on cards", labels = {"Feature"}, body = "Labels and archive."}, 2 * DAY)

	put_card(wl[2], {title = "Invoice for October", labels = {"Admin"}, files = 1}, 4 * DAY)
	put_card(wl[2], {title = "Feedback on the onboarding copy", labels = {"Design"}, comments = 5}, 2 * DAY)

	mark := put_card(wl[3], {title = "App icon mark", labels = {"Design"}, comments = 4, files = 5}, 20 * DAY)
	if cov := file_at(mark, fmt.tprintf("%s/assets/icon.png", repo), "icon.png", now() - 5 * DAY); cov > 0 do set_card_cover(mark, cov)
	put_card(
		wl[3],
		{
			title = "Undo and redo history",
			labels = {"Feature"},
			items = {"x Every change", "x Typing as one step", "x Redo", "x After a move"},
		},
		30 * DAY,
	)
	old := put_card(wl[3], {title = "Old landing page"}, 60 * DAY)
	check(db.card_set_archived(old, now() - 4 * DAY))

	reading := new_board("Reading")
	rl := lists(reading, "To read", "Reading", "Done")
	for t in ([]string{"Scroll physics on the web", "The Pragmatic Programmer", "Designing Data-Intensive Apps"}) do put_card(rl[0], {title = t}, 20 * DAY)
	put_card(rl[1], {title = "Odin by example", labels = {"Language"}}, 10 * DAY)
	for t in ([]string{"Crafting Interpreters", "A Philosophy of Software Design"}) do put_card(rl[2], {title = t}, 40 * DAY)

	home := new_board("Home")
	hl := lists(home, "Next", "Recipes", "Done")
	put_card(hl[0], {title = "Fix the bathroom tap", labels = {"Repair"}}, 5 * DAY)
	put_card(hl[0], {title = "Book the boiler check"}, 3 * DAY)
	oats := put_card(hl[0], {title = "Try the new oat recipe"}, 8 * DAY)
	check(db.card_set_archived(oats, now() - 6 * DAY))
	put_card(
		hl[1],
		{
			title = "Pasta al limone",
			labels = {"Recipe"},
			body = "200g spaghetti, one lemon, butter, parmesan, black pepper.",
		},
		15 * DAY,
	)
	put_card(hl[1], {title = "Oat cookies", labels = {"Recipe"}}, 15 * DAY)
	put_card(hl[2], {title = "Hang the shelves"}, 30 * DAY)

	errands := new_board("Errands")
	el := lists(errands, "Today", "This week", "Done")
	put_card(el[0], {title = "Post office"}, DAY)
	put_card(el[0], {title = "Pharmacy"}, DAY)
	put_card(el[1], {title = "Renew ID", labels = {"Admin"}}, 4 * DAY)
	put_card(el[1], {title = "Return the lamp"}, 4 * DAY)
	put_card(el[2], {title = "Groceries"}, 2 * DAY)
	pass := put_card(el[2], {title = "Renew passport"}, 50 * DAY)
	check(db.card_set_archived(pass, now() - 2 * DAY))

	trip := new_board("Bike trip")
	tl := lists(trip, "Gear", "Route", "Bookings", "Done")
	put_card(tl[0], {title = "Rain jacket"}, 7 * DAY)
	put_card(tl[0], {title = "Spare tube", labels = {"Buy"}}, 7 * DAY)
	put_card(tl[1], {title = "Day 1 · Girona → Olot", labels = {"Route"}}, 7 * DAY)
	put_card(tl[2], {title = "Hostel in Olot", labels = {"Booked"}}, 7 * DAY)
	put_card(tl[3], {title = "Service the bike"}, 9 * DAY)

	last := new_board("Bike trip 2025")
	put_card(new_list(last, "Done"), {title = "Pyrenees loop"}, 300 * DAY)
	check(db.board_set_archived(last, now() - 3 * DAY))
	changed()

	// Label colours as in the designs.
	tint :: proc(b: Board_Id, name: string, t: Tint) {
		for l in labels_of(b) do if label(l).name == name do set_label_tint(l, t)
	}
	tint(work, "Feature", .Sky)
	tint(work, "Design", .Gray)
	tint(work, "Bug", .Red)
	tint(work, "Admin", .Amber)
	tint(work, "Scrolling", .Sky)
	tint(reading, "Language", .Sky)
	tint(home, "Repair", .Amber)
	tint(home, "Recipe", .Green)
	tint(errands, "Admin", .Amber)
	tint(trip, "Buy", .Pink)
	tint(trip, "Route", .Sky)
	tint(trip, "Booked", .Amber)

	check(db.card_set_opened(sb, now() - HOUR))
	changed()
}

// Thousands of cards, for timing and for scrolling far.
@(private = "file")
seed_big :: proc() {
	for bi in 0 ..< 6 {
		b := new_board(fmt.tprintf("Board %d", bi + 1))
		for li in 0 ..< 8 {
			l := new_list(b, fmt.tprintf("List %d.%d", bi + 1, li + 1))
			for ti in 0 ..< 120 {
				put_card(
					l,
					{
						title = fmt.tprintf("card %d.%d.%d with a title of ordinary length", bi + 1, li + 1, ti + 1),
						labels = ti % 3 == 0 ? {"Feature"} : nil,
						items = ti % 5 == 0 ? {"x one", "two"} : nil,
					},
					Time(ti) * HOUR,
				)
			}
		}
	}
}

// Text and shapes that are awkward to lay out.
@(private = "file")
seed_edge :: proc() {
	b := new_board("A board whose name goes on and on well past where its tile ends")
	l := new_list(b, "A list with a very long name that won't fit its header")
	new_list(b, "")
	new_board("")
	put_card(
		l,
		{
			title = "A card whose title is long enough to wrap over three lines, and then keeps going a little more just to be sure",
			labels = {"A long label name", "Bug", "Feature", "Design", "Admin"},
		},
		DAY,
	)
	put_card(l, {title = ""}, DAY)
	put_card(l, {title = "émojis 🎉 and accents: ñandú, Größe, 日本語のテキスト"}, DAY)
	many := make([dynamic]string, context.temp_allocator)
	for i in 0 ..< 40 do append(&many, fmt.tprintf("step %d", i + 1))
	put_card(l, {title = "forty items", items = many[:]}, DAY)
	put_card(l, {title = "averyveryveryveryveryveryveryveryveryveryverylongwordthatcannotwrap"}, DAY)
}
