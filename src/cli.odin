package systemv2

import "core:fmt"
import "core:hash"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:sys/posix"
import "core:thread"
import "libs:dui"

// `systemv2 COMMAND ...` reads and changes the boards from a terminal or
// an agent. While the app runs it owns the store, so commands go to it over
// a socket next to the database and run on its main thread between frames;
// otherwise the command opens the store itself. Either way cli_run does it.

CLI_HELP :: `systemv2: boards, lists and cards from the command line.

Usage: systemv2 COMMAND [ARGS] [--json]

Read
  ls [BOARD|LIST]
  show CARD
  search QUERY
  sql QUERY
Change
  add board|list|card|item|comment ...
  edit REF [--title T] [--body TEXT]
  mv CARD LIST
  check|uncheck CARD N
  label|unlabel CARD NAME...
  attach CARD PATH...
  archive|restore REF...

REF is b12, l12 or c12 for a board, list or card, a bare number for a
card, or a title: exact (any case), else a unique part.
--json prints JSON. A TEXT of - reads stdin. Exit 0 ok, 1 error, 2 usage.

systemv2 COMMAND --help for details.
`

@(private = "file")
command_help :: proc(cmd: string) -> (string, bool) {
	switch cmd {
	case "ls":
		return `Usage: systemv2 ls [BOARD|LIST] [--json]

  ls        the boards and their lists
  ls BOARD  a board's lists and cards
  ls LIST   a list's cards
`,
			true
	case "show":
		return `Usage: systemv2 show CARD [--json]

A card: where it is, labels, description, checklist, files, comments.
`,
			true
	case "search":
		return `Usage: systemv2 search QUERY [--json]

Cards whose title or description has QUERY (any case), then comments and
file names.
`,
			true
	case "sql":
		return `Usage: systemv2 sql QUERY [--json]

One read-only statement; rows print tab-separated under a header.

  boards(id, title, pos, archived)
  lists(id, board, title, pos, archived)
  cards(id, list, title, body, pos, labels, cover, created, opened, archived)
  labels(id, board, slot, name, tint)
  items(id, card, text, done, pos)
  events(id, card, kind, text, at)        kind: 0 comment, 1 activity
  files(id, card, kind, path, name, size, w, h, count, added)

Times are unix seconds; archived is 0 or when. A card's labels is a bit
mask of its board's label slots.

  systemv2 sql "select id, title from cards where archived = 0"
`,
			true
	case "add":
		return `Usage: systemv2 add KIND ... [--json]

  add board TITLE
  add list BOARD TITLE
  add card LIST TITLE [--body TEXT]
  add item CARD TEXT          a checklist item
  add comment CARD TEXT

Prints the new row's ref.
`,
			true
	case "edit":
		return `Usage: systemv2 edit REF [--title T] [--body TEXT]

--body sets a card's description. TEXT - reads stdin.
`,
			true
	case "mv":
		return `Usage: systemv2 mv CARD LIST

Moves a card to the end of a list, on any board.
`, true
	case "check", "uncheck":
		return `Usage: systemv2 check CARD N
       systemv2 uncheck CARD N

Ticks or unticks a card's N-th checklist item, from 1.
`,
			true
	case "label", "unlabel":
		return `Usage: systemv2 label CARD NAME...
       systemv2 unlabel CARD NAME...

Puts labels on a card, making them on its board if new, or takes them off.
`,
			true
	case "attach":
		return `Usage: systemv2 attach CARD PATH...

Links files or folders to a card, where they lie.
`, true
	case "archive", "restore":
		return `Usage: systemv2 archive REF...
       systemv2 restore REF...

Archives boards, lists or cards, or brings them back.
`,
			true
	case "seed":
		return `Usage: systemv2 seed SCENARIO [--force]

Replaces the store at $SV2_DB with sample, empty, big or edge.
--force allows the real store.
`,
			true
	}
	return "", false
}

@(private = "file")
cli_help :: proc(args: []string) -> (text: string, code: int, ok: bool) {
	topic: string
	switch args[0] {
	case "help", "-h", "--help":
		if len(args) > 1 do topic = args[1]
	case:
		asked := false
		for a in args {
			if a == "--" do break
			if a == "-h" || a == "--help" {
				asked = true
				break
			}
		}
		if !asked do return
		topic = args[0]
	}
	if topic == "" do return CLI_HELP, 0, true
	if t, found := command_help(topic); found do return t, 0, true
	return fmt.tprintf("systemv2: no command %q; see systemv2 --help\n", topic), 2, true
}

Cli :: struct {
	out:  strings.Builder,
	code: int,
	json: bool,
	opts: map[string]string,
	pos:  [dynamic]string,
	in_:  string,
}

@(private = "file")
cli: Cli

@(private = "file")
VALUE_FLAGS :: []string{"body", "title"}
@(private = "file")
BOOL_FLAGS :: []string{"json"}

