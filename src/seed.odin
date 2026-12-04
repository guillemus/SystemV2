package systemv2

import "core:fmt"
import "core:strings"

// Made-up stores for development, dated from today back. "sample" is a
// few weeks of someone's notes; the others are states worth seeing: nothing
// at all, tasks put off for weeks, a store big enough to be slow, and text
// that's awkward to lay out. Production starts empty.

SCENARIOS :: []string{"sample", "empty", "stale", "big", "edge"}

seed :: proc(scenario: string) -> bool {
	if len(db.notes) == 0 do append(&db.notes, Note{deleted = true})
	switch scenario {
	case "sample":
		seed_sample()
	case "empty":
	case "stale":
		seed_stale()
	case "big":
		seed_big()
	case "edge":
		seed_edge()
	case:
		return false
	}
	db.dirty = true
	return true
}

@(private = "file")
page :: proc(parent: Note_Id, title: string, body := "") -> Note_Id {
	nid := new_note(.Page, parent, title)
	note(nid).body = strings.clone(body)
	return nid
}

@(private = "file")
task :: proc(parent: Note_Id, title: string, created: Day = 0, body := "") -> Note_Id {
	nid := new_note(.Task, parent, title)
	n := note(nid)
	if created != 0 do n.created = created
	n.updated = n.created
	if body != "" do n.body = strings.clone(body)
	return nid
}

@(private = "file")
list :: proc(board: Note_Id, title: string, tint: Tint) -> Note_Id {
	nid := new_note(.List, board, title)
	note(nid).tint = tint
	return nid
}

// today puts a task on a day's list, at its place among the day's lines.
@(private = "file")
today :: proc(nid: Note_Id, since: Day, at: f32) {
	n := note(nid)
	n.day = since
	n.since = since
	n.today_at = at
}

@(private = "file")
done :: proc(nid: Note_Id, on: Day) {
	n := note(nid)
	n.done = true
	n.done_on = on
}

@(private = "file")
log :: proc(nid: Note_Id, day: Day, text: string, order: f32 = 0) {
	append(&db.logs, Log{note = nid, day = day, text = strings.clone(text), order = order})
}

@(private = "file")
seed_sample :: proc() {
	T := db.today

	// Notes, inside notes.
	projects := page(0, "Projects", "What I'm building, one note each.")
	sv2 := page(
		projects,
		"SystemV2",
		"A notes app for me: notes inside notes, a Today list, a board.\nPlan lives on the [[Work]] board. Decisions in [[Data model]].",
	)
	page(
		sv2,
		"Data model",
		"One notes table. A task is a note with a checkbox, a list is a column of a board.\n- lines on a day are their own table\n- links are just [[titles]] in the text",
	)
	page(sv2, "Ideas", "- quick capture from the menu bar\n- export a day as markdown\n- dark and light themes")
	trip := page(
		projects,
		"Bike trip",
		"Girona to Perpignan over three days. Packing list below, route in [[Route]].\n- tent\n- two spare tubes\n- rain jacket",
	)
	page(trip, "Route", "Day 1: Girona, Olot. Day 2: Camprodon. Day 3: over the col to Perpignan.")
	reading := page(0, "Reading notes")
	page(
		reading,
		"A Philosophy of Software Design",
		"Deep modules: a simple interface over a lot of work.\nComplexity is what makes a system hard to change.",
	)
	page(reading, "Shape Up", "Fixed time, variable scope. Appetite before estimate.")
	recipes := page(0, "Recipes")
	page(recipes, "Pasta al limone", "- 200g spaghetti\n- one lemon, zest and juice\n- butter, parmesan, black pepper")
	page(recipes, "Overnight oats", "Oats, milk, yogurt, a spoon of honey. Leave it in the fridge.")
	page(0, "Scratch", "Things to sort later.")

	// Boards.
	work := new_note(.Board, 0, "Work")
	next := list(work, "Next", .Violet)
	doing := list(work, "Doing", .Amber)
	waiting := list(work, "Waiting", .Sky)
	shipped := list(work, "Done", .Green)

	scroll := task(
		doing,
		"Scrollbars everywhere",
		T - 3,
		"Board, pages and Today. Shift and the wheel scroll the board sideways.",
	)
	task(scroll, "vertical bar on pages")
	hbar := task(scroll, "horizontal bar on the board")
	done(hbar, T - 1)
	menu := task(doing, "Right-click menu", T - 2)
	task(next, "Export a day as markdown", T - 6)
	task(next, "Quick capture window", T - 9)
	task(next, "Light theme", T - 12)
	invoice := task(waiting, "Invoice for October", T - 4, "Sent on the 10th, waiting on their accounts team.")
	task(waiting, "Feedback on the onboarding copy", T - 2)
	for t, i in ([]string{"Board drag and drop", "Search palette", "Backlinks rail"}) {
		s := task(shipped, t, T - 20 + Day(i))
		done(s, T - 8 + Day(i))
	}

	read := new_note(.Board, 0, "Reading")
	to_read := list(read, "To read", .Sky)
	reading_now := list(read, "Reading", .Amber)
	finished := list(read, "Read", .Green)
	for t in ([]string{"The Mythical Man-Month", "Working in Public", "Data-Oriented Design"}) do task(to_read, t, T - 20)
	apsd := task(reading_now, "A Philosophy of Software Design", T - 10)
	for t in ([]string{"Shape Up", "The Pragmatic Programmer"}) do done(task(finished, t, T - 40), T - 14)

	home := new_note(.Board, 0, "Home")
	errands := list(home, "Errands", .Gray)
	repairs := list(home, "Repairs", .Red)
	bank := task(errands, "Call the bank about the card", T - 1)
	task(errands, "Renew passport", T - 15)
	task(repairs, "Fix the bike's back brake", T - 5)
	task(repairs, "Kitchen tap drips", T - 25)

	// Today: lines and tasks in the order they were written.
	log(0, T, "Slow morning. Coffee, then straight into the board code.", 1)
	today(scroll, T - 2, 2)
	today(menu, T - 1, 3)
	log(0, T, "Shift and the wheel should go right, not left. Fixed.", 4)
	today(bank, T, 5)
	water := task(0, "Water the plants", T)
	today(water, T, 6)
	done(water, T)
	log(0, T, "Read a chapter of [[A Philosophy of Software Design]] at lunch.", 7)
	today(apsd, T - 3, 8)
	log(scroll, T, "the board one is done, pages next")
	log(menu, T, "rename and delete work from the sidebar now")

	// History.
	log(0, T - 1, "Rainy. Stayed in and worked on [[SystemV2]].", 1)
	today(invoice, T - 1, 2)
	log(invoice, T - 1, "sent a reminder")
	groceries := task(0, "Groceries", T - 1)
	today(groceries, T - 1, 3)
	done(groceries, T - 1)
	log(0, T - 1, "Made [[Pasta al limone]]. Too much lemon.", 4)
	log(0, T - 2, "Planned the [[Bike trip]] route.", 1)
	gym := task(0, "Gym", T - 2)
	today(gym, T - 2, 2)
	done(gym, T - 2)
	log(0, T - 4, "Long call about the onboarding copy, waiting on their notes.", 1)
	for t, i in ([]string{"Board drag and drop", "Pay rent"}) {
		x := task(0, t, T - 8)
		today(x, T - 8, f32(i + 1))
		done(x, T - 8)
	}
	log(0, T - 8, "Good day. Drag and drop finally feels right.", 3)
}

