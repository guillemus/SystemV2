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

// `systemv2 COMMAND ...` reads and changes the store from a terminal or an
// agent. While the app runs it owns the store, so commands go to it over a
// socket next to the database and run on its main thread between frames;
// otherwise the command opens the store itself. Either way cli_run does it.

CLI_HELP :: `systemv2: notes, tasks and boards from the command line.

Usage: systemv2 COMMAND [ARGS] [--json]

Read
  ls [today|unfiled|boards|pages|REF] [--done]
  show REF
  search QUERY
  sql QUERY
Change
  add task|sub|page|board|list ...
  log TEXT [--on REF]
  edit REF [--title T] [--body TEXT] [--append TEXT]
  done|undone REF...
  today|untoday REF...
  mv REF TO
  rm REF...

Boards hold lists, lists hold tasks, tasks hold subtasks; a task on no list
is unfiled. Pages nest in a tree. Today shows the day's lines and the tasks
put on it until they're done.

REF is an id (12 or #12) or a title: exact (any case), else a unique part.
--json prints JSON. A TEXT of - reads stdin. Exit 0 ok, 1 error, 2 usage.

systemv2 COMMAND --help for details.
`

// command_help is the --help of one command.
@(private = "file")
command_help :: proc(cmd: string) -> (string, bool) {
	switch cmd {
	case "ls":
		return `Usage: systemv2 ls [WHAT] [--done] [--json]

  ls           counts for today and unfiled, boards and lists, pages
  ls today     today's lines and tasks, in the order they were written
  ls unfiled   open tasks on no list
  ls boards    boards and their lists, with open counts
  ls pages     the page tree
  ls REF       a board's lists and tasks, a list's tasks, a task's
               subtasks, a page's pages

--done  with ls REF, done tasks too
`,
			true
	case "show":
		return `Usage: systemv2 show REF [--json]

A note's fields, body, subtasks or pages, and log.
`, true
	case "search":
		return `Usage: systemv2 search QUERY [--json]

Notes whose title or body has QUERY (any case), then matching log lines.
`,
			true
	case "sql":
		return `Usage: systemv2 sql QUERY [--json]

One read-only statement; rows print tab-separated under a header.

  notes(id, kind, parent, title, body, done, done_on, created, updated,
        deleted, ...)
  logs(id, note, day, minute, text, deleted, ...)

kind: 0 page, 1 board, 2 list, 3 task. parent 0 is the top. Days count from
1970-01-01. A log with note 0 is a line on that day's Today. Skip deleted = 1.

  systemv2 sql "select id, title from notes where kind = 3 and done = 0 and deleted = 0"
`,
			true
	case "add":
		return `Usage: systemv2 add KIND ... [--json]

  add task TITLE [--list LIST] [--today] [--body TEXT]   no --list: unfiled
  add sub TASK TITLE                                     a subtask
  add page TITLE [--in PAGE] [--body TEXT]               no --in: top level
  add board TITLE
  add list BOARD TITLE

Prints the new note's id.
`,
			true
	case "log":
		return `Usage: systemv2 log TEXT [--on REF] [--json]

A line on Today, or with --on on a task's or page's log.
`,
			true
	case "edit":
		return `Usage: systemv2 edit REF [--title T] [--body TEXT] [--append TEXT] [--json]

--body replaces the body, --append adds a line to it. TEXT - reads stdin.
`,
			true
	case "done", "undone":
		return `Usage: systemv2 done REF...
       systemv2 undone REF...

Ticks tasks, or unticks them.
`, true
	case "today", "untoday":
		return `Usage: systemv2 today REF...
       systemv2 untoday REF...

Puts tasks on Today, where they stay until done, or takes them off.
`,
			true
	case "mv":
		return `Usage: systemv2 mv REF TO [--json]

  task  to a LIST, a TASK (as its subtask) or unfiled
  page  to a PAGE or root
  list  to a BOARD
`,
			true
	case "rm":
		return `Usage: systemv2 rm REF...

Deletes notes and everything under them.
`, true
	case "seed":
		return `Usage: systemv2 seed SCENARIO [--force]

Replaces the store at $SV2_DB with sample, empty, stale, big or edge.
--force allows the real store.
`,
			true
	}
	return "", false
}