// cli_main runs a command given on the command line instead of opening the
// window. It returns the exit code.
cli_main :: proc(args: []string) -> int {
	if text, code, ok := cli_help(args); ok {
		cli_print(text, code)
		return code
	}
	if args[0] == "seed" do return cli_seed(args[1:])
	input := ""
	for a in args do if a == "-" {
		data, err := os.read_entire_file_from_file(os.stdin, context.allocator)
		if err == nil do input = string(data)
		break
	}
	if out, code, ok := cli_send(args, input); ok {
		cli_print(out, code)
		return code
	}
	if !db_open(cli = true) {
		fmt.eprintln("systemv2: the store is locked: the app has it open but doesn't answer on", socket_path())
		return 1
	}
	out, code := cli_run(args, input)
	if !db_save() {
		fmt.eprintln("systemv2: couldn't save:", sqlite3_errmsg(sql))
		return 1
	}
	cli_print(out, code)
	return code
}

@(private = "file")
cli_print :: proc(out: string, code: int) {
	if code == 0 do fmt.print(out)
	else do fmt.eprint(out)
}

// cli_run runs one command on the loaded store and says what it printed,
// heap allocated, and its exit code.
cli_run :: proc(args: []string, input: string) -> (string, int) {
	cli = {}
	cli.out = strings.builder_make()
	cli.in_ = input
	cli.opts = make(map[string]string, context.temp_allocator)
	cli.pos = make([dynamic]string, context.temp_allocator)
	if !parse_args(args) do return strings.to_string(cli.out), cli.code
	cli.json = "json" in cli.opts
	if len(cli.pos) == 0 {
		say(CLI_HELP)
		return strings.to_string(cli.out), 0
	}
	cmd, rest := cli.pos[0], cli.pos[1:]
	switch cmd {
	case "help":
		say(CLI_HELP)
	case "ls":
		cmd_ls(rest)
	case "show":
		if need(rest, 1, "show CARD") do if c := resolve_card(rest[0]); c != 0 do cmd_show(c)
	case "search":
		if need(rest, 1, "search QUERY") do cmd_search(strings.join(rest, " ", context.temp_allocator))
	case "add":
		cmd_add(rest)
	case "edit":
		if need(rest, 1, "edit REF [--title T] [--body TEXT]") do cmd_edit(rest[0])
	case "mv":
		if need(rest, 2, "mv CARD LIST") do cmd_mv(rest[0], rest[1])
	case "check", "uncheck":
		if need(rest, 2, fmt.tprintf("%s CARD N", cmd)) do cmd_check(rest[0], rest[1], cmd == "check")
	case "label", "unlabel":
		if need(rest, 2, fmt.tprintf("%s CARD NAME...", cmd)) do cmd_label(rest[0], rest[1:], cmd == "label")
	case "attach":
		if need(rest, 2, "attach CARD PATH...") do cmd_attach(rest[0], rest[1:])
	case "archive", "restore":
		if need(rest, 1, fmt.tprintf("%s REF...", cmd)) do cmd_archive(rest, cmd == "archive")
	case "sql":
		if need(rest, 1, "sql QUERY") do cmd_sql(strings.join(rest, " ", context.temp_allocator))
	case:
		usage("no command %q; see systemv2 --help", cmd)
	}
	return strings.to_string(cli.out), cli.code
}

@(private = "file")
parse_args :: proc(args: []string) -> bool {
	for i := 0; i < len(args); i += 1 {
		a := args[i]
		if a == "--" {
			append(&cli.pos, ..args[i + 1:])
			break
		}
		if !strings.has_prefix(a, "--") {
			append(&cli.pos, a == "-" ? cli.in_ : a)
			continue
		}
		name, value := a[2:], ""
		has_value := false
		if eq := strings.index_byte(name, '='); eq >= 0 do name, value, has_value = name[:eq], name[eq + 1:], true
		if slice.contains(VALUE_FLAGS, name) {
			if !has_value {
				if i + 1 >= len(args) {
					usage("--%s needs a value", name)
					return false
				}
				i += 1
				value = args[i]
			}
			if value == "-" do value = cli.in_
			cli.opts[name] = value
		} else if slice.contains(BOOL_FLAGS, name) {
			cli.opts[name] = "yes"
		} else {
			usage(
				"no option --%s; see systemv2 %s--help",
				name,
				len(cli.pos) > 0 ? fmt.tprintf("%s ", cli.pos[0]) : "",
			)
			return false
		}
	}
	return true
}

@(private = "file")
say :: proc(format: string, args: ..any) {
	fmt.sbprintf(&cli.out, format, ..args)
}

@(private = "file")
line :: proc(format: string, args: ..any) {
	fmt.sbprintfln(&cli.out, format, ..args)
}

@(private = "file")
fail :: proc(format: string, args: ..any) {
	if cli.code == 0 do cli.code = 1
	fmt.sbprintf(&cli.out, "systemv2: ")
	fmt.sbprintfln(&cli.out, format, ..args)
}

