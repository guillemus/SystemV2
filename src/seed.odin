package systemv2

import "core:strings"

// The made-up notes a first run starts with: the ones the designs show,
// dated from today back, so Today, the board and the pages look as designed.

seed :: proc() {
	T := db.today
	append(&db.notes, Note{deleted = true})

	tags := []Tag {
		{"designobo", .Violet},
		{"product", .Sky},
		{"marketing", .Green},
		{"money", .Amber},
		{"sideproject", .Sky},
		{"personal", .Gray},
		{"idea", .Red},
		{"notes app", .Amber},
		{"research", .Sky},
		{"reading", .Gray},
	}
	for t in tags do append(&db.tags, Tag{strings.clone(t.name), t.tint})

	tg :: proc(names: ..string) -> Tags {
		s: Tags
		for n in names do tags_toggle(&s, tag_named(n))
		return s
	}
	page :: proc(parent: Note_Id, title: string, body := "") -> Note_Id {
		nid := new_note(.Page, parent, title)
		note(nid).body = strings.clone(body)
		return nid
	}
	task :: proc(parent: Note_Id, title: string, tags: Tags = {}, created: Day = 0) -> Note_Id {
		nid := new_note(.Task, parent, title)
		n := note(nid)
		n.tags = tags
		if created != 0 do n.created = created
		n.updated = n.created
		return nid
	}
	today :: proc(nid: Note_Id, since: Day, at: f32) {
		n := note(nid)
		n.day = since
		n.since = since
		n.today_at = at
	}
	done :: proc(nid: Note_Id, on: Day) {
		n := note(nid)
		n.done = true
		n.done_on = on
	}
	log :: proc(nid: Note_Id, day: Day, text: string, minute: i32 = 0, order: f32 = 0) {
		append(&db.logs, Log{note = nid, day = day, minute = minute, text = strings.clone(text), order = order})
	}

	// The tree of notes.
	projects := page(0, "projects")
	dcom := page(projects, "designobo.com")
	designobo := page(dcom, "designobo", "next: [[proper review workflow]], then start marketing\nthe review flow first, everything else waits on it.")
	note(designobo).favorite = true
	research := page(dcom, "Review workflow research", "how Vercel, Figma and Linear pin comments. Feeds [[proper review workflow]].\n- Vercel pins to the element under the cursor, by selector.\n- Figma pins to the frame, so comments move with it.\n- Linear has no pins, comments live on the issue.")
	note(research).tags = tg("research")
	notes_app := page(projects, "notes app", "start from the [[Feature list]], then the screens\n# Screens\n- Today\n- Board, list and table\n- A task and a note as pages")
	feature := page(
		notes_app,
		"Feature list",
		"My notes folder as a web app, just for me. A daily log, a backlog and a knowledge base in one place.\n" +
		"# Core idea\n" +
		"Everything is a note. A note can have fields like `status`, `day` or tags. Tasks and board cards are just notes with those fields, so a board is notes grouped by one field.\n" +
		"# Features\n" +
		"- **Daily log.** One page per day, today on top, past days below it.\n" +
		"- **Today.** A to-do list of what I’m on. Tasks stay on it until they’re done or I send them back to the Backlog.\n" +
		"- **Boards.** Lists of lists, as a Trello board by default, or as a list or table of the same notes.\n" +
		"- **Knowledge base.** Nested notes, links and backlinks, pasted images, any file attached.\n" +
		"- **Search** over everything, one keystroke away.\n" +
		"- **Favorites** for the notes and boards I open all the time.\n" +
		"- **Agents** edit everything through the MCP. Nothing in the UI for it.\n" +
		"![[board-sketch.png]]\n" +
		"# Out for now\n" +
		"Collaboration, note history, reviewing agent edits, custom database fields beyond what boards need, a graph view and templates.",
	)
	note(feature).tags = tg("idea", "notes app")
	note(feature).files = strings.concatenate({"index.md|69 KB · the old log, to import\nboard-sketch.png|214 KB · ", day_short(T)})
	page(notes_app, "Data model", "SQLite, one notes table with fields as JSON\none row per note, see [[Feature list]].")
	afast := page(projects, "afastchat.com")
	page(afast, "landing page", "one screen, one button")
	ideas := page(0, "ideas")
	page(ideas, "pricing", "flat, per person, no seats")
	learning := page(0, "learning")
	page(learning, "odin", "procs over plain data")
	consulting := page(0, "consulting")
	page(consulting, "rates", "")
	watch := page(0, "to watch", "- the curse of pre product market fit\n- a talk on data oriented design")
	note(watch).favorite = true
	page(0, "films", "")

	// Boards.
	backlog := new_note(.Board, 0, "Backlog")
	note(backlog).favorite = true
	list :: proc(board: Note_Id, title: string, tint: Tint) -> Note_Id {
		nid := new_note(.List, board, title)
		note(nid).tint = tint
		return nid
	}
	l_dz := list(backlog, "Designobo", .Violet)
	l_pasta := list(backlog, "quiero pastaaa", .Amber)
	l_eng := list(backlog, "Engineering as marketing", .Green)
	l_side := list(backlog, "Sideprojects", .Sky)
	l_pers := list(backlog, "Personal", .Gray)

	review := task(l_dz, "proper review workflow", tg("designobo", "product"), T)
	note(review).body = strings.clone(
		"Comments pinned to an element survive layout changes. Pinned to pixels they don’t, which breaks on SPAs. Start from what [[Review workflow research]] already has, not from scratch.\n" +
		"![[comment-pins.png]]\n" +
		"> Thumbs up / down shipped. The rest waits on deciding what to do first, see [[today]].",
	)
	d3 := day_short(T - 3)
	note(review).files = strings.concatenate({"vercel-comments.har|22.4 MB · ", d3, "\nreview-flow.html|4 KB · ", d3, "\ncomment-pins.png|182 KB · ", d3})
	decide := task(l_dz, "decide what to do", tg("designobo"), T - 1)
	note(decide).body = strings.clone("Too many threads at once. Pick one a day and write down why.")
	domains := task(l_dz, "custom domains", tg("designobo"), T - 1)
	templates := task(l_dz, "templates", tg("designobo"), T - 1)
	grid := task(l_dz, "make grid feature", tg("designobo", "product"), T - 1)
	docs := task(l_dz, "better docs site", tg("designobo", "marketing"), T - 2)
	task(l_dz, "sections so grouping prototypes is easier", tg("designobo", "product"), T - 3)
	task(l_dz, "prompt to bring a screen to our code", tg("designobo"), T - 4)
	task(l_dz, "20s video in app for onboarding", tg("designobo", "marketing"), T - 5)
	daisy := task(l_dz, "daisyUI trends in my app templates", tg("designobo"), T - 8)
	note(daisy).url = strings.clone("trends.daisyui.com")
	codeview := task(l_dz, "code view", tg("designobo"), T - 1)
	done(codeview, T - 1)
	today(codeview, T - 2, 3)

	consultor := task(l_pasta, "me as the consultor man", tg("money"), T - 17)
	task(consultor, "list three past projects")
	task(consultor, "write the offer")
	task(l_pasta, "bytebridge.company looks terrible, fix it", tg("money", "marketing"), T - 17)

	twitter := task(l_eng, "twitter video: the curse of pre product market fit", tg("marketing"), T - 1)
	task(l_eng, "theme gallery: SEO review", tg("marketing"), T - 10)
	task(l_eng, "UI pattern galleries", tg("marketing", "idea"), T - 26)
	task(l_eng, "where does it hurt: 3D body, then the stretch", tg("idea"), T - 38)
	font := task(l_eng, "font picker", tg("marketing", "designobo"), T - 2)
	done(font, T - 2)

	task(l_side, "actually good directory of OSS projects", tg("sideproject"), T - 36)
	tube := task(l_side, "somethingtube, a nicer version", tg("sideproject", "idea"), T - 12)
	note(tube).media = true
	task(l_side, "faster GitHub front end", tg("sideproject"), T - 54)
	task(l_side, "better axiom.co front end, in datastar", tg("sideproject"), T - 54)
	task(l_side, "screen tracker GUI with odin + raylib", tg("sideproject"), T - 69)
	task(l_side, "datastar MCP driven excel", tg("sideproject", "idea"), T - 77)
	task(l_side, "coinmarketcap but faster", tg("sideproject"), T - 89)

	email := task(l_pers, "solve my email setup", tg("personal"), T - 1)
	task(l_pers, "book the physio", tg("personal"), T - 19)

	reading := new_note(.Board, 0, "Reading & watching")
	l_read := list(reading, "To read", .Sky)
	l_watch := list(reading, "To watch", .Amber)
	l_seen := list(reading, "Done", .Green)
	for t in ([]string{"Data-Oriented Design", "A Philosophy of Software Design", "The Mythical Man-Month", "Shape Up", "Working in Public"}) do task(l_read, t, tg("reading"), T - 20)
	for t in ([]string{"Handmade Hero, day 1", "Casey on clean code", "Mike Acton at CppCon", "Jon Blow on simplicity"}) do task(l_watch, t, tg("reading"), T - 15)
	for t in ([]string{"The Pragmatic Programmer", "Refactoring UI", "Making Software"}) do task(l_seen, t, tg("reading"), T - 30)

	// Subtasks of the review.
	pins := task(review, "pin comments to elements, not pixels")
	done(pins, T - 1)
	thumbs := task(review, "thumbs up / down")
	done(thumbs, T - 1)
	task(review, "sharing the project vs sharing access to the team?")
	task(decide, "fix review")
	task(decide, "start marketing")
	task(decide, "contact first users")

	// Today, in order, with the day's own lines between the tasks.
	today(decide, T, 1)
	today(review, T - 2, 2)
	today(domains, T, 3)
	today(email, T - 1, 4)
	log(0, T, "wrote the [[Feature list]] for the notes app. everything is a note, with fields.", 10 * 60 + 20, 5)
	today(twitter, T, 6)
	today(templates, T, 7)
	today(grid, T, 8)
	today(docs, T, 9)
	fl := task(0, "notes app: feature list", {}, T)
	today(fl, T, 10)
	done(fl, T)
	log(0, T, "review workflow keeps rolling. split it or drop it on monday.", 12 * 60 + 5, 11)

	log(decide, T, "review first, marketing waits on it. see [[proper review workflow]]")
	log(decide, T - 1, "wrote it down so I stop switching between things")
	log(review, T - 4, "new. pulled out of designobo so it stops hiding in there")
	log(review, T - 3, "drew the pins idea, pasted it on the note")
	log(review, T - 2, "read how Vercel pins comments. saved the har, it's on the note.")
	log(review, T - 1, "elements, not pixels. works on SPAs too, since the pin follows the selector.")
	log(review, T, "asked two teams how they share prototypes today. waiting on answers.")
	log(twitter, T, "I made the best multiplayer system of my life, with live cursors and live comments. But nobody to use it with :_(")
	log(twitter, T, "Well, I have me and myself. Hi me.")
	log(twitter, T, "![[video]]")
	log(fl, T, "done, it lives in [[Feature list]]")

	// Earlier days.
	placing := task(0, "better comment placing", {}, T - 3)
	today(placing, T - 3, 2)
	done(placing, T - 1)
	log(placing, T - 1, "almost done, need the comment popover thing to work well")
	note(review).today_at = 2
	note(codeview).today_at = 3

	past :: proc(day: Day, titles: ..string) {
		for t, i in titles {
			nid := task(0, t, {}, day)
			today(nid, day, f32(i + 1))
			done(nid, day)
		}
	}
	past(T - 3, "pricing page copy", "fix login redirect")
	past(T - 4, "write the changelog")
	past(T - 5, "send the invoice", "reply about the workshop", "renew the domain", "clean up the inbox")
	past(T - 8, "move the docs to the new domain", "answer the support backlog")
	past(T - 9, "first draft of the pricing page")

	db.dirty = true
}
