package main

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"

	"systemv2/db"
)

// `systemv2 COMMAND ...` reads and changes the boards from a terminal or an agent. While the app
// runs it owns the store, so commands go to it over a socket next to the database and run on its
// main thread; otherwise the command opens the store itself. Either way cliRun does it.

const cliHelp = `systemv2: boards, lists and cards from the command line.

Usage: systemv2 COMMAND [ARGS] [--json]

Read
  ls [BOARD|LIST]
  show REF
  search QUERY
  sql QUERY
Change
  add board|list|card|item|comment ...
  edit REF [--title T] [--body TEXT]
  mv CARD LIST
  check|uncheck CARD N, or ITEM
  label|unlabel CARD NAME...
  attach CARD PATH...
  archive|restore REF...

REF is b12, l12 or c12 for a board, list or card, a bare number for a
card, or a title: exact (any case), else a unique part. i12 is a
checklist item and e12 a comment, which show and check take.
--json prints JSON. A TEXT of - reads stdin. Exit 0 ok, 1 error, 2 usage.

systemv2 COMMAND --help for details.
`

var commandHelp = map[string]string{
	"ls": `Usage: systemv2 ls [BOARD|LIST] [--json]

  ls        the boards and their lists
  ls BOARD  a board's lists and cards
  ls LIST   a list's cards
`,
	"show": `Usage: systemv2 show REF [--json]

A card: where it is, labels, description, checklist, files, comments.
An item or comment ref shows its card, and a board or list ref lists it.
`,
	"search": `Usage: systemv2 search QUERY [--json]

Cards whose title or description has QUERY (any case), then comments and
file names.
`,
	"sql": `Usage: systemv2 sql QUERY [--json]

One read-only statement; rows print tab-separated under a header.

  boards(id, title, pos, archived, pinned)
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
	"add": `Usage: systemv2 add KIND ... [--json]

  add board TITLE
  add list BOARD TITLE
  add card LIST TITLE [--body TEXT]
  add item CARD TEXT          a checklist item
  add comment CARD TEXT

Prints the new row's ref.
`,
	"edit": `Usage: systemv2 edit REF [--title T] [--body TEXT]

--body sets a card's description. TEXT - reads stdin.
`,
	"mv": `Usage: systemv2 mv CARD LIST

Moves a card to the end of a list, on any board.
`,
	"check":   checkHelp,
	"uncheck": checkHelp,
	"label":   labelHelp,
	"unlabel": labelHelp,
	"attach": `Usage: systemv2 attach CARD PATH...

Links files or folders to a card, where they lie.
`,
	"archive": archiveHelp,
	"restore": archiveHelp,
	"seed": `Usage: systemv2 seed SCENARIO [--force]

Replaces the store at $SV2_DB with sample, empty, big or edge.
--force allows the real store.
`,
}

const checkHelp = `Usage: systemv2 check CARD N
       systemv2 check ITEM
       systemv2 uncheck ...

Ticks or unticks a card's N-th checklist item, from 1, or the item i12.
`

const labelHelp = `Usage: systemv2 label CARD NAME...
       systemv2 unlabel CARD NAME...

Puts labels on a card, making them on its board if new, or takes them off.
`

const archiveHelp = `Usage: systemv2 archive REF...
       systemv2 restore REF...

Archives boards, lists or cards, or brings them back.
`

func helpFor(args []string) (text string, code int, asked bool) {
	topic := ""
	switch args[0] {
	case "help", "-h", "--help":
		if len(args) > 1 {
			topic = args[1]
		}
	default:
		for _, a := range args {
			if a == "--" {
				break
			}
			if a == "-h" || a == "--help" {
				asked = true
				break
			}
		}
		if !asked {
			return
		}
		topic = args[0]
	}
	if topic == "" {
		return cliHelp, 0, true
	}
	if t, ok := commandHelp[topic]; ok {
		return t, 0, true
	}
	return fmt.Sprintf("systemv2: no command %q; see systemv2 --help\n", topic), 2, true
}

// cliMain runs a command given on the command line instead of opening the window. It returns
// the exit code.
func cliMain(args []string) int {
	if text, code, ok := helpFor(args); ok {
		return cliPrint(text, code)
	}
	if args[0] == "seed" {
		return cliSeed(args[1:])
	}
	input := ""
	if slices.Contains(args, "-") {
		data, _ := io.ReadAll(os.Stdin)
		input = string(data)
	}
	args = absolutePaths(args)
	if out, code, ok := cliSend(args, input); ok {
		return cliPrint(out, code)
	}
	if err := storeOpen(2 * time.Second); err != nil {
		if db.IsLocked(err) {
			fmt.Fprintln(os.Stderr, "systemv2: the store is locked: the app has it open but doesn't answer on", socketPath())
		} else {
			fmt.Fprintf(os.Stderr, "systemv2: can't open %s: %v\n", db.Path(), err)
		}
		return 1
	}
	defer base.Close()
	return cliPrint(cliRun(args, input))
}

// absolutePaths makes the paths to attach absolute: the app runs the command from its own
// directory.
func absolutePaths(args []string) []string {
	out := slices.Clone(args)
	var words []int
	for i, a := range args {
		if !strings.HasPrefix(a, "--") {
			words = append(words, i)
		}
	}
	if len(words) > 2 && args[words[0]] == "attach" {
		for _, i := range words[2:] {
			if p, err := filepath.Abs(out[i]); err == nil {
				out[i] = p
			}
		}
	}
	return out
}

func cliPrint(out string, code int) int {
	if code == 0 {
		fmt.Print(out)
	} else {
		fmt.Fprint(os.Stderr, out)
	}
	return code
}

type command struct {
	out  strings.Builder
	code int
	json bool
	opts map[string]string
	pos  []string
	in   string
}

// cliRun runs one command on the open store and says what it printed and its exit code.
func cliRun(args []string, input string) (string, int) {
	c := &command{in: input, opts: map[string]string{}}
	if !c.parse(args) {
		return c.out.String(), c.code
	}
	_, c.json = c.opts["json"]
	if len(c.pos) == 0 {
		c.out.WriteString(cliHelp)
	} else {
		base.TakeError()
		c.dispatch(c.pos[0], c.pos[1:])
		if err := base.TakeError(); err != nil {
			c.fail("database: %v", err)
		}
	}
	return c.out.String(), c.code
}

func (c *command) dispatch(cmd string, rest []string) {
	switch cmd {
	case "help":
		c.out.WriteString(cliHelp)
	case "ls":
		c.ls(rest)
	case "show":
		if c.need(rest, 1, "show REF") {
			c.showRef(rest[0])
		}
	case "search":
		if c.need(rest, 1, "search QUERY") {
			c.search(strings.Join(rest, " "))
		}
	case "add":
		c.add(rest)
	case "edit":
		if c.need(rest, 1, "edit REF [--title T] [--body TEXT]") {
			c.edit(rest[0])
		}
	case "mv":
		if c.need(rest, 2, "mv CARD LIST") {
			c.mv(rest[0], rest[1])
		}
	case "check", "uncheck":
		if len(rest) == 1 {
			if i, ok := numberedRef(rest[0], 'i'); ok {
				if item(i).ID == 0 {
					c.fail("no item %s", rest[0])
				} else {
					setItemDone(i, cmd == "check")
				}
				return
			}
		}
		if c.need(rest, 2, cmd+" CARD N") {
			c.check(rest[0], rest[1], cmd == "check")
		}
	case "label", "unlabel":
		if c.need(rest, 2, cmd+" CARD NAME...") {
			c.label(rest[0], rest[1:], cmd == "label")
		}
	case "attach":
		if c.need(rest, 2, "attach CARD PATH...") {
			c.attach(rest[0], rest[1:])
		}
	case "archive", "restore":
		if c.need(rest, 1, cmd+" REF...") {
			c.archive(rest, cmd == "archive")
		}
	case "sql":
		if c.need(rest, 1, "sql QUERY") {
			c.sql(strings.Join(rest, " "))
		}
	default:
		c.usage("no command %q; see systemv2 --help", cmd)
	}
}

func (c *command) parse(args []string) bool {
	for i := 0; i < len(args); i++ {
		a := args[i]
		if a == "--" {
			c.pos = append(c.pos, args[i+1:]...)
			break
		}
		if !strings.HasPrefix(a, "--") {
			if a == "-" {
				a = c.in
			}
			c.pos = append(c.pos, a)
			continue
		}
		name, value, hasValue := strings.Cut(a[2:], "=")
		switch name {
		case "body", "title":
			if !hasValue {
				if i+1 >= len(args) {
					c.usage("--%s needs a value", name)
					return false
				}
				i++
				value = args[i]
			}
			if value == "-" {
				value = c.in
			}
			c.opts[name] = value
		case "json":
			c.opts[name] = "yes"
		default:
			topic := ""
			if len(c.pos) > 0 {
				topic = c.pos[0] + " "
			}
			c.usage("no option --%s; see systemv2 %s--help", name, topic)
			return false
		}
	}
	return true
}

func (c *command) line(format string, args ...any) {
	fmt.Fprintf(&c.out, format+"\n", args...)
}

func (c *command) fail(format string, args ...any) {
	if c.code == 0 {
		c.code = 1
	}
	c.line("systemv2: "+format, args...)
}

func (c *command) usage(format string, args ...any) {
	c.fail(format, args...)
	c.code = 2
}

func (c *command) need(rest []string, n int, form string) bool {
	if len(rest) >= n {
		return true
	}
	cmd, _, _ := strings.Cut(form, " ")
	c.usage("usage: systemv2 %s; see systemv2 %s --help", form, cmd)
	return false
}

// write prints v as one line of JSON.
func (c *command) write(v any) {
	e := json.NewEncoder(&c.out)
	e.SetEscapeHTML(false)
	e.Encode(v)
}

// Finding what a ref means.

type refKind int

const (
	boardRef refKind = 1 << iota
	listRef
	cardRef
)

// resolve finds the one row of kinds a ref means, or says why not. It returns a BoardID, a
// ListID, a CardID or nil.
func (c *command) resolve(ref string, kinds refKind) any {
	s := strings.TrimPrefix(ref, "#")
	if s != "" {
		prefix, num := s[0], s
		if prefix == 'b' || prefix == 'l' || prefix == 'c' {
			num = s[1:]
		}
		if n, err := strconv.ParseInt(num, 10, 64); err == nil {
			switch {
			case prefix == 'b' && kinds&boardRef != 0 && board(BoardID(n)).ID != 0:
				return BoardID(n)
			case prefix == 'l' && kinds&listRef != 0 && list(ListID(n)).ID != 0:
				return ListID(n)
			case (prefix == 'c' || num == s) && kinds&cardRef != 0 && card(CardID(n)).ID != 0:
				return CardID(n)
			}
			c.fail("no %s %s", kinds.name(), ref)
			return nil
		}
	}
	var exact, part []any
	match := func(title string, r any) {
		if strings.EqualFold(title, s) {
			exact = append(exact, r)
		} else if containsFold(title, s) {
			part = append(part, r)
		}
	}
	if kinds&boardRef != 0 {
		for _, t := range base.BoardTitles() {
			match(t.Title, t.ID)
		}
	}
	if kinds&listRef != 0 {
		for _, t := range base.ListTitles() {
			match(t.Title, t.ID)
		}
	}
	if kinds&cardRef != 0 {
		for _, t := range allTexts().cards {
			match(t.Title, t.ID)
		}
	}
	found := exact
	if len(found) == 0 {
		found = part
	}
	if len(found) == 1 {
		return found[0]
	}
	if len(found) == 0 {
		c.fail("no %s matches %q", kinds.name(), ref)
		return nil
	}
	c.fail("%q matches %d; use a ref:", ref, len(found))
	for _, r := range found[:min(len(found), 10)] {
		c.line("  %s  %s", refName(r), refWhere(r))
	}
	return nil
}

func (c *command) resolveCard(ref string) CardID {
	id, _ := c.resolve(ref, cardRef).(CardID)
	return id
}

func (k refKind) name() string {
	switch k {
	case cardRef:
		return "card"
	case listRef:
		return "list"
	case boardRef:
		return "board"
	}
	return "board, list or card"
}

func refName(r any) string {
	switch v := r.(type) {
	case BoardID:
		return fmt.Sprintf("b%d", v)
	case ListID:
		return fmt.Sprintf("l%d", v)
	case CardID:
		return fmt.Sprintf("c%d", v)
	}
	return ""
}

func refWhere(r any) string {
	switch v := r.(type) {
	case BoardID:
		return fmt.Sprintf("%s (board)", untitled(board(v).Title))
	case ListID:
		return fmt.Sprintf("%s (list on %s)", untitled(list(v).Title), untitled(board(list(v).Board).Title))
	case CardID:
		return fmt.Sprintf("%s (%s)", untitled(card(v).Title), cardPath(v))
	}
	return ""
}

// numberedRef reads a ref such as i12, given its letter.
func numberedRef(ref string, letter byte) (int64, bool) {
	if len(ref) < 2 || ref[0] != letter {
		return 0, false
	}
	n, err := strconv.ParseInt(ref[1:], 10, 64)
	return n, err == nil
}

type cardJSON struct {
	Ref      string   `json:"ref"`
	Title    string   `json:"title"`
	Board    string   `json:"board"`
	List     string   `json:"list"`
	Labels   []string `json:"labels"`
	Items    int      `json:"items"`
	Done     int      `json:"done"`
	Comments int      `json:"comments"`
	Files    int      `json:"files"`
	Archived bool     `json:"archived"`
}

func jsonCard(id CardID) cardJSON {
	n := card(id)
	labels := []string{}
	for _, l := range cardLabels(id) {
		labels = append(labels, label(l).Name)
	}
	return cardJSON{refName(id), n.Title, board(boardOf(id)).Title, list(n.List).Title, labels,
		n.Items, n.Done, n.Comments, n.Files, n.Archived != 0}
}

func jsonCards(ids []CardID) []cardJSON {
	out := []cardJSON{}
	for _, id := range ids {
		out = append(out, jsonCard(id))
	}
	return out
}

func plural(n int, word string) string {
	if n == 1 {
		return fmt.Sprintf("%d %s", n, word)
	}
	return fmt.Sprintf("%d %ss", n, word)
}

func (c *command) cardLine(id CardID, indent string) {
	n := card(id)
	var extra []string
	for _, l := range cardLabels(id) {
		extra = append(extra, "["+label(l).Name+"]")
	}
	if n.Items > 0 {
		extra = append(extra, fmt.Sprintf("%d/%d", n.Done, n.Items))
	}
	if n.Comments > 0 {
		extra = append(extra, plural(n.Comments, "comment"))
	}
	if n.Files > 0 {
		extra = append(extra, plural(n.Files, "file"))
	}
	if len(extra) == 0 {
		c.line("%sc%d  %s", indent, id, untitled(n.Title))
	} else {
		c.line("%sc%d  %s  %s", indent, id, untitled(n.Title), strings.Join(extra, " "))
	}
}

func (c *command) ls(rest []string) {
	if len(rest) == 0 {
		if c.json {
			type listCount struct {
				Ref   string `json:"ref"`
				Title string `json:"title"`
				Cards int    `json:"cards"`
			}
			type boardLists struct {
				Ref   string      `json:"ref"`
				Title string      `json:"title"`
				Lists []listCount `json:"lists"`
			}
			out := []boardLists{}
			for _, b := range liveBoards() {
				lists := []listCount{}
				for _, l := range listsOf(b) {
					lists = append(lists, listCount{refName(l), list(l).Title, len(cardsOf(l))})
				}
				out = append(out, boardLists{refName(b), board(b).Title, lists})
			}
			c.write(out)
			return
		}
		for _, b := range liveBoards() {
			c.line("b%d  %s", b, untitled(board(b).Title))
			for _, l := range listsOf(b) {
				c.line("  l%d  %s  (%d)", l, untitled(list(l).Title), len(cardsOf(l)))
			}
		}
		return
	}
	switch r := c.resolve(rest[0], boardRef|listRef).(type) {
	case BoardID:
		if c.json {
			c.lsJSON(listsOf(r))
			return
		}
		for _, l := range listsOf(r) {
			c.line("l%d  %s", l, untitled(list(l).Title))
			for _, id := range cardsOf(l) {
				c.cardLine(id, "  ")
			}
		}
	case ListID:
		if c.json {
			c.lsJSON([]ListID{r})
			return
		}
		for _, id := range cardsOf(r) {
			c.cardLine(id, "")
		}
	}
}

func (c *command) lsJSON(lists []ListID) {
	type listCards struct {
		Ref   string     `json:"ref"`
		Title string     `json:"title"`
		Cards []cardJSON `json:"cards"`
	}
	out := []listCards{}
	for _, l := range lists {
		out = append(out, listCards{refName(l), list(l).Title, jsonCards(cardsOf(l))})
	}
	c.write(out)
}

func (c *command) showRef(ref string) {
	if i, ok := numberedRef(ref, 'i'); ok {
		entry := item(i)
		if entry.ID == 0 {
			c.fail("no item %s", ref)
			return
		}
		if !c.json {
			c.line("%s is checklist item %d below: %s\n", ref, slices.Index(itemsOf(entry.Card), i)+1, entry.Text)
		}
		c.show(entry.Card)
		return
	}
	if e, ok := numberedRef(ref, 'e'); ok {
		entry := event(e)
		if entry.ID == 0 {
			c.fail("no comment %s", ref)
			return
		}
		if !c.json {
			c.line("%s is this comment, on the card below: %s\n", ref, entry.Text)
		}
		c.show(entry.Card)
		return
	}
	_, isBoard := numberedRef(ref, 'b')
	_, isList := numberedRef(ref, 'l')
	if isBoard || isList {
		c.ls([]string{ref})
		return
	}
	if id := c.resolveCard(ref); id != 0 {
		c.show(id)
	}
}

func (c *command) show(id CardID) {
	n := card(id)
	if c.json {
		type itemJSON struct {
			Ref  string `json:"ref"`
			Text string `json:"text"`
			Done bool   `json:"done"`
		}
		type fileJSON struct {
			Name string `json:"name"`
			Path string `json:"path"`
		}
		type eventJSON struct {
			Ref  string `json:"ref"`
			Kind string `json:"kind"`
			At   int64  `json:"at"`
			Text string `json:"text"`
		}
		out := struct {
			cardJSON
			Body        string      `json:"body"`
			Checklist   []itemJSON  `json:"checklist"`
			Attachments []fileJSON  `json:"attachments"`
			Events      []eventJSON `json:"events"`
		}{jsonCard(id), n.Body, []itemJSON{}, []fileJSON{}, []eventJSON{}}
		for _, i := range itemsOf(id) {
			out.Checklist = append(out.Checklist, itemJSON{fmt.Sprintf("i%d", i), item(i).Text, item(i).Done})
		}
		for _, f := range filesOf(id) {
			out.Attachments = append(out.Attachments, fileJSON{file(f).Name, file(f).Path})
		}
		for _, e := range eventsOf(id) {
			ev := event(e)
			kind := "comment"
			if ev.Kind == db.Activity {
				kind = "activity"
			}
			out.Events = append(out.Events, eventJSON{fmt.Sprintf("e%d", e), kind, ev.At, ev.Text})
		}
		c.write(out)
		return
	}

	c.line("c%d  %s", id, untitled(n.Title))
	suffix := ""
	if n.Archived != 0 {
		suffix = " (archived)"
	}
	c.line("in %s%s", cardPath(id), suffix)
	if labels := cardLabels(id); len(labels) > 0 {
		var names []string
		for _, l := range labels {
			names = append(names, label(l).Name)
		}
		c.line("labels: %s", strings.Join(names, ", "))
	}
	if n.Body != "" {
		c.line("\n%s", n.Body)
	}
	if items := itemsOf(id); len(items) > 0 {
		c.line("\nChecklist")
		for i, it := range items {
			mark := " "
			if item(it).Done {
				mark = "x"
			}
			c.line("  %d [%s] %s", i+1, mark, item(it).Text)
		}
	}
	if files := filesOf(id); len(files) > 0 {
		c.line("\nFiles")
		for _, f := range files {
			c.line("  %s  %s", file(f).Name, file(f).Path)
		}
	}
	if events := eventsOf(id); len(events) > 0 {
		c.line("\nComments and activity")
		for _, e := range events {
			ev := event(e)
			dot := ""
			if ev.Kind == db.Activity {
				dot = "· "
			}
			c.line("  %s  %s%s", ago(ev.At), dot, ev.Text)
		}
	}
}

func (c *command) search(q string) {
	all := allTexts()
	var hits []CardID
	for _, t := range all.cards {
		if containsFold(t.Title, q) || containsFold(t.Body, q) {
			hits = append(hits, t.ID)
		}
	}
	var comments []db.CommentText
	for _, e := range all.comments {
		if containsFold(e.Text, q) {
			comments = append(comments, e)
		}
	}
	var files []db.FileText
	for _, f := range all.files {
		if containsFold(f.Name, q) {
			files = append(files, f)
		}
	}
	if c.json {
		type commentJSON struct {
			Card string `json:"card"`
			Text string `json:"text"`
		}
		type fileJSON struct {
			Card string `json:"card"`
			Name string `json:"name"`
		}
		out := struct {
			Cards    []cardJSON    `json:"cards"`
			Comments []commentJSON `json:"comments"`
			Files    []fileJSON    `json:"files"`
		}{jsonCards(hits), []commentJSON{}, []fileJSON{}}
		for _, e := range comments {
			out.Comments = append(out.Comments, commentJSON{refName(e.Card), e.Text})
		}
		for _, f := range files {
			out.Files = append(out.Files, fileJSON{refName(f.Card), f.Name})
		}
		c.write(out)
		return
	}
	for _, id := range hits {
		c.line("c%d  %s  (%s)", id, untitled(card(id).Title), cardPath(id))
	}
	for _, e := range comments {
		c.line("c%d  “%s”  (on %s)", e.Card, e.Text, untitled(card(e.Card).Title))
	}
	for _, f := range files {
		c.line("c%d  %s  (file on %s)", f.Card, f.Name, untitled(card(f.Card).Title))
	}
	if len(hits)+len(comments)+len(files) == 0 {
		c.fail("nothing matches %q", q)
	}
}

func (c *command) add(rest []string) {
	if len(rest) == 0 {
		c.usage("usage: systemv2 add board|list|card|item|comment ...; see systemv2 add --help")
		return
	}
	done := func(r any) {
		if c.json {
			c.line(`{"ref":"%s"}`, refName(r))
		} else {
			c.line("%s", refName(r))
		}
	}
	args := rest[1:]
	text := func() string { return strings.Join(args[1:], " ") }
	switch rest[0] {
	case "board":
		if c.need(args, 1, "add board TITLE") {
			done(newBoard(strings.Join(args, " ")))
		}
	case "list":
		if c.need(args, 2, "add list BOARD TITLE") {
			if b, ok := c.resolve(args[0], boardRef).(BoardID); ok {
				done(newList(b, text(), -1))
			}
		}
	case "card":
		if c.need(args, 2, "add card LIST TITLE") {
			if l, ok := c.resolve(args[0], listRef).(ListID); ok {
				id := newCard(l, text(), -1)
				if body, has := c.opts["body"]; has {
					setCardBody(id, body)
				}
				done(id)
			}
		}
	case "item":
		if c.need(args, 2, "add item CARD TEXT") {
			if id := c.resolveCard(args[0]); id != 0 {
				addItem(id, text())
				done(id)
			}
		}
	case "comment":
		if c.need(args, 2, "add comment CARD TEXT") {
			if id := c.resolveCard(args[0]); id != 0 {
				addComment(id, text())
				done(id)
			}
		}
	default:
		c.usage("can't add %q; see systemv2 add --help", rest[0])
	}
}

func (c *command) edit(ref string) {
	r := c.resolve(ref, boardRef|listRef|cardRef)
	if r == nil {
		return
	}
	title, hasTitle := c.opts["title"]
	body, hasBody := c.opts["body"]
	if !hasTitle && !hasBody {
		c.usage("edit needs --title or --body")
		return
	}
	switch v := r.(type) {
	case BoardID:
		if hasTitle {
			setBoardTitle(v, title)
		}
	case ListID:
		if hasTitle {
			setListTitle(v, title)
		}
	case CardID:
		if hasTitle {
			setCardTitle(v, title)
		}
		if hasBody {
			setCardBody(v, body)
		}
	}
	if _, isCard := r.(CardID); hasBody && !isCard {
		c.fail("only cards have a description")
	}
}

func (c *command) mv(ref, to string) {
	id := c.resolveCard(ref)
	if id == 0 {
		return
	}
	if l, ok := c.resolve(to, listRef).(ListID); ok {
		moveCard(id, l, len(cardsOf(l)))
	}
}

func (c *command) check(ref, nth string, done bool) {
	id := c.resolveCard(ref)
	if id == 0 {
		return
	}
	n, err := strconv.Atoi(nth)
	items := itemsOf(id)
	if err != nil || n < 1 || n > len(items) {
		c.fail("%s has %d checklist items", refName(id), len(items))
		return
	}
	setItemDone(items[n-1], done)
}

func (c *command) label(ref string, names []string, on bool) {
	id := c.resolveCard(ref)
	if id == 0 {
		return
	}
	b := boardOf(id)
	for _, name := range names {
		var found LabelID
		for _, l := range labelsOf(b) {
			if strings.EqualFold(label(l).Name, name) {
				found = l
			}
		}
		if found == 0 {
			if !on {
				c.fail("no label %q on %s", name, untitled(board(b).Title))
				continue
			}
			found = newLabel(b, name)
		}
		if hasLabel(id, found) != on {
			toggleLabel(id, found)
		}
	}
}

func (c *command) attach(ref string, paths []string) {
	id := c.resolveCard(ref)
	if id == 0 {
		return
	}
	for _, p := range paths {
		full, err := filepath.Abs(p)
		if err != nil || !exists(full) {
			c.fail("no file %s", p)
			continue
		}
		attach(id, full)
	}
}

func (c *command) archive(refs []string, archive bool) {
	for _, ref := range refs {
		switch v := c.resolve(ref, boardRef|listRef|cardRef).(type) {
		case BoardID:
			if archive {
				archiveBoard(v)
			} else {
				restore(db.Archived{Kind: db.ArchivedBoard, ID: int64(v)})
			}
		case ListID:
			if archive {
				archiveList(v)
			} else {
				restore(db.Archived{Kind: db.ArchivedList, ID: int64(v)})
			}
		case CardID:
			if archive {
				archiveCard(v)
			} else {
				restore(db.Archived{Kind: db.ArchivedCard, ID: int64(v)})
			}
		}
	}
}

var sqliteCode = regexp.MustCompile(` \(\d+\)$`)

func (c *command) sql(q string) {
	columns, rows, err := base.Query(q)
	if err != nil {
		// SQLite's own words, without the driver's around them.
		c.fail("%s", sqliteCode.ReplaceAllString(strings.TrimPrefix(err.Error(), "SQL logic error: "), ""))
		return
	}
	text := func(v any) string {
		switch v := v.(type) {
		case nil:
			return ""
		case float64:
			return strconv.FormatFloat(v, 'g', -1, 64)
		}
		return fmt.Sprint(v)
	}
	quoted := func(v any) string {
		switch v.(type) {
		case nil:
			return "null"
		case string:
			var b strings.Builder
			e := json.NewEncoder(&b)
			e.SetEscapeHTML(false)
			e.Encode(v)
			return strings.TrimSuffix(b.String(), "\n")
		}
		return text(v)
	}
	if !c.json {
		if len(columns) > 0 {
			c.line("%s", strings.Join(columns, "\t"))
		}
		for _, row := range rows {
			cells := make([]string, len(row))
			for i, v := range row {
				cells[i] = text(v)
			}
			c.line("%s", strings.Join(cells, "\t"))
		}
		return
	}
	var out []string
	for _, row := range rows {
		fields := make([]string, len(row))
		for i, v := range row {
			fields[i] = quoted(columns[i]) + ":" + quoted(v)
		}
		out = append(out, "{"+strings.Join(fields, ",")+"}")
	}
	c.line("[%s]", strings.Join(out, ","))
}

// cliSeed replaces the store with a scenario. It refuses the real store unless told --force,
// since that's your boards.
func cliSeed(args []string) int {
	force, name := false, ""
	for _, a := range args {
		if a == "--force" {
			force = true
		} else {
			name = a
		}
	}
	list := strings.Join(scenarios, ", ")
	if name == "" {
		fmt.Fprintf(os.Stderr, "usage: systemv2 seed SCENARIO [--force], one of %s\n", list)
		return 2
	}
	if !slices.Contains(scenarios, name) {
		fmt.Fprintf(os.Stderr, "systemv2: no scenario %q, one of %s\n", name, list)
		return 2
	}
	path := db.Path()
	if os.Getenv("SV2_DB") == "" && !force {
		fmt.Fprintf(os.Stderr, "systemv2: %s is your real store; set SV2_DB to seed another, or pass --force\n", path)
		return 1
	}
	if appAnswers() {
		fmt.Fprintf(os.Stderr, "systemv2: the app has %s open; quit it first\n", path)
		return 1
	}
	if path != ":memory:" {
		for _, suffix := range []string{"", "-journal", "-wal", "-shm"} {
			os.Remove(path + suffix)
		}
	}
	d, err := db.Open(path, 2*time.Second)
	if err != nil {
		fmt.Fprintf(os.Stderr, "systemv2: can't open %s: %v\n", path, err)
		return 1
	}
	base = d
	defer base.Close()
	seed(name)
	if base.TakeError() != nil {
		return 1
	}
	fmt.Printf("seeded %s with %q: %d boards, %d cards\n", path, name, len(base.BoardTitles()), len(allTexts().cards))
	return 0
}