@(private = "file")
usage :: proc(format: string, args: ..any) {
	fail(format, ..args)
	cli.code = 2
}

@(private = "file")
need :: proc(rest: []string, n: int, form: string) -> bool {
	if len(rest) >= n do return true
	cmd := form
	if sp := strings.index_byte(form, ' '); sp >= 0 do cmd = form[:sp]
	usage("usage: systemv2 %s; see systemv2 %s --help", form, cmd)
	return false
}

// Finding what a ref means.

@(private = "file")
Ref :: union {
	Board_Id,
	List_Id,
	Card_Id,
}

@(private = "file")
Ref_Kinds :: bit_set[enum {
	Board,
	List,
	Card,
}]

@(private = "file")
live_board :: proc(b: Board_Id) -> bool {return int(b) > 0 && int(b) < len(db.boards) && !board(b).deleted}
@(private = "file")
live_list :: proc(l: List_Id) -> bool {return(
		int(l) > 0 &&
		int(l) < len(db.lists) &&
		!list(l).deleted &&
		!board(list(l).board).deleted \
	)}
@(private = "file")
live_card :: proc(c: Card_Id) -> bool {return(
		int(c) > 0 &&
		int(c) < len(db.cards) &&
		!card(c).deleted &&
		live_list(card(c).list) \
	)}

// resolve finds the one row of kinds a ref means, or says why not.
@(private = "file")
resolve :: proc(ref: string, kinds: Ref_Kinds) -> Ref {
	s := strings.trim_prefix(ref, "#")
	if len(s) > 0 {
		prefix := s[0]
		num := s
		if prefix == 'b' || prefix == 'l' || prefix == 'c' do num = s[1:]
		if n, ok := strconv.parse_int(num); ok && len(num) > 0 {
			switch {
			case prefix == 'b' && .Board in kinds && live_board(Board_Id(n)):
				return Board_Id(n)
			case prefix == 'l' && .List in kinds && live_list(List_Id(n)):
				return List_Id(n)
			case (prefix == 'c' || num == s) && .Card in kinds && live_card(Card_Id(n)):
				return Card_Id(n)
			}
			fail("no %s %s", kinds_name(kinds), ref)
			return nil
		}
	}
	exact := make([dynamic]Ref, context.temp_allocator)
	part := make([dynamic]Ref, context.temp_allocator)
	match :: proc(title, q: string, r: Ref, exact, part: ^[dynamic]Ref) {
		if strings.equal_fold(title, q) do append(exact, r)
		else if index_fold(title, q) >= 0 do append(part, r)
	}
	if .Board in kinds do for b, i in db.boards do if i > 0 && !b.deleted do match(b.title, s, Board_Id(i), &exact, &part)
	if .List in kinds do for l, i in db.lists do if live_list(List_Id(i)) do match(l.title, s, List_Id(i), &exact, &part)
	if .Card in kinds do for c, i in db.cards do if live_card(Card_Id(i)) do match(c.title, s, Card_Id(i), &exact, &part)
	found := len(exact) > 0 ? exact[:] : part[:]
	if len(found) == 1 do return found[0]
	if len(found) == 0 {
		fail("no %s matches %q", kinds_name(kinds), ref)
		return nil
	}
	fail("%q matches %d; use a ref:", ref, len(found))
	for r in found[:min(len(found), 10)] do line("  %s  %s", ref_name(r), ref_where(r))
	return nil
}

@(private = "file")
resolve_card :: proc(ref: string) -> Card_Id {
	c, _ := resolve(ref, {.Card}).(Card_Id)
	return c
}

@(private = "file")
kinds_name :: proc(k: Ref_Kinds) -> string {
	if k == {.Card} do return "card"
	if k == {.List} do return "list"
	if k == {.Board} do return "board"
	return "board, list or card"
}

@(private = "file")
ref_name :: proc(r: Ref) -> string {
	switch v in r {
	case Board_Id:
		return fmt.tprintf("b%d", v)
	case List_Id:
		return fmt.tprintf("l%d", v)
	case Card_Id:
		return fmt.tprintf("c%d", v)
	}
	return ""
}

@(private = "file")
ref_where :: proc(r: Ref) -> string {
	switch v in r {
	case Board_Id:
		return fmt.tprintf("%s (board)", untitled(board(v).title))
	case List_Id:
		return fmt.tprintf("%s (list on %s)", untitled(list(v).title), untitled(board(list(v).board).title))
	case Card_Id:
		return fmt.tprintf("%s (%s)", untitled(card(v).title), card_path(v))
	}
	return ""
}