// cli_help answers help, -h and --help, alone or after a command.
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
VALUE_FLAGS :: []string{"list", "body", "title", "on", "in", "append"}
@(private = "file")
BOOL_FLAGS :: []string{"json", "done", "today"}

// cli_main runs a command given on the command line instead of opening the
// window. It returns the exit code.
cli_main :: proc(args: []string) -> int {
	if text, code, ok := cli_help(args); ok {
		cli_print(text, code)
		return code
	}
	switch args[0] {
	case "seed":
		return cli_seed(args[1:])
	}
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
	db.today = current_day()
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
		say_out(CLI_HELP)
		return strings.to_string(cli.out), 0
	}
	cmd, rest := cli.pos[0], cli.pos[1:]
	switch cmd {
	case "help":
		say_out(CLI_HELP)
	case "ls":
		cmd_ls(rest)
	case "show":
		if need(rest, 1, "show REF") do cmd_show(rest[0])
	case "search":
		if need(rest, 1, "search QUERY") do cmd_search(strings.join(rest, " ", context.temp_allocator))
	case "add":
		cmd_add(rest)
	case "log":
		if need(rest, 1, "log TEXT [--on TASK]") do cmd_log(strings.join(rest, " ", context.temp_allocator))
	case "edit":
		if need(rest, 1, "edit REF [--title T] [--body TEXT] [--append TEXT]") do cmd_edit(rest[0])
	case "done", "undone", "today", "untoday", "rm":
		if need(rest, 1, fmt.tprintf("%s REF...", cmd)) do cmd_each(cmd, rest)
	case "mv":
		if need(rest, 2, "mv REF TO") do cmd_mv(rest[0], rest[1])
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
			append(&cli.pos, a)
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
say_out :: proc(format: string, args: ..any) {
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

@(private = "file")
opt :: proc(name: string) -> (string, bool) {
	v, ok := cli.opts[name]
	return v, ok
}

// Finding notes.

@(private = "file")
Kinds :: bit_set[Kind]
@(private = "file")
ANY :: Kinds{.Page, .Board, .List, .Task}

// resolve finds the one note of kinds a ref means, or says why not and
// gives 0.
@(private = "file")
resolve :: proc(ref: string, kinds := ANY) -> Note_Id {
	s := strings.trim_prefix(ref, "#")
	if v, ok := strconv.parse_int(s); ok {
		n := note(Note_Id(v))
		if v <= 0 || v >= len(db.notes) || n.deleted {
			fail("no note #%d", v)
			return 0
		}
		if n.kind not_in kinds {
			fail("#%d is a %s, not a %s", v, kind_name(Note_Id(v)), kinds_name(kinds))
			return 0
		}
		return Note_Id(v)
	}
	exact := make([dynamic]Note_Id, context.temp_allocator)
	part := make([dynamic]Note_Id, context.temp_allocator)
	for n, i in db.notes {
		if i == 0 || n.deleted || n.kind not_in kinds do continue
		if strings.equal_fold(n.title, ref) do append(&exact, Note_Id(i))
		else if index_fold(n.title, ref) >= 0 do append(&part, Note_Id(i))
	}
	found := len(exact) > 0 ? exact[:] : part[:]
	switch len(found) {
	case 1:
		return found[0]
	case 0:
		fail("no %s called %q", kinds_name(kinds), ref)
	case:
		fail("%q could be %d notes; give an id:", ref, len(found))
		for nid, k in found {
			if k == 12 {
				line("  ...")
				break
			}
			line("  #%d %s %q%s", nid, kind_name(nid), note(nid).title, where_suffix(nid))
		}
	}
	return 0
}

@(private = "file")
kind_name :: proc(nid: Note_Id) -> string {
	if is_subtask(nid) do return "subtask"
	switch note(nid).kind {
	case .Page:
		return "page"
	case .Board:
		return "board"
	case .List:
		return "list"
	case .Task:
		return "task"
	}
	return ""
}

@(private = "file")
kinds_name :: proc(k: Kinds) -> string {
	if k == ANY do return "note"
	names := make([dynamic]string, context.temp_allocator)
	if .Page in k do append(&names, "page")
	if .Board in k do append(&names, "board")
	if .List in k do append(&names, "list")
	if .Task in k do append(&names, "task")
	return strings.join(names[:], " or ", context.temp_allocator)
}

// where_of says where a note sits: "Backlog / Doing", "unfiled", "in task
// #4", "projects / notes app".
@(private = "file")
where_of :: proc(nid: Note_Id) -> string {
	n := note(nid)
	switch n.kind {
	case .Task:
		if is_subtask(nid) do return fmt.tprintf("under #%d %s", n.parent, note(n.parent).title)
		if n.parent == 0 do return "unfiled"
		b, l := board_of(nid)
		return fmt.tprintf("%s / %s", note(b).title, note(l).title)
	case .List:
		return note(n.parent).title
	case .Page:
		return path_of(nid)
	case .Board:
	}
	return ""
}

@(private = "file")
where_suffix :: proc(nid: Note_Id) -> string {
	w := where_of(nid)
	return w == "" ? "" : fmt.tprintf(" (%s)", w)
}

@(private = "file")
iso :: proc(d: Day) -> string {
	if d == 0 do return ""
	y, m, dd := civil(d)
	return fmt.tprintf("%04d-%02d-%02d", y, m, dd)
}

// unfiled_tasks are the open tasks on no list, such as those made on Today.
@(private = "file")
unfiled_tasks :: proc() -> []Note_Id {
	out := make([dynamic]Note_Id, context.temp_allocator)
	for &n, i in db.notes do if i > 0 && !n.deleted && n.kind == .Task && n.parent == 0 && !n.done do append(&out, Note_Id(i))
	return out[:]
}

// task_line is a task in one line: "#12 [ ] title  · today  · 1/3 subtasks".
@(private = "file")
task_line :: proc(nid: Note_Id, indent: int, with_where := false) {
	n := note(nid)
	b := strings.builder_make(context.temp_allocator)
	for _ in 0 ..< indent do strings.write_string(&b, "  ")
	fmt.sbprintf(&b, "#%d [%s] %s", nid, n.done ? "x" : " ", n.title)
	if with_where do fmt.sbprintf(&b, "  · %s", where_of(nid))
	if n.kind == .Task && on_today(n) && !n.done do strings.write_string(&b, "  · today")
	if n.done && n.done_on != 0 do fmt.sbprintf(&b, "  · done %s", day_short(n.done_on))
	if d, t := subtask_counts(nid); t > 0 do fmt.sbprintf(&b, "  · %d/%d subtasks", d, t)
	line("%s", strings.to_string(b))
}

@(private = "file")
task_tree :: proc(nid: Note_Id, indent: int, with_where := false) {
	task_line(nid, indent, with_where)
	for s in children(nid, .Task) do task_tree(s, indent + 1)
}

// JSON.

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

// note_json writes a note as an object; deep adds its body and, for tasks,
// subtasks as objects.
@(private = "file")
note_json :: proc(b: ^strings.Builder, nid: Note_Id, deep := false) {
	n := note(nid)
	strings.write_byte(b, '{')
	jkey(b, "id", true)
	fmt.sbprintf(b, "%d", nid)
	jkey(b, "kind")
	jstr(b, kind_name(nid))
	jkey(b, "title")
	jstr(b, n.title)
	jkey(b, "parent")
	fmt.sbprintf(b, "%d", n.parent)
	jkey(b, "where")
	jstr(b, where_of(nid))
	if n.kind == .Task {
		jkey(b, "done")
		fmt.sbprintf(b, "%v", n.done)
		jkey(b, "done_on")
		jstr(b, iso(n.done_on))
		jkey(b, "unfiled")
		fmt.sbprintf(b, "%v", n.parent == 0)
		jkey(b, "today")
		fmt.sbprintf(b, "%v", on_today(n) && !n.done)
	}
	jkey(b, "created")
	jstr(b, iso(n.created))
	jkey(b, "updated")
	jstr(b, iso(n.updated))
	if deep {
		jkey(b, "body")
		jstr(b, n.body)
	}
	if n.kind == .Task {
		jkey(b, "subtasks")
		strings.write_byte(b, '[')
		for s, k in children(nid, .Task) {
			if k > 0 do strings.write_byte(b, ',')
			note_json(b, s, deep)
		}
		strings.write_byte(b, ']')
	}
	strings.write_byte(b, '}')
}

@(private = "file")
notes_json :: proc(ids: []Note_Id, deep := false) {
	b := &cli.out
	strings.write_byte(b, '[')
	for nid, k in ids {
		if k > 0 do strings.write_byte(b, ',')
		note_json(b, nid, deep)
	}
	strings.write_string(b, "]\n")
}

@(private = "file")
log_json :: proc(b: ^strings.Builder, li: int) {
	l := db.logs[li]
	strings.write_byte(b, '{')
	jkey(b, "day", true)
	jstr(b, iso(l.day))
	jkey(b, "task")
	fmt.sbprintf(b, "%d", l.note)
	jkey(b, "text")
	jstr(b, l.text)
	strings.write_byte(b, '}')
}

// Reading.

@(private = "file")
open_tasks :: proc(parent: Note_Id) -> []Note_Id {
	out := make([dynamic]Note_Id, context.temp_allocator)
	for t in children(parent, .Task) do if "done" in cli.opts || !note(t).done do append(&out, t)
	return out[:]
}

@(private = "file")
cmd_ls :: proc(rest: []string) {
	what := len(rest) > 0 ? strings.join(rest, " ", context.temp_allocator) : ""
	switch what {
	case "":
		ls_overview()
	case "today":
		ls_today()
	case "unfiled":
		tasks := unfiled_tasks()
		if cli.json do notes_json(tasks)
		else {
			if len(tasks) == 0 do line("No unfiled tasks.")
			for t in tasks do task_tree(t, 0)
		}
	case "boards":
		ls_boards(false)
	case "pages":
		if cli.json do pages_json(&cli.out, 0)
		else do page_tree(0, 0)
	case:
		nid := resolve(what)
		if nid == 0 do return
		ls_note(nid)
	}
}

@(private = "file")
ls_overview :: proc() {
	if cli.json {
		b := &cli.out
		strings.write_byte(b, '{')
		jkey(b, "today", true)
		fmt.sbprintf(b, "%d", today_count())
		jkey(b, "unfiled")
		fmt.sbprintf(b, "%d", len(unfiled_tasks()))
		jkey(b, "boards")
		boards_json(b)
		jkey(b, "pages")
		pages_json(b, 0)
		strings.write_string(b, "}\n")
		return
	}
	line("Today: %d open (ls today)", today_count())
	line("Unfiled: %d (ls unfiled)", len(unfiled_tasks()))
	line("")
	ls_boards(true)
	line("")
	line("Pages:")
	page_tree(0, 1)
}

@(private = "file")
boards_json :: proc(b: ^strings.Builder) {
	strings.write_byte(b, '[')
	for bd, k in of_kind(.Board) {
		if k > 0 do strings.write_byte(b, ',')
		strings.write_byte(b, '{')
		jkey(b, "id", true)
		fmt.sbprintf(b, "%d", bd)
		jkey(b, "title")
		jstr(b, note(bd).title)
		jkey(b, "lists")
		strings.write_byte(b, '[')
		for l, j in children(bd, .List) {
			if j > 0 do strings.write_byte(b, ',')
			fmt.sbprintf(b, `{{"id":%d,"title":`, l)
			jstr(b, note(l).title)
			fmt.sbprintf(b, `,"open":%d}}`, len(open_tasks(l)))
		}
		strings.write_string(b, "]}")
	}
	strings.write_byte(b, ']')
}

@(private = "file")
pages_json :: proc(b: ^strings.Builder, parent: Note_Id) {
	strings.write_byte(b, '[')
	for p, k in children(parent, .Page) {
		if k > 0 do strings.write_byte(b, ',')
		fmt.sbprintf(b, `{{"id":%d,"title":`, p)
		jstr(b, note(p).title)
		strings.write_string(b, `,"pages":`)
		pages_json(b, p)
		strings.write_byte(b, '}')
	}
	strings.write_byte(b, ']')
}

@(private = "file")
ls_boards :: proc(heading: bool) {
	if cli.json {
		boards_json(&cli.out)
		strings.write_byte(&cli.out, '\n')
		return
	}
	if heading do line("Boards:")
	boards := of_kind(.Board)
	if len(boards) == 0 do line("  none")
	for bd in boards {
		line("  #%d %s", bd, note(bd).title)
		for l in children(bd, .List) do line("    #%d %s (%d open)", l, note(l).title, len(open_tasks(l)))
	}
}

@(private = "file")
page_tree :: proc(parent: Note_Id, indent: int) {
	pages := children(parent, .Page)
	if parent == 0 && len(pages) == 0 do line("  none")
	for p in pages {
		line("%s#%d %s", strings.repeat("  ", indent, context.temp_allocator), p, note(p).title)
		page_tree(p, indent + 1)
	}
}

// ls_today lists Today in its order: tasks with their subtasks, and the
// day's own lines.
@(private = "file")
ls_today :: proc() {
	Item :: struct {
		at:   f32,
		task: Note_Id,
		li:   int,
	}
	items := make([dynamic]Item, context.temp_allocator)
	for t in today_tasks() do append(&items, Item{note(t).today_at, t, -1})
	for l, i in db.logs do if !l.deleted && l.note == 0 && l.day == db.today do append(&items, Item{l.order, 0, i})
	slice.stable_sort_by(items[:], proc(a, b: Item) -> bool {return a.at < b.at})
	if cli.json {
		b := &cli.out
		strings.write_byte(b, '[')
		for it, k in items {
			if k > 0 do strings.write_byte(b, ',')
			if it.task != 0 do note_json(b, it.task)
			else do log_json(b, it.li)
		}
		strings.write_string(b, "]\n")
		return
	}
	line("%s", day_long(db.today))
	if len(items) == 0 do line("Nothing on Today.")
	for it in items {
		if it.task == 0 {
			l := db.logs[it.li]
			line("- %s", l.text)
			continue
		}
		task_tree(it.task, 0, true)
		for li in note_lines(it.task, db.today) do line("    %s", db.logs[li].text)
	}
}

@(private = "file")
ls_note :: proc(nid: Note_Id) {
	n := note(nid)
	switch n.kind {
	case .Board:
		if cli.json {
			ids := make([dynamic]Note_Id, context.temp_allocator)
			for l in children(nid, .List) do append(&ids, ..open_tasks(l))
			notes_json(ids[:])
			return
		}
		for l in children(nid, .List) {
			line("#%d %s", l, note(l).title)
			for t in open_tasks(l) do task_tree(t, 1)
		}
	case .List:
		if cli.json do notes_json(open_tasks(nid))
		else do for t in open_tasks(nid) do task_tree(t, 0)
	case .Task:
		if cli.json do notes_json(children(nid, .Task))
		else do for t in children(nid, .Task) do task_tree(t, 0)
	case .Page:
		if cli.json do notes_json(children(nid, .Page))
		else do page_tree(nid, 0)
	}
}

@(private = "file")
cmd_show :: proc(ref: string) {
	nid := resolve(ref)
	if nid == 0 do return
	n := note(nid)
	logs := logs_of(nid)
	if cli.json {
		b := &cli.out
		note_json(b, nid, true)
		strings.pop_byte(b)
		jkey(b, "log")
		strings.write_byte(b, '[')
		for li, k in logs {
			if k > 0 do strings.write_byte(b, ',')
			log_json(b, li)
		}
		strings.write_string(b, "]}\n")
		return
	}
	line("#%d %s: %s", nid, kind_name(nid), n.title)
	if w := where_of(nid); w != "" do line("in: %s", w)
	if n.kind == .Task {
		status := n.done ? fmt.tprintf("done %s", day_short(n.done_on)) : "open"
		line("status: %s", status)
		if on_today(n) && !n.done do line("on today")
	}
	line("created %s, updated %s", day_short(n.created), day_short(n.updated))
	if n.body != "" {
		line("")
		line("%s", n.body)
	}
	if subs := children(nid, .Task); len(subs) > 0 {
		line("")
		line("subtasks:")
		for s in subs do task_tree(s, 1)
	}
	if kids := children(nid, .Page); len(kids) > 0 {
		line("")
		line("pages:")
		page_tree(nid, 1)
	}
	if n.kind == .Board {
		line("")
		for l in children(nid, .List) do line("list #%d %s (%d open)", l, note(l).title, len(open_tasks(l)))
	}
	if len(logs) > 0 {
		line("")
		line("log:")
		for li in logs do line("  %s %s", day_short(db.logs[li].day), db.logs[li].text)
	}
}

@(private = "file")
cmd_search :: proc(q: string) {
	hits := make([dynamic]Note_Id, context.temp_allocator)
	for n, i in db.notes {
		if i == 0 || n.deleted do continue
		if index_fold(n.title, q) >= 0 || index_fold(n.body, q) >= 0 do append(&hits, Note_Id(i))
	}
	lines := make([dynamic]int, context.temp_allocator)
	for l, i in db.logs do if !l.deleted && index_fold(l.text, q) >= 0 do append(&lines, i)
	slice.sort_by(lines[:], proc(a, b: int) -> bool {return db.logs[a].day > db.logs[b].day})
	if cli.json {
		b := &cli.out
		strings.write_string(b, `{"notes":`)
		notes_json(hits[:])
		strings.pop_byte(b)
		strings.write_string(b, `,"log":[`)
		for li, k in lines {
			if k > 0 do strings.write_byte(b, ',')
			log_json(b, li)
		}
		strings.write_string(b, "]}\n")
		return
	}
	if len(hits) == 0 && len(lines) == 0 {
		line("Nothing matches %q.", q)
		return
	}
	for nid in hits {
		n := note(nid)
		if n.kind == .Task do task_line(nid, 0, true)
		else do line("#%d %s %s%s", nid, kind_name(nid), n.title, where_suffix(nid))
		if index_fold(n.title, q) < 0 do line("    %s", line_with(n.body, q))
	}
	for li in lines {
		l := db.logs[li]
		on := l.note == 0 ? "" : fmt.tprintf("  (#%d %s)", l.note, note(l.note).title)
		line("%s %s%s", day_short(l.day), l.text, on)
	}
}

// Writing.

@(private = "file")
cmd_add :: proc(rest: []string) {
	if len(rest) < 2 {
		usage("usage: systemv2 add task|sub|page|board|list ...; see systemv2 add --help")
		return
	}
	body, has_body := opt("body")
	nid: Note_Id
	switch rest[0] {
	case "task":
		parent: Note_Id
		if l, ok := opt("list"); ok {
			parent = resolve(l, {.List})
			if parent == 0 do return
		}
		nid = new_note(.Task, parent, strings.join(rest[1:], " ", context.temp_allocator))
		if "today" in cli.opts do put_on_today(nid)
	case "sub":
		if !need(rest, 3, "add sub TASK TITLE") do return
		parent := resolve(rest[1], {.Task})
		if parent == 0 do return
		nid = new_note(.Task, parent, strings.join(rest[2:], " ", context.temp_allocator))
	case "page":
		parent: Note_Id
		if p, ok := opt("in"); ok {
			parent = resolve(p, {.Page})
			if parent == 0 do return
		}
		nid = new_note(.Page, parent, strings.join(rest[1:], " ", context.temp_allocator))
	case "board":
		nid = new_note(.Board, 0, strings.join(rest[1:], " ", context.temp_allocator))
	case "list":
		if !need(rest, 3, "add list BOARD TITLE") do return
		board := resolve(rest[1], {.Board})
		if board == 0 do return
		nid = new_note(.List, board, strings.join(rest[2:], " ", context.temp_allocator))
	case:
		usage("can't add a %q: task, sub, page, board or list", rest[0])
		return
	}
	if has_body do set_text(&note(nid).body, body)
	if cli.json do notes_json({nid})
	else do line("added #%d %s %q%s", nid, kind_name(nid), note(nid).title, where_suffix(nid))
}

@(private = "file")
cmd_log :: proc(text: string) {
	on: Note_Id
	if r, ok := opt("on"); ok {
		on = resolve(r, {.Task, .Page})
		if on == 0 do return
	}
	li := add_log(on, text)
	if on != 0 do db.logs[li].order = f32(len(note_lines(on, db.today)))
	if cli.json {
		log_json(&cli.out, li)
		strings.write_byte(&cli.out, '\n')
	} else if on != 0 {
		line("logged on #%d %s", on, note(on).title)
	} else {
		line("logged on %s", day_long(db.today))
	}
}

@(private = "file")
cmd_edit :: proc(ref: string) {
	nid := resolve(ref)
	if nid == 0 do return
	n := note(nid)
	changed := false
	if v, ok := opt("title"); ok {
		set_text(&n.title, v)
		changed = true
	}
	if v, ok := opt("body"); ok {
		set_text(&n.body, v)
		changed = true
	}
	if v, ok := opt("append"); ok {
		sep := n.body == "" || strings.has_suffix(n.body, "\n") ? "" : "\n"
		set_text(&n.body, strings.concatenate({n.body, sep, v}, context.temp_allocator))
		changed = true
	}
	if !changed {
		usage("edit what? --title, --body or --append")
		return
	}
	touch(n)
	if cli.json do notes_json({nid}, true)
	else do line("edited #%d %s", nid, n.title)
}

@(private = "file")
cmd_each :: proc(cmd: string, refs: []string) {
	kinds := cmd == "rm" ? ANY : Kinds{.Task}
	ids := make([dynamic]Note_Id, context.temp_allocator)
	for r in refs {
		nid := resolve(r, kinds)
		if nid == 0 do return
		append(&ids, nid)
	}
	for nid in ids {
		n := note(nid)
		switch cmd {
		case "done":
			set_done(nid, true)
		case "undone":
			set_done(nid, false)
		case "today":
			put_on_today(nid)
		case "untoday":
			take_off_today(nid)
		case "rm":
			delete_note(nid)
		}
		if !cli.json {
			past := cmd
			switch cmd {
			case "undone":
				past = "reopened"
			case "today":
				past = "put on Today"
			case "untoday":
				past = "taken off Today"
			case "rm":
				past = "deleted"
			}
			line("%s #%d %s", past, nid, n.title)
		}
	}
	if cli.json do notes_json(ids[:])
}

@(private = "file")
cmd_mv :: proc(ref, to: string) {
	nid := resolve(ref, {.Task, .Page, .List})
	if nid == 0 do return
	n := note(nid)
	switch n.kind {
	case .Task:
		if to == "unfiled" {
			move_to_list(nid, 0)
			break
		}
		dest := resolve(to, {.List, .Task})
		if dest == 0 do return
		if note(dest).kind == .List {
			move_to_list(nid, dest)
			break
		}
		if within(dest, nid) {
			fail("can't put #%d under itself", nid)
			return
		}
		n.parent = dest
		n.order = order_before(children(dest, .Task), 1 << 30)
		touch(n)
	case .Page:
		dest: Note_Id
		if to != "root" {
			dest = resolve(to, {.Page})
			if dest == 0 do return
			if within(dest, nid) {
				fail("can't put #%d under itself", nid)
				return
			}
		}
		move_page(nid, dest, 1 << 30)
	case .List:
		dest := resolve(to, {.Board})
		if dest == 0 do return
		n.parent = dest
		n.order = order_before(children(dest, .List), 1 << 30)
		touch(n)
	case .Board:
	}
	if cli.json do notes_json({nid})
	else do line("moved #%d %s to %s", nid, n.title, where_of(nid))
}

// cmd_sql runs one read-only statement. The store is saved first so it
// shows what the app shows.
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
// unless told --force, since that's your notes.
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
	db.today = current_day()
	db_open()
	seed(name)
	db_save()
	fmt.printfln("seeded %s with %q: %d notes, %d log lines", path, name, len(db.notes) - 1, len(db.logs))
	return 0
}

// cli_serve_waiting says a command came in for the next frame to run.
cli_serve_waiting :: proc() -> bool {
	if !serve.on do return false
	sync.mutex_lock(&serve.lock)
	defer sync.mutex_unlock(&serve.lock)
	return serve.pending
}