// Tasks put off for days, weeks and months, and old done work.
@(private = "file")
seed_stale :: proc() {
	T := db.today
	b := new_note(.Board, 0, "Backlog")
	l := list(b, "Work", .Violet)
	ages := []int{1, 2, 4, 6, 7, 13, 30, 95}
	for a, i in ages {
		t := task(l, fmt.tprintf("put off for %d days", a), T - Day(a) - 3)
		today(t, T - Day(a), f32(i + 1))
	}
	loose := task(0, "loose task from last month", T - 31)
	today(loose, T - 31, 20)
	for d in 1 ..= 60 {
		if d % 3 != 0 do continue
		t := task(l, fmt.tprintf("finished %d days ago", d), T - Day(d) - 1)
		today(t, T - Day(d), 1)
		done(t, T - Day(d))
		log(t, T - Day(d), "done, finally")
	}
}

// Thousands of notes, for timing and for scrolling far.
@(private = "file")
seed_big :: proc() {
	T := db.today
	for bi in 0 ..< 4 {
		b := new_note(.Board, 0, fmt.tprintf("Board %d", bi + 1))
		for li in 0 ..< 8 {
			l := list(b, fmt.tprintf("List %d.%d", bi + 1, li + 1), Tint(li % 6))
			for ti in 0 ..< 150 {
				t := task(
					l,
					fmt.tprintf("task %d.%d.%d with a title of ordinary length", bi + 1, li + 1, ti + 1),
					T - Day(ti % 90),
				)
				if ti % 7 == 0 do done(t, T - Day(ti % 30))
				if ti < 2 && li < 3 do today(t, T - Day(ti), f32(bi * 100 + li * 10 + ti))
			}
		}
	}
	for a in 0 ..< 10 {
		pa := page(0, fmt.tprintf("area %d", a + 1))
		for p in 0 ..< 10 {
			pp := page(
				pa,
				fmt.tprintf("topic %d.%d", a + 1, p + 1),
				"a few lines\n- with a list\n- and [[area 1]] linked",
			)
			for q in 0 ..< 10 do page(pp, fmt.tprintf("note %d.%d.%d", a + 1, p + 1, q + 1), "short")
		}
	}
	for d in 0 ..< 365 do for k in 0 ..< 6 do log(0, T - Day(d), fmt.tprintf("a line written on day -%d, number %d", d, k + 1), f32(k))
}

// Text and shapes that are awkward to lay out.
@(private = "file")
seed_edge :: proc() {
	T := db.today
	b := new_note(.Board, 0, "A board whose name goes on and on well past where the sidebar ends")
	l := list(b, "A list with a very long name that won't fit its column", .Red)
	list(b, "", .Gray)
	new_note(.Board, 0, "Board with no lists")
	long := task(
		l,
		"A task whose title is long enough to wrap over three lines on a card, and then keeps going a little more just to be sure",
		T,
	)
	today(long, T, 1)
	task(l, "", T)
	task(l, "émojis 🎉 and accents: ñandú, Größe, 日本語のテキスト", T)
	many := task(l, "forty subtasks", T)
	for i in 0 ..< 40 do task(many, fmt.tprintf("step %d", i + 1))
	today(many, T, 2)
	deep := Note_Id(0)
	for i in 0 ..< 12 do deep = page(deep, fmt.tprintf("level %d", i + 1))
	body := strings.builder_make(context.temp_allocator)
	for i in 0 ..< 200 do fmt.sbprintf(&body, "paragraph %d. **bold**, *italic*, `code`, a [[level 1]] link and a [[missing note]] link.\n", i + 1)
	page(0, "a very long page", strings.to_string(body))
	page(0, "")
	log(0, T, strings.repeat("a line with no spaces at all ", 1, context.temp_allocator), 3)
	log(
		0,
		T,
		"averyveryveryveryveryveryveryveryveryveryveryveryveryveryveryveryveryveryveryverylongwordthatcannotwrap",
		4,
	)
}