@(private = "file")
jstr :: proc(b: ^strings.Builder, s: string) {
	strings.write_byte(b, '"')
	for r in s {
		switch r {
		case '"':
			strings.write_string(b, `\"`)
		case '\\':
			strings.write_string(b, `\\`)
		case '\n':
			strings.write_string(b, `\n`)
		case '\r':
			strings.write_string(b, `\r`)
		case '\t':
			strings.write_string(b, `\t`)
		case:
			if r < 0x20 do fmt.sbprintf(b, `\u%04x`, int(r))
			else do strings.write_rune(b, r)
		}
	}
	strings.write_byte(b, '"')
}

@(private = "file")
jkey :: proc(b: ^strings.Builder, k: string, first := false) {
	if !first do strings.write_byte(b, ',')
	jstr(b, k)
	strings.write_byte(b, ':')
}

@(private = "file")
card_json :: proc(b: ^strings.Builder, c: Card_Id) {
	n := card(c)
	k := card_counts(c)
	fmt.sbprintf(b, `{{"ref":"c%d","title":`, c)
	jstr(b, n.title)
	jkey(b, "board")
	jstr(b, board(board_of(c)).title)
	jkey(b, "list")
	jstr(b, list(n.list).title)
	jkey(b, "labels")
	strings.write_byte(b, '[')
	for l, i in card_labels(c) {
		if i > 0 do strings.write_byte(b, ',')
		jstr(b, label(l).name)
	}
	strings.write_byte(b, ']')
	fmt.sbprintf(
		b,
		`,"items":%d,"done":%d,"comments":%d,"files":%d,"archived":%v}}`,
		k.items,
		k.done,
		k.comments,
		k.files,
		n.archived != 0,
	)
}

@(private = "file")
card_line :: proc(c: Card_Id, indent: string) {
	n := card(c)
	extra := make([dynamic]string, context.temp_allocator)
	for l in card_labels(c) do append(&extra, fmt.tprintf("[%s]", label(l).name))
	k := card_counts(c)
	if k.items > 0 do append(&extra, fmt.tprintf("%d/%d", k.done, k.items))
	if k.comments > 0 do append(&extra, fmt.tprintf("%d comment%s", k.comments, k.comments == 1 ? "" : "s"))
	if k.files > 0 do append(&extra, fmt.tprintf("%d file%s", k.files, k.files == 1 ? "" : "s"))
	if len(extra) == 0 do line("%sc%d  %s", indent, c, untitled(n.title))
	else do line("%sc%d  %s  %s", indent, c, untitled(n.title), strings.join(extra[:], " ", context.temp_allocator))
}

@(private = "file")
cmd_ls :: proc(rest: []string) {
	if len(rest) == 0 {
		if cli.json {
			b := &cli.out
			strings.write_byte(b, '[')
			for bd, i in boards_live() {
				if i > 0 do strings.write_byte(b, ',')
				fmt.sbprintf(b, `{{"ref":"b%d","title":`, bd)
				jstr(b, board(bd).title)
				jkey(b, "lists")
				strings.write_byte(b, '[')
				for l, j in lists_of(bd) {
					if j > 0 do strings.write_byte(b, ',')
					fmt.sbprintf(b, `{{"ref":"l%d","title":`, l)
					jstr(b, list(l).title)
					fmt.sbprintf(b, `,"cards":%d}}`, len(cards_of(l)))
				}
				strings.write_string(b, "]}")
			}
			strings.write_string(b, "]\n")
			return
		}
		for bd in boards_live() {
			line("b%d  %s", bd, untitled(board(bd).title))
			for l in lists_of(bd) do line("  l%d  %s  (%d)", l, untitled(list(l).title), len(cards_of(l)))
		}
		return
	}
	switch r in resolve(rest[0], {.Board, .List}) {
	case Board_Id:
		if cli.json {
			ls_json(lists_of(r))
			return
		}
		for l in lists_of(r) {
			line("l%d  %s", l, untitled(list(l).title))
			for c in cards_of(l) do card_line(c, "  ")
		}
	case List_Id:
		if cli.json {
			ls_json({r})
			return
		}
		for c in cards_of(r) do card_line(c, "")
	case Card_Id:
	}
}

@(private = "file")
ls_json :: proc(ls: []List_Id) {
	b := &cli.out
	strings.write_byte(b, '[')
	for l, i in ls {
		if i > 0 do strings.write_byte(b, ',')
		fmt.sbprintf(b, `{{"ref":"l%d","title":`, l)
		jstr(b, list(l).title)
		jkey(b, "cards")
		strings.write_byte(b, '[')
		for c, j in cards_of(l) {
			if j > 0 do strings.write_byte(b, ',')
			card_json(b, c)
		}
		strings.write_string(b, "]}")
	}
	strings.write_string(b, "]\n")
}

