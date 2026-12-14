package systemv2

import "app:db"
import "core:c/libc"
import "core:fmt"
import "core:mem"
import "core:mem/virtual"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"

// One person's boards. Boards hold lists, lists hold cards, and a card has labels, a
// description, a checklist, files and comments. Rows live in the database (src/db); what's on
// screen is read through a cache that every change empties. A row that isn't there reads as
// zero, with id 0. Archived rows show on the Archived screen until restored or deleted.

Board_Id :: db.Board_Id
List_Id :: db.List_Id
Card_Id :: db.Card_Id
Label_Id :: db.Label_Id

Board :: db.Board_Row
List :: db.List_Row
Card :: db.Card
Label :: db.Label_Row
Item :: db.Item_Row
Event :: db.Event_Row
File :: db.File_Row

Event_Kind :: db.Event_Kind
File_Kind :: db.File_Kind
Tint :: db.Tint
Archived :: db.Archived

// A card's labels are slots among its board's labels.
Label_Set :: bit_set[0 ..< 64;u64]

// Time is unix seconds.
Time :: i64

// The cache. Emptying it only forgets: what was read stays in memory until a later frame, so
// strings and slices in hand hold up through the change that outdated them.

@(private = "file")
Cache :: struct {
	mem:       [2]virtual.Arena,
	current:   int,
	stale:     bool, // changed since the last frame was drawn
	failed:    bool, // a db call failed
	boards:    map[Board_Id]Board,
	lists:     map[List_Id]List,
	cards:     map[Card_Id]Card,
	labels:    map[Label_Id]Label,
	items:     map[int]Item,
	events:    map[int]Event,
	files:     map[int]File,
	lists_of:  map[Board_Id][]List_Id,
	cards_of:  map[List_Id][]Card_Id,
	labels_of: map[Board_Id][]Label_Id,
	items_of:  map[Card_Id][]int,
	events_of: map[Card_Id][]int,
	files_of:  map[Card_Id][]int,
	live:      Maybe([]Board_Id),
	archived:  Maybe([]Archived),
	texts:     Maybe(Texts),
}

// Everything search looks through.
Texts :: struct {
	cards:    []db.Card_Text,
	comments: []db.Comment_Text,
	files:    []db.File_Text,
}

@(private = "file")
CACHE_LIMIT :: 4 << 20

@(private = "file")
cache: Cache

@(private = "file")
alloc :: proc() -> mem.Allocator {
	return virtual.arena_allocator(&cache.mem[cache.current])
}

changed :: proc() {
	cache.stale = true
	clear(&cache.boards)
	clear(&cache.lists)
	clear(&cache.cards)
	clear(&cache.labels)
	clear(&cache.items)
	clear(&cache.events)
	clear(&cache.files)
	clear(&cache.lists_of)
	clear(&cache.cards_of)
	clear(&cache.labels_of)
	clear(&cache.items_of)
	clear(&cache.events_of)
	clear(&cache.files_of)
	cache.live, cache.archived, cache.texts = nil, nil, nil
}

// cache_frame frees what old frames read, once there's much of it.
cache_frame :: proc() {
	if cache.mem[cache.current].total_used < CACHE_LIMIT do return
	cache.current = 1 - cache.current
	virtual.arena_free_all(&cache.mem[cache.current])
	changed()
}

// cache_changed says whether anything changed since last asked.
cache_changed :: proc() -> bool {
	defer cache.stale = false
	return cache.stale
}

// check notes a failed db call, which dsql has logged.
check :: proc(err: db.Error) {
	if err != .None && err != .No_Rows do cache.failed = true
}

// db_failed says whether a call failed since last asked.
db_failed :: proc() -> bool {
	defer cache.failed = false
	return cache.failed
}

// Rows.

@(private = "file")
row :: proc(m: ^map[$K]$V, id: K, get: proc(_: K, _: mem.Allocator) -> (V, db.Error)) -> V {
	if r, ok := m[id]; ok do return r
	r, err := get(id, alloc())
	check(err)
	m[id] = r
	return r
}

board :: proc(b: Board_Id) -> Board {return row(&cache.boards, b, db.board_get)}
list :: proc(l: List_Id) -> List {return row(&cache.lists, l, db.list_get)}
card :: proc(c: Card_Id) -> Card {return row(&cache.cards, c, db.card_get)}
label :: proc(l: Label_Id) -> Label {return row(&cache.labels, l, db.label_get)}
item :: proc(i: int) -> Item {return row(&cache.items, i, db.item_get)}
event :: proc(e: int) -> Event {return row(&cache.events, e, db.event_get)}
file :: proc(f: int) -> File {return row(&cache.files, f, db.file_get)}

// Lookups, each in its order.

// Keeps the rows a query read and returns their ids.
@(private = "file")
keep :: proc(m: ^map[$K]$V, rows: [dynamic]V, err: db.Error) -> []K {
	check(err)
	ids := make([]K, len(rows), alloc())
	for r, i in rows {
		ids[i] = r.id
		m[r.id] = r
	}
	return ids
}

boards_live :: proc() -> []Board_Id {
	if ids, ok := cache.live.?; ok do return ids
	ids := keep(&cache.boards, db.board_list(alloc()))
	cache.live = ids
	return ids
}

lists_of :: proc(b: Board_Id) -> []List_Id {
	if ids, ok := cache.lists_of[b]; ok do return ids
	ids := keep(&cache.lists, db.list_list(b, alloc()))
	cache.lists_of[b] = ids
	return ids
}

cards_of :: proc(l: List_Id) -> []Card_Id {
	if ids, ok := cache.cards_of[l]; ok do return ids
	ids := keep(&cache.cards, db.card_list(l, alloc()))
	cache.cards_of[l] = ids
	return ids
}

labels_of :: proc(b: Board_Id) -> []Label_Id {
	if ids, ok := cache.labels_of[b]; ok do return ids
	ids := keep(&cache.labels, db.label_list(b, alloc()))
	cache.labels_of[b] = ids
	return ids
}

items_of :: proc(c: Card_Id) -> []int {
	if ids, ok := cache.items_of[c]; ok do return ids
	ids := keep(&cache.items, db.item_list(c, alloc()))
	cache.items_of[c] = ids
	return ids
}

// events_of are a card's comments and what happened to it, newest first.
events_of :: proc(c: Card_Id) -> []int {
	if ids, ok := cache.events_of[c]; ok do return ids
	ids := keep(&cache.events, db.event_list(c, alloc()))
	cache.events_of[c] = ids
	return ids
}

files_of :: proc(c: Card_Id) -> []int {
	if ids, ok := cache.files_of[c]; ok do return ids
	ids := keep(&cache.files, db.file_list(c, alloc()))
	cache.files_of[c] = ids
	return ids
}

// archived lists what's archived, the latest first.
archived :: proc() -> []Archived {
	if items, ok := cache.archived.?; ok do return items
	items, err := db.archived_list(alloc())
	check(err)
	cache.archived = items[:]
	return items[:]
}

texts :: proc() -> Texts {
	if t, ok := cache.texts.?; ok do return t
	cards, cards_err := db.card_texts(alloc())
	comments, comments_err := db.comment_texts(alloc())
	files, files_err := db.file_texts(alloc())
	check(cards_err)
	check(comments_err)
	check(files_err)
	t := Texts{cards[:], comments[:], files[:]}
	cache.texts = t
	return t
}

board_of :: proc(c: Card_Id) -> Board_Id {
	return list(card(c).list).board
}

label_set :: proc(c: Card_Id) -> Label_Set {
	return transmute(Label_Set)card(c).labels
}

// card_labels are the labels on a card, in the board's order.
card_labels :: proc(c: Card_Id) -> []Label_Id {
	out := make([dynamic]Label_Id, context.temp_allocator)
	set := label_set(c)
	for l in labels_of(board_of(c)) do if int(label(l).slot) in set do append(&out, l)
	return out[:]
}

Card_Counts :: struct {
	done, items, comments, files: int,
}