@(private = "file")
cmd_show :: proc(c: Card_Id) {
	n := card(c)
	if cli.json {
		b := &cli.out
		card_json(b, c)
		strings.pop_byte(b)
		jkey(b, "body")
		jstr(b, n.body)
		jkey(b, "checklist")
		strings.write_byte(b, '[')
		for it, i in items_of(c) {
			if i > 0 do strings.write_byte(b, ',')
			strings.write_string(b, `{"text":`)
			jstr(b, db.items[it].text)
			fmt.sbprintf(b, `,"done":%v}}`, db.items[it].done)
		}
		strings.write_byte(b, ']')
		jkey(b, "attachments")
		strings.write_byte(b, '[')
		for f, i in files_of(c) {
			if i > 0 do strings.write_byte(b, ',')
			strings.write_string(b, `{"name":`)
			jstr(b, db.files[f].name)
			jkey(b, "path")
			jstr(b, db.files[f].path)
			strings.write_byte(b, '}')
		}
		strings.write_byte(b, ']')
		jkey(b, "events")
		strings.write_byte(b, '[')
		for e, i in events_of(c) {
			ev := db.events[e]
			if i > 0 do strings.write_byte(b, ',')
			fmt.sbprintf(b, `{{"kind":"%s","at":%d,"text":`, ev.kind == .Comment ? "comment" : "activity", ev.at)
			jstr(b, ev.text)
			strings.write_byte(b, '}')
		}
		strings.write_string(b, "]}\n")
		return
	}
	line("c%d  %s", c, untitled(n.title))
	line("in %s%s", card_path(c), n.archived != 0 ? " (archived)" : "")
	if ls := card_labels(c); len(ls) > 0 {
		names := make([dynamic]string, context.temp_allocator)
		for l in ls do append(&names, label(l).name)
		line("labels: %s", strings.join(names[:], ", ", context.temp_allocator))
	}
	if n.body != "" do line("\n%s", n.body)
	if items := items_of(c); len(items) > 0 {
		line("\nChecklist")
		for it, i in items do line("  %d [%s] %s", i + 1, db.items[it].done ? "x" : " ", db.items[it].text)
	}
	if files := files_of(c); len(files) > 0 {
		line("\nFiles")
		for f in files do line("  %s  %s", db.files[f].name, db.files[f].path)
	}
	if events := events_of(c); len(events) > 0 {
		line("\nComments and activity")
		for e in events {
			ev := db.events[e]
			line("  %s  %s%s", ago(ev.at), ev.kind == .Activity ? "· " : "", ev.text)
		}
	}
}

@(private = "file")
cmd_search :: proc(q: string) {
	hits := make([dynamic]Card_Id, context.temp_allocator)
	for c, i in db.cards {
		if !live_card(Card_Id(i)) do continue
		if index_fold(c.title, q) >= 0 || index_fold(c.body, q) >= 0 do append(&hits, Card_Id(i))
	}
	comments := make([dynamic]int, context.temp_allocator)
	for e, i in db.events do if i > 0 && !e.deleted && e.kind == .Comment && live_card(e.card) && index_fold(e.text, q) >= 0 do append(&comments, i)
	files := make([dynamic]int, context.temp_allocator)
	for f, i in db.files do if i > 0 && !f.deleted && live_card(f.card) && index_fold(f.name, q) >= 0 do append(&files, i)
	if cli.json {
		b := &cli.out
		strings.write_string(b, `{"cards":[`)
		for c, i in hits {
			if i > 0 do strings.write_byte(b, ',')
			card_json(b, c)
		}
		strings.write_string(b, `],"comments":[`)
		for e, i in comments {
			if i > 0 do strings.write_byte(b, ',')
			fmt.sbprintf(b, `{{"card":"c%d","text":`, db.events[e].card)
			jstr(b, db.events[e].text)
			strings.write_byte(b, '}')
		}
		strings.write_string(b, `],"files":[`)
		for f, i in files {
			if i > 0 do strings.write_byte(b, ',')
			fmt.sbprintf(b, `{{"card":"c%d","name":`, db.files[f].card)
			jstr(b, db.files[f].name)
			strings.write_byte(b, '}')
		}
		strings.write_string(b, "]}\n")
		return
	}
	for c in hits do line("c%d  %s  (%s)", c, untitled(card(c).title), card_path(c))
	for e in comments do line("c%d  “%s”  (on %s)", db.events[e].card, db.events[e].text, untitled(card(db.events[e].card).title))
	for f in files do line("c%d  %s  (file on %s)", db.files[f].card, db.files[f].name, untitled(card(db.files[f].card).title))
	if len(hits) + len(comments) + len(files) == 0 {
		fail("nothing matches %q", q)
	}
}