card_counts :: proc(c: Card_Id) -> Card_Counts {
	n := card(c)
	return {n.done, n.items, n.comments, n.files}
}

// cover_of is the image shown over a card, or "".
cover_of :: proc(c: Card_Id) -> string {
	return card(c).cover_path
}

// Changes. Each is written at once.

@(private = "file")
wrote :: proc(err: db.Error) {
	check(err)
	changed()
}

// pos_before is a position that sorts before the index-th of positions.
pos_before :: proc(ps: []f32, index: int) -> f32 {
	switch {
	case len(ps) == 0:
		return 1
	case index <= 0:
		return ps[0] - 1
	case index >= len(ps):
		return ps[len(ps) - 1] + 1
	}
	return (ps[index - 1] + ps[index]) / 2
}

new_board :: proc(title: string) -> Board_Id {
	pos, err := db.board_pos_end()
	check(err)
	b, create_err := db.board_create(title, pos)
	wrote(create_err)
	return b
}

move_board :: proc(b: Board_Id, index: int) {
	ps := make([dynamic]f32, context.temp_allocator)
	for x in boards_live() do if x != b do append(&ps, board(x).pos)
	wrote(db.board_set_pos(b, pos_before(ps[:], index)))
}

// new_list adds a list before the index-th one, at the end by default.
new_list :: proc(b: Board_Id, title: string, index := max(int)) -> List_Id {
	end, err := db.list_pos_end(b)
	check(err)
	ps := make([dynamic]f32, context.temp_allocator)
	for x in lists_of(b) do append(&ps, list(x).pos)
	pos := index < len(ps) ? pos_before(ps[:], index) : end
	l, create_err := db.list_create(b, title, pos)
	wrote(create_err)
	return l
}

move_list :: proc(l: List_Id, index: int) {
	ps := make([dynamic]f32, context.temp_allocator)
	for x in lists_of(list(l).board) do if x != l do append(&ps, list(x).pos)
	wrote(db.list_set_pos(l, pos_before(ps[:], index)))
}

// new_card adds a card before the index-th of list l, or at its end.
new_card :: proc(l: List_Id, title: string, index := -1) -> Card_Id {
	pos, err := db.card_pos_end(l)
	check(err)
	if index >= 0 {
		ps := make([dynamic]f32, context.temp_allocator)
		for x in cards_of(l) do append(&ps, card(x).pos)
		pos = pos_before(ps[:], index)
	}
	check(db.begin())
	c, create_err := db.card_create(l, title, pos, now())
	wrote(create_err)
	activity(c, fmt.tprintf("Added to %s", untitled(list(l).title)))
	check(db.commit())
	return c
}

// move_card puts a card into list l before its index-th other card.
move_card :: proc(c: Card_Id, l: List_Id, index: int) {
	from := card(c).list
	ps := make([dynamic]f32, context.temp_allocator)
	for x in cards_of(l) do if x != c do append(&ps, card(x).pos)
	check(db.begin())
	wrote(db.card_move(c, l, pos_before(ps[:], index)))
	note_card_moved(c, from)
	check(db.commit())
}

note_card_moved :: proc(c: Card_Id, from: List_Id) {
	to := card(c).list
	if from == to do return

	activity(c, fmt.tprintf("Moved from %s to %s", untitled(list(from).title), untitled(list(to).title)))
}

// move_cards puts cards together, in the order given, into list l before its index-th other
// card. It leaves no note of the move, and writes nothing when they're already there.
move_cards :: proc(cards: []Card_Id, l: List_Id, index: int) {
	rest := make([dynamic]Card_Id, context.temp_allocator)
	for c in cards_of(l) {
		if !slice.contains(cards, c) do append(&rest, c)
	}
	at := clamp(index, 0, len(rest))

	wanted := make([dynamic]Card_Id, context.temp_allocator)
	append(&wanted, ..rest[:at])
	append(&wanted, ..cards)
	append(&wanted, ..rest[at:])
	if slice.equal(wanted[:], cards_of(l)) do return

	room := f32(len(cards) + 1)
	low: f32 = 0
	if at > 0 {
		low = card(rest[at - 1]).pos
	} else if len(rest) > 0 {
		low = card(rest[0]).pos - room
	}
	high := low + room
	if at < len(rest) {
		high = card(rest[at]).pos
	}

	check(db.begin())
	for c, i in cards {
		wrote(db.card_move(c, l, low + (high - low) * f32(i + 1) / room))
	}
	check(db.commit())
}

// duplicate_card copies a card, all but its comments and history, before the index-th card of l.
duplicate_card :: proc(source: Card_Id, l: List_Id, index: int) -> Card_Id {
	original := card(source)
	source_board := board_of(source)
	target_board := list(l).board
	source_labels := card_labels(source)

	check(db.begin())
	copy_id := new_card(l, original.title, index)
	set_card_body(copy_id, original.body)

	for source_label in source_labels {
		wanted := label(source_label)
		target_label := source_label
		if source_board != target_board {
			target_label = 0
			for other in labels_of(target_board) {
				if label(other).name == wanted.name do target_label = other
			}
			if target_label == 0 {
				target_label = new_label(target_board, wanted.name)
				set_label_tint(target_label, wanted.tint)
			}
		}
		toggle_label(copy_id, target_label)
	}

	for source_item in items_of(source) {
		original_item := item(source_item)
		new_item := add_item(copy_id, original_item.text)
		set_item_done(new_item, original_item.done)
	}

	for source_file in files_of(source) {
		attached := file(source_file)
		attached.card = copy_id
		new_file, err := db.file_create(attached)
		wrote(err)
		if source_file == original.cover do set_card_cover(copy_id, new_file)
	}
	check(db.commit())

	return copy_id
}

activity :: proc(c: Card_Id, text: string) {
	_, err := db.event_create(c, .Activity, text, now())
	wrote(err)
}

add_comment :: proc(c: Card_Id, text: string) -> int {
	e, err := db.event_create(c, .Comment, text, now())
	wrote(err)
	return e
}

add_item :: proc(c: Card_Id, text: string) -> int {
	pos, err := db.item_pos_end(c)
	check(err)
	i, create_err := db.item_create(c, text, pos)
	wrote(create_err)
	return i
}

move_item :: proc(it: int, index: int) {
	ps := make([dynamic]f32, context.temp_allocator)
	for i in items_of(item(it).card) do if i != it do append(&ps, item(i).pos)
	wrote(db.item_set_pos(it, pos_before(ps[:], index)))
}

set_board_title :: proc(b: Board_Id, v: string) {
	if board(b).title != v do wrote(db.board_set_title(b, v))
}

set_list_title :: proc(l: List_Id, v: string) {
	if list(l).title != v do wrote(db.list_set_title(l, v))
}

set_card_title :: proc(c: Card_Id, v: string) {
	if card(c).title != v do wrote(db.card_set_title(c, v))
}

set_card_body :: proc(c: Card_Id, v: string) {
	if card(c).body != v do wrote(db.card_set_body(c, v))
}

set_card_cover :: proc(c: Card_Id, f: int) {wrote(db.card_set_cover(c, f))}
set_card_opened :: proc(c: Card_Id) {wrote(db.card_set_opened(c, now()))}

set_card_completed :: proc(c: Card_Id, completed: bool) {
	at: i64 = 0
	if completed do at = now()
	wrote(db.card_set_completed(c, at))
}

set_item_text :: proc(i: int, v: string) {
	if item(i).text != v do wrote(db.item_set_text(i, v))
}

set_item_done :: proc(i: int, done: bool) {wrote(db.item_set_done(i, done))}
delete_item :: proc(i: int) {wrote(db.item_delete(i))}

set_event_text :: proc(e: int, v: string) {
	if event(e).text != v do wrote(db.event_set_text(e, v))
}

delete_event :: proc(e: int) {wrote(db.event_delete(e))}

set_file_name :: proc(f: int, v: string) {
	if file(f).name != v do wrote(db.file_set_name(f, v))
}