@(private = "file")
cmd_add :: proc(rest: []string) {
	if len(rest) == 0 {
		usage("usage: systemv2 add board|list|card|item|comment ...; see systemv2 add --help")
		return
	}
	text :: proc(rest: []string) -> string {return strings.join(rest, " ", context.temp_allocator)}
	done :: proc(r: string) {
		if cli.json do line(`{{"ref":"%s"}}`, r)
		else do line("%s", r)
	}
	switch rest[0] {
	case "board":
		if need(rest[1:], 1, "add board TITLE") do done(ref_name(new_board(text(rest[1:]))))
	case "list":
		if !need(rest[1:], 2, "add list BOARD TITLE") do return
		if b, ok := resolve(rest[1], {.Board}).(Board_Id); ok do done(ref_name(new_list(b, text(rest[2:]))))
	case "card":
		if !need(rest[1:], 2, "add card LIST TITLE") do return
		if l, ok := resolve(rest[1], {.List}).(List_Id); ok {
			c := new_card(l, text(rest[2:]))
			if body, has := cli.opts["body"]; has do set_text(&card(c).body, body)
			done(ref_name(c))
		}
	case "item":
		if !need(rest[1:], 2, "add item CARD TEXT") do return
		if c := resolve_card(rest[1]); c != 0 {
			add_item(c, text(rest[2:]))
			done(ref_name(c))
		}
	case "comment":
		if !need(rest[1:], 2, "add comment CARD TEXT") do return
		if c := resolve_card(rest[1]); c != 0 {
			add_comment(c, text(rest[2:]))
			done(ref_name(c))
		}
	case:
		usage("can't add %q; see systemv2 add --help", rest[0])
	}
}

@(private = "file")
cmd_edit :: proc(ref: string) {
	r := resolve(ref, {.Board, .List, .Card})
	if r == nil do return
	title, has_title := cli.opts["title"]
	body, has_body := cli.opts["body"]
	if !has_title && !has_body {
		usage("edit needs --title or --body")
		return
	}
	switch v in r {
	case Board_Id:
		if has_title do set_text(&board(v).title, title)
	case List_Id:
		if has_title do set_text(&list(v).title, title)
	case Card_Id:
		if has_title do set_text(&card(v).title, title)
		if has_body do set_text(&card(v).body, body)
	}
	if has_body {
		if _, is_card := r.(Card_Id); !is_card do fail("only cards have a description")
	}
}

@(private = "file")
cmd_mv :: proc(ref, to: string) {
	c := resolve_card(ref)
	if c == 0 do return
	if l, ok := resolve(to, {.List}).(List_Id); ok do move_card(c, l, len(cards_of(l)))
}

@(private = "file")
cmd_check :: proc(ref, nth: string, done: bool) {
	c := resolve_card(ref)
	if c == 0 do return
	n, ok := strconv.parse_int(nth)
	items := items_of(c)
	if !ok || n < 1 || n > len(items) {
		fail("%s has %d checklist items", ref_name(c), len(items))
		return
	}
	db.items[items[n - 1]].done = done
	touch()
}

@(private = "file")
cmd_label :: proc(ref: string, names: []string, on: bool) {
	c := resolve_card(ref)
	if c == 0 do return
	b := board_of(c)
	for name in names {
		found: Label_Id
		for l in labels_of(b) do if strings.equal_fold(label(l).name, name) do found = l
		if found == 0 {
			if !on {
				fail("no label %q on %s", name, untitled(board(b).title))
				continue
			}
			found = new_label(b, name)
		}
		if (int(label(found).slot) in card(c).labels) != on do toggle_label(c, found)
	}
}

@(private = "file")
cmd_attach :: proc(ref: string, paths: []string) {
	c := resolve_card(ref)
	if c == 0 do return
	cwd, _ := os.get_working_directory(context.temp_allocator)
	for p in paths {
		full := strings.has_prefix(p, "/") ? p : fmt.tprintf("%s/%s", cwd, p)
		if !os.exists(full) {
			fail("no file %s", p)
			continue
		}
		attach(c, full)
	}
}

@(private = "file")
cmd_archive :: proc(refs: []string, archive: bool) {
	for ref in refs {
		switch v in resolve(ref, {.Board, .List, .Card}) {
		case Board_Id:
			if archive do archive_board(v)
			else do restore({.Board, i32(v), 0})
		case List_Id:
			if archive do archive_list(v)
			else do restore({.List, i32(v), 0})
		case Card_Id:
			if archive do archive_card(v)
			else do restore({.Card, i32(v), 0})
		}
	}
}