set_file_pixels :: proc(f: int, w, h: i32) {wrote(db.file_set_pixels(f, w, h))}
set_file_count :: proc(f: int, path: string, count: i32) {wrote(db.file_set_count(f, path, count))}
delete_file :: proc(f: int) {wrote(db.file_delete(f))}

// new_label makes a label on board b in the next free slot and colour.
new_label :: proc(b: Board_Id, name: string) -> Label_Id {
	used: Label_Set
	n := 0
	for l in labels_of(b) {
		used += {int(label(l).slot)}
		n += 1
	}
	slot := 0
	for slot < 63 && (slot in used) do slot += 1
	tints := [?]Tint{.Sky, .Amber, .Green, .Pink, .Red, .Gray}
	l, err := db.label_create(b, u8(slot), name, tints[n % len(tints)])
	wrote(err)
	return l
}

set_label_name :: proc(l: Label_Id, v: string) {
	if label(l).name != v do wrote(db.label_set_name(l, v))
}

set_label_tint :: proc(l: Label_Id, t: Tint) {wrote(db.label_set_tint(l, t))}
delete_label :: proc(l: Label_Id) {wrote(db.label_delete(l))}

toggle_label :: proc(c: Card_Id, l: Label_Id) {
	set := label_set(c) ~ {int(label(l).slot)}
	wrote(db.card_set_labels(c, transmute(i64)set))
}

// Archiving and deleting.

archive_board :: proc(b: Board_Id) {
	if board(b).pinned != 0 do set_board_pinned(b, 0)
	wrote(db.board_set_archived(b, now()))
}

set_board_pinned :: proc(b: Board_Id, pinned: i64) {wrote(db.board_set_pinned(b, pinned))}
archive_list :: proc(l: List_Id) {wrote(db.list_set_archived(l, now()))}
archive_card :: proc(c: Card_Id) {wrote(db.card_set_archived(c, now()))}

restore :: proc(a: Archived) {
	check(db.begin())
	switch a.kind {
	case .Board:
		wrote(db.board_set_archived(Board_Id(a.id), 0))
	case .List:
		wrote(db.list_set_archived(List_Id(a.id), 0))
	case .Card:
		c := Card_Id(a.id)
		l, b := card(c).list, board_of(c)
		wrote(db.card_set_archived(c, 0))
		// Its list may be archived too: it comes back with the card.
		wrote(db.list_set_archived(l, 0))
		wrote(db.board_set_archived(b, 0))
	}
	check(db.commit())
}

delete_board :: proc(b: Board_Id) {wrote(db.board_delete(b))}

// delete_for_good drops a row and what's in it.
delete_for_good :: proc(a: Archived) {
	switch a.kind {
	case .Board:
		delete_board(Board_Id(a.id))
	case .List:
		wrote(db.list_delete(List_Id(a.id)))
	case .Card:
		wrote(db.card_delete(Card_Id(a.id)))
	}
}

// card_path is where a card is: "Work › Doing".
card_path :: proc(c: Card_Id) -> string {
	l := list(card(c).list)
	return fmt.tprintf("%s › %s", untitled(board(l.board).title), untitled(l.title))
}

index_fold :: proc(s, q: string) -> int {
	if len(q) == 0 || len(q) > len(s) do return -1
	for i in 0 ..= len(s) - len(q) do if strings.equal_fold(s[i:i + len(q)], q) do return i
	return -1
}

// Opening.

// store_open opens the database, and seeds it on a first run with $SV2_SEED. With cli it says
// false, quietly, if the app holds it.
store_open :: proc(cli := false) -> bool {
	path := db.path()
	fresh := path == ":memory:" || !os.exists(path)
	if err := db.open(); err != nil {
		if cli && err == db.Error.Busy do return false
		fmt.eprintfln("systemv2: can't open %s: %v", path, err)
		os.exit(1)
	}
	if fresh {
		if sc := os.get_env("SV2_SEED", context.temp_allocator); sc != "" {
			if !seed(sc) do fmt.eprintfln("systemv2: no scenario %q, one of %v", sc, SCENARIOS)
		} else if os.get_env("SV2_DB", context.temp_allocator) == "" {
			import_notes(fmt.tprintf("%s/notes.db", db.app_dir()))
		}
	}
	return true
}

// import_notes brings the boards over from the notes app this was, once: its lists and open
// tasks become cards, subtasks a checklist, the task's notes its description and its log
// lines comments. Done tasks come over archived. The old file stays as it was.
@(private = "file")
import_notes :: proc(path: string) {
	if !os.exists(path) do return
	notes, logs, err := db.notes_read(path, context.temp_allocator)
	if err != .None do return

	boards := make(map[i64]Board_Id, context.temp_allocator)
	lists := make(map[i64]List_Id, context.temp_allocator)
	cards := make(map[i64]Card_Id, context.temp_allocator)
	t := now()

	check(db.begin())
	for n in notes {
		switch n.kind {
		case 1:
			boards[n.id] = new_board(n.title)
		case 2:
			if b, ok := boards[n.parent]; ok do lists[n.id] = new_list(b, n.title)
		case 3:
			if l, ok := lists[n.parent]; ok {
				pos, pos_err := db.card_pos_end(l)
				check(pos_err)
				// Days since 1970, to noon that day.
				c, create_err := db.card_create(l, n.title, pos, n.created * 86400 + 43200)
				wrote(create_err)
				set_card_body(c, n.body)
				if n.done do wrote(db.card_set_archived(c, t))
				cards[n.id] = c
			} else if c, has := cards[n.parent]; has {
				it := add_item(c, n.title)
				set_item_done(it, n.done)
			}
		}
	}
	for log in logs {
		c, ok := cards[log.note]
		if !ok do continue
		_, event_err := db.event_create(c, .Comment, log.text, log.day * 86400 + log.minute * 60)
		wrote(event_err)
	}
	check(db.commit())
}

// Time.

now :: proc() -> Time {
	if pinned_now != 0 do return pinned_now
	return Time(libc.time(nil))
}

// $SV2_NOW (2026-11-15) pins the clock to noon that day, so screenshots
// stay put.
pinned_now: Time

pin_now :: proc() {
	s := os.get_env("SV2_NOW", context.temp_allocator)
	if len(s) != 10 do return
	y, _ := strconv.parse_int(s[0:4])
	m, _ := strconv.parse_int(s[5:7])
	d, _ := strconv.parse_int(s[8:10])
	tm := libc.tm {
		tm_year  = i32(y - 1900),
		tm_mon   = i32(m - 1),
		tm_mday  = i32(d),
		tm_hour  = 12,
		tm_isdst = -1,
	}
	pinned_now = Time(libc.mktime(&tm))
}

@(private = "file")
local :: proc(t: Time) -> libc.tm {
	tt := libc.time_t(t)
	return libc.localtime(&tt)^
}

@(private = "file")
day_of :: proc(t: Time) -> int {
	tm := local(t)
	return int(tm.tm_year) * 400 + int(tm.tm_yday)
}

MONTHS := [12]string{"Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"}
WEEKDAYS := [7]string{"Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"}

date_text :: proc(t: Time) -> string {
	tm := local(t)
	return fmt.tprintf("%s %d, %d", MONTHS[tm.tm_mon], tm.tm_mday, tm.tm_year + 1900)
}

// ago says when t was: "Just now", "2h ago", "Yesterday", "Mon", "Nov 14".
ago :: proc(t: Time) -> string {
	n := now()
	s := n - t
	days := day_of(n) - day_of(t)
	tm := local(t)
	switch {
	case s < 60:
		return "Just now"
	case s < 3600:
		return fmt.tprintf("%dm ago", s / 60)
	case days == 0:
		return fmt.tprintf("%dh ago", s / 3600)
	case days == 1:
		return "Yesterday"
	case days < 7 && days > 0:
		return WEEKDAYS[tm.tm_wday]
	case local(n).tm_year != tm.tm_year:
		return fmt.tprintf("%s %d, %d", MONTHS[tm.tm_mon], tm.tm_mday, tm.tm_year + 1900)
	}
	return fmt.tprintf("%s %d", MONTHS[tm.tm_mon], tm.tm_mday)
}