@(private = "file")
cmd_sql :: proc(q: string) {
	if !db_save() {
		fail("couldn't save first: %s", sqlite3_errmsg(sql))
		return
	}
	exec("PRAGMA query_only = 1")
	defer exec("PRAGMA query_only = 0")
	st: ^Stmt
	if sqlite3_prepare_v2(sql, strings.clone_to_cstring(q, context.temp_allocator), -1, &st, nil) != SQLITE_OK {
		fail("%s", sqlite3_errmsg(sql))
		return
	}
	defer sqlite3_finalize(st)
	cols := int(sqlite3_column_count(st))
	b := &cli.out
	if cli.json do strings.write_byte(b, '[')
	else {
		for i in 0 ..< cols {
			if i > 0 do strings.write_byte(b, '\t')
			strings.write_string(b, string(sqlite3_column_name(st, i32(i))))
		}
		if cols > 0 do strings.write_byte(b, '\n')
	}
	rows := 0
	for {
		rc := sqlite3_step(st)
		if rc == SQLITE_DONE do break
		if rc != SQLITE_ROW {
			fail("%s", sqlite3_errmsg(sql))
			return
		}
		if cli.json {
			if rows > 0 do strings.write_byte(b, ',')
			strings.write_byte(b, '{')
		}
		for i in 0 ..< cols {
			c := i32(i)
			if cli.json do jkey(b, string(sqlite3_column_name(st, c)), i == 0)
			else if i > 0 do strings.write_byte(b, '\t')
			switch sqlite3_column_type(st, c) {
			case SQLITE_NULL:
				strings.write_string(b, cli.json ? "null" : "")
			case SQLITE_INTEGER:
				fmt.sbprintf(b, "%d", sqlite3_column_int64(st, c))
			case SQLITE_FLOAT:
				fmt.sbprintf(b, "%v", sqlite3_column_double(st, c))
			case:
				s := string(sqlite3_column_text(st, c))
				if cli.json do jstr(b, s)
				else do strings.write_string(b, s)
			}
		}
		strings.write_byte(b, cli.json ? '}' : '\n')
		rows += 1
	}
	if cli.json do strings.write_string(b, "]\n")
}

// The socket. One connection a command: the client sends its args and
// stdin, each as "length\n" then the bytes, then shuts its side; the app
// answers "code\n" and what the command printed.

socket_path :: proc() -> string {
	path := db_path()
	if path == ":memory:" do return ""
	if !strings.has_prefix(path, "/") {
		cwd, _ := os.get_working_directory(context.temp_allocator)
		path = fmt.tprintf("%s/%s", cwd, path)
	}
	s := fmt.tprintf("%s.sock", path)
	// Socket paths are short on macOS.
	if len(s) >= 100 do s = fmt.tprintf("/tmp/systemv2-%x.sock", hash.fnv32a(transmute([]u8)path))
	return s
}

@(private = "file")
Serve :: struct {
	on:      bool,
	path:    string,
	lock:    sync.Mutex,
	pending: bool,
	args:    []string,
	input:   string,
	reply:   string,
	done:    sync.Sema,
}

@(private = "file")
serve: Serve

@(private = "file")
socket_addr :: proc(path: string) -> posix.sockaddr_un {
	addr: posix.sockaddr_un
	addr.sun_family = .UNIX
	copy(addr.sun_path[:len(addr.sun_path) - 1], path)
	return addr
}

@(private = "file")
dial :: proc(path: string) -> (posix.FD, bool) {
	fd := posix.socket(.UNIX, .STREAM)
	if fd < 0 do return fd, false
	addr := socket_addr(path)
	if posix.connect(fd, (^posix.sockaddr)(&addr), size_of(addr)) != .OK {
		posix.close(fd)
		return fd, false
	}
	return fd, true
}

@(private = "file")
send_all :: proc(fd: posix.FD, data: []u8) -> bool {
	d := data
	for len(d) > 0 {
		k := posix.send(fd, raw_data(d), uint(len(d)), {})
		if k <= 0 do return false
		d = d[k:]
	}
	return true
}

@(private = "file")
recv_all :: proc(fd: posix.FD) -> []u8 {
	out := make([dynamic]u8)
	buf: [16 * 1024]u8
	for {
		k := posix.recv(fd, &buf, len(buf), {})
		if k <= 0 do break
		append(&out, ..buf[:k])
	}
	return out[:]
}

@(private = "file")
read_chunk :: proc(data: ^[]u8) -> (s: string, ok: bool) {
	nl := slice.linear_search(data^, '\n') or_return
	n := strconv.parse_int(string(data[:nl])) or_return
	if nl + 1 + n > len(data) do return "", false
	s = string(data[nl + 1:nl + 1 + n])
	data^ = data[nl + 1 + n:]
	return s, true
}

// cli_send hands a command to the app, if it's running.
@(private = "file")
cli_send :: proc(args: []string, input: string) -> (string, int, bool) {
	path := socket_path()
	if path == "" do return "", 0, false
	fd, ok := dial(path)
	if !ok do return "", 0, false
	defer posix.close(fd)
	b := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&b, "%d\n", len(args))
	for a in args do fmt.sbprintf(&b, "%d\n%s", len(a), a)
	fmt.sbprintf(&b, "%d\n%s", len(input), input)
	if !send_all(fd, transmute([]u8)strings.to_string(b)) do return "", 0, false
	posix.shutdown(fd, .WR)
	reply := string(recv_all(fd))
	nl := strings.index_byte(reply, '\n')
	if nl < 0 do return "systemv2: the app hung up\n", 1, true
	code, _ := strconv.parse_int(reply[:nl])
	return reply[nl + 1:], code, true
}

// cli_serve_init listens for commands while the app runs. A second app on
// the same store stops here.
cli_serve_init :: proc() {
	path := socket_path()
	if path == "" do return
	if fd, ok := dial(path); ok {
		posix.close(fd)
		fmt.eprintfln("systemv2: already open, answering on %s", path)
		os.exit(1)
	}
	// A client gone before its answer mustn't take the app down with it.
	posix.signal(.SIGPIPE, auto_cast posix.SIG_IGN)
	posix.unlink(strings.clone_to_cstring(path, context.temp_allocator))
	fd := posix.socket(.UNIX, .STREAM)
	addr := socket_addr(path)
	if posix.bind(fd, (^posix.sockaddr)(&addr), size_of(addr)) != .OK || posix.listen(fd, 8) != .OK {
		fmt.eprintfln("systemv2: can't listen on %s: %s", path, posix.strerror())
		posix.close(fd)
		return
	}
	serve.on = true
	serve.path = strings.clone(path)
	thread.create_and_start_with_poly_data(fd, serve_loop, self_cleanup = true)
}

cli_serve_stop :: proc() {
	if serve.on do posix.unlink(strings.clone_to_cstring(serve.path, context.temp_allocator))
}

@(private = "file")
serve_loop :: proc(sock: posix.FD) {
	for {
		c := posix.accept(sock, nil, nil)
		if c < 0 do continue
		data := recv_all(c)
		rest := data
		args := make([dynamic]string)
		input := ""
		ok := false
		if count, cok := read_chunk_count(&rest); cok {
			ok = true
			for _ in 0 ..< count {
				a, aok := read_chunk(&rest)
				if !aok {
					ok = false
					break
				}
				append(&args, a)
			}
			if ok do input, ok = read_chunk(&rest)
		}
		reply := "2\nsystemv2: garbled command\n"
		if ok && len(args) > 0 {
			sync.mutex_lock(&serve.lock)
			serve.args, serve.input, serve.pending = args[:], input, true
			sync.mutex_unlock(&serve.lock)
			if ui != nil do dui.wake_from_thread(ui)
			sync.sema_wait(&serve.done)
			reply = serve.reply
		}
		send_all(c, transmute([]u8)reply)
		posix.close(c)
		if ok && len(args) > 0 do delete(reply)
		delete(args)
		delete(data)
	}
}

@(private = "file")
read_chunk_count :: proc(data: ^[]u8) -> (n: int, ok: bool) {
	nl := slice.linear_search(data^, '\n') or_return
	n = strconv.parse_int(string(data[:nl])) or_return
	data^ = data[nl + 1:]
	return n, true
}

// cli_serve_frame runs a command that came in, between frames, and saves
// at once so what it changed is on disk when it answers.
cli_serve_frame :: proc() {
	if !serve.on do return
	sync.mutex_lock(&serve.lock)
	pending := serve.pending
	serve.pending = false
	sync.mutex_unlock(&serve.lock)
	if !pending do return
	out, code := cli_run(serve.args, serve.input)
	if !db_save() {
		code = 1
		serve.reply = fmt.aprintf("1\n%ssystemv2: couldn't save: %s\n", out, sqlite3_errmsg(sql))
	} else {
		serve.reply = fmt.aprintf("%d\n%s", code, out)
	}
	delete(out)
	sync.sema_post(&serve.done)
}

// seed replaces the store with a scenario. It refuses the real store
// unless told --force, since that's your boards.
@(private = "file")
cli_seed :: proc(args: []string) -> int {
	force := false
	name := ""
	for a in args {
		if a == "--force" do force = true
		else do name = a
	}
	if name == "" {
		fmt.eprintfln("usage: systemv2 seed SCENARIO [--force], one of %v", SCENARIOS)
		return 2
	}
	known := false
	for s in SCENARIOS do if s == name do known = true
	if !known {
		fmt.eprintfln("systemv2: no scenario %q, one of %v", name, SCENARIOS)
		return 2
	}
	path := db_path()
	if os.get_env("SV2_DB", context.temp_allocator) == "" && !force {
		fmt.eprintfln("systemv2: %s is your real store; set SV2_DB to seed another, or pass --force", path)
		return 1
	}
	if sp := socket_path(); sp != "" {
		if fd, ok := dial(sp); ok {
			posix.close(fd)
			fmt.eprintfln("systemv2: the app has %s open; quit it first", path)
			return 1
		}
	}
	if path != ":memory:" do for suffix in ([]string{"", "-journal", "-wal", "-shm"}) {
		os.remove(strings.concatenate({path, suffix}, context.temp_allocator))
	}
	db_open()
	seed(name)
	db_save()
	fmt.printfln("seeded %s with %q: %d boards, %d cards", path, name, len(db.boards) - 1, len(db.cards) - 1)
	return 0
}

// cli_serve_waiting says a command came in for the next frame to run.
cli_serve_waiting :: proc() -> bool {
	if !serve.on do return false
	sync.mutex_lock(&serve.lock)
	defer sync.mutex_unlock(&serve.lock)
	return serve.pending
}
