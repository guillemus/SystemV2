package systemv2

import "core:c/libc"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:reflect"
import "core:slice"
import "core:strconv"
import "core:strings"

// One person's boards. Boards hold lists, lists hold cards, and a card has
// labels, a description, a checklist, files and comments. Each kind of row
// sits in its own array and points at others by index; index 0 is never
// used, so 0 means none, and a row deleted for good keeps its slot.
// Archived rows show on the Archived screen until restored or deleted.

Board_Id :: distinct i32
List_Id :: distinct i32
Card_Id :: distinct i32
Label_Id :: distinct i32

// Time is unix seconds.
Time :: i64

Board :: struct {
	title:    string,
	pos:      f32,
	archived: Time,
	deleted:  bool,
}

List :: struct {
	board:    Board_Id,
	title:    string,
	pos:      f32,
	archived: Time,
	deleted:  bool,
}

// A card's labels are slots among its board's labels.
Label_Set :: bit_set[0 ..< 64;u64]

Card :: struct {
	list:     List_Id,
	title:    string,
	body:     string,
	pos:      f32,
	labels:   Label_Set,
	cover:    i32, // a file, shown over the title
	created:  Time,
	opened:   Time,
	archived: Time,
	deleted:  bool,
}

Label :: struct {
	board:   Board_Id,
	slot:    u8,
	name:    string,
	tint:    Tint,
	deleted: bool,
}

Item :: struct {
	card:    Card_Id,
	text:    string,
	done:    bool,
	pos:     f32,
	deleted: bool,
}

Event_Kind :: enum u8 {
	Comment,
	Activity,
}

Event :: struct {
	card:    Card_Id,
	kind:    Event_Kind,
	text:    string,
	at:      Time,
	deleted: bool,
}

File_Kind :: enum u8 {
	File,
	Folder,
	Image,
	Video,
}

// A file is linked where it lies on disk, not copied.
File :: struct {
	card:    Card_Id,
	kind:    File_Kind,
	path:    string,
	name:    string,
	size:    i64, // bytes, for a file
	w:       i32, // pixels, for an image
	h:       i32,
	count:   i32, // items in a folder, seconds of a video
	added:   Time,
	deleted: bool,
}

Data :: struct {
	boards: [dynamic]Board,
	lists:  [dynamic]List,
	cards:  [dynamic]Card,
	labels: [dynamic]Label,
	items:  [dynamic]Item,
	events: [dynamic]Event,
	files:  [dynamic]File,
}

Store :: struct {
	using data: Data,
	dirty:      bool,
	dirty_at:   f64,
	gen:        u64, // bumped on every change
}

db: Store

board :: proc(b: Board_Id) -> ^Board {return &db.boards[in_range(int(b), len(db.boards))]}
list :: proc(l: List_Id) -> ^List {return &db.lists[in_range(int(l), len(db.lists))]}
card :: proc(c: Card_Id) -> ^Card {return &db.cards[in_range(int(c), len(db.cards))]}
label :: proc(l: Label_Id) -> ^Label {return &db.labels[in_range(int(l), len(db.labels))]}

@(private = "file")
in_range :: proc(i, n: int) -> int {
	return i > 0 && i < n ? i : 0
}

// store_init gives every table its unused first row.
store_init :: proc() {
	if len(db.boards) == 0 do append(&db.boards, Board{deleted = true})
	if len(db.lists) == 0 do append(&db.lists, List{deleted = true})
	if len(db.cards) == 0 do append(&db.cards, Card{deleted = true})
	if len(db.labels) == 0 do append(&db.labels, Label{deleted = true})
	if len(db.items) == 0 do append(&db.items, Item{deleted = true})
	if len(db.events) == 0 do append(&db.events, Event{deleted = true})
	if len(db.files) == 0 do append(&db.files, File{deleted = true})
}

touch :: proc() {
	db.dirty = true
	db.dirty_at = ui != nil ? ui.time : 0
	db.gen += 1
}

set_text :: proc(s: ^string, v: string) {
	if s^ == v do return
	delete(s^)
	s^ = strings.clone(v)
	touch()
}

// Rows with strings are copied and freed through their string fields.

row_clone :: proc(r: $T, a := context.allocator) -> T {
	c := r
	for f in reflect.struct_fields_zipped(T) {
		if f.type.id != string do continue
		s := (^string)(uintptr(&c) + f.offset)
		s^ = strings.clone(s^, a)
	}
	return c
}

row_free :: proc(r: ^$T) {
	for f in reflect.struct_fields_zipped(T) {
		if f.type.id != string do continue
		s := (^string)(uintptr(r) + f.offset)
		delete(s^)
		s^ = ""
	}
}

data_clone :: proc(d: ^Data, a: mem.Allocator) -> Data {
	out: Data
	copy_rows :: proc(dst: ^[dynamic]$T, src: [dynamic]T, a: mem.Allocator) {
		dst^ = make([dynamic]T, 0, len(src), a)
		for r in src do append(dst, row_clone(r, a))
	}
	copy_rows(&out.boards, d.boards, a)
	copy_rows(&out.lists, d.lists, a)
	copy_rows(&out.cards, d.cards, a)
	copy_rows(&out.labels, d.labels, a)
	copy_rows(&out.items, d.items, a)
	copy_rows(&out.events, d.events, a)
	copy_rows(&out.files, d.files, a)
	return out
}

// data_set replaces the store's rows with heap copies of d's.
data_set :: proc(d: ^Data) {
	put :: proc(dst: ^[dynamic]$T, src: [dynamic]T) {
		for &r in dst do row_free(&r)
		clear(dst)
		for r in src do append(dst, row_clone(r))
	}
	put(&db.boards, d.boards)
	put(&db.lists, d.lists)
	put(&db.cards, d.cards)
	put(&db.labels, d.labels)
	put(&db.items, d.items)
	put(&db.events, d.events)
	put(&db.files, d.files)
	touch()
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

// Lookups. The live rows of each kind, in their order.

boards_live :: proc() -> []Board_Id {
	out := make([dynamic]Board_Id, context.temp_allocator)
	for b, i in db.boards do if i > 0 && !b.deleted && b.archived == 0 do append(&out, Board_Id(i))
	slice.sort_by(out[:], proc(a, b: Board_Id) -> bool {return board(a).pos < board(b).pos})
	return out[:]
}

lists_of :: proc(b: Board_Id) -> []List_Id {
	out := make([dynamic]List_Id, context.temp_allocator)
	for l, i in db.lists do if i > 0 && !l.deleted && l.archived == 0 && l.board == b do append(&out, List_Id(i))
	slice.sort_by(out[:], proc(a, b: List_Id) -> bool {return list(a).pos < list(b).pos})
	return out[:]
}

// Cards per list are asked for on every frame of a board, so they're kept
// sorted and rebuilt only after a change.
@(private = "file")
Card_Index :: struct {
	gen: u64,
	ok:  bool,
	of:  map[List_Id][dynamic]Card_Id,
}

@(private = "file")
card_index: Card_Index

cards_of :: proc(l: List_Id) -> []Card_Id {
	ci := &card_index
	if !ci.ok || ci.gen != db.gen {
		for _, &v in ci.of do clear(&v)
		for c, i in db.cards {
			if i == 0 || c.deleted || c.archived != 0 do continue
			if c.list not_in ci.of do ci.of[c.list] = make([dynamic]Card_Id)
			append(&ci.of[c.list], Card_Id(i))
		}
		for _, &v in ci.of do slice.sort_by(v[:], proc(a, b: Card_Id) -> bool {return card(a).pos < card(b).pos})
		ci.gen, ci.ok = db.gen, true
	}
	if v, ok := ci.of[l]; ok do return v[:]
	return nil
}

board_of :: proc(c: Card_Id) -> Board_Id {
	return list(card(c).list).board
}

labels_of :: proc(b: Board_Id) -> []Label_Id {
	out := make([dynamic]Label_Id, context.temp_allocator)
	for l, i in db.labels do if i > 0 && !l.deleted && l.board == b do append(&out, Label_Id(i))
	return out[:]
}

// card_labels are the labels on a card, in the board's order.
card_labels :: proc(c: Card_Id) -> []Label_Id {
	out := make([dynamic]Label_Id, context.temp_allocator)
	set := card(c).labels
	for l in labels_of(board_of(c)) do if int(label(l).slot) in set do append(&out, l)
	return out[:]
}

items_of :: proc(c: Card_Id) -> []int {
	out := make([dynamic]int, context.temp_allocator)
	for it, i in db.items do if i > 0 && !it.deleted && it.card == c do append(&out, i)
	slice.sort_by(out[:], proc(a, b: int) -> bool {return db.items[a].pos < db.items[b].pos})
	return out[:]
}

// events_of are a card's comments and what happened to it, newest first.
events_of :: proc(c: Card_Id) -> []int {
	out := make([dynamic]int, context.temp_allocator)
	for e, i in db.events do if i > 0 && !e.deleted && e.card == c do append(&out, i)
	slice.sort_by(out[:], proc(a, b: int) -> bool {
		if db.events[a].at != db.events[b].at do return db.events[a].at > db.events[b].at
		return a > b
	})
	return out[:]
}

files_of :: proc(c: Card_Id) -> []int {
	out := make([dynamic]int, context.temp_allocator)
	for f, i in db.files do if i > 0 && !f.deleted && f.card == c do append(&out, i)
	return out[:]
}

Card_Counts :: struct {
	done, items, comments, files: int,
}

card_counts :: proc(c: Card_Id) -> (n: Card_Counts) {
	for it, i in db.items {
		if i == 0 || it.deleted || it.card != c do continue
		n.items += 1
		if it.done do n.done += 1
	}
	for e, i in db.events do if i > 0 && !e.deleted && e.card == c && e.kind == .Comment do n.comments += 1
	for f, i in db.files do if i > 0 && !f.deleted && f.card == c do n.files += 1
	return
}

// cover_of is the image shown over a card, or "".
cover_of :: proc(c: Card_Id) -> string {
	f := int(card(c).cover)
	if f <= 0 || f >= len(db.files) do return ""
	file := db.files[f]
	if file.deleted || file.kind != .Image do return ""
	return file.path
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

// Changes.

new_board :: proc(title: string) -> Board_Id {
	ps := board_positions(0)
	append(&db.boards, Board{title = strings.clone(title), pos = pos_before(ps, len(ps))})
	touch()
	return Board_Id(len(db.boards) - 1)
}

@(private = "file")
board_positions :: proc(skip: Board_Id) -> []f32 {
	out := make([dynamic]f32, context.temp_allocator)
	for b in boards_live() do if b != skip do append(&out, board(b).pos)
	return out[:]
}

move_board :: proc(b: Board_Id, index: int) {
	board(b).pos = pos_before(board_positions(b), index)
	touch()
}

new_list :: proc(b: Board_Id, title: string) -> List_Id {
	ps := list_positions(b, 0)
	append(&db.lists, List{board = b, title = strings.clone(title), pos = pos_before(ps, len(ps))})
	touch()
	return List_Id(len(db.lists) - 1)
}

@(private = "file")
list_positions :: proc(b: Board_Id, skip: List_Id) -> []f32 {
	out := make([dynamic]f32, context.temp_allocator)
	for l in lists_of(b) do if l != skip do append(&out, list(l).pos)
	return out[:]
}

move_list :: proc(l: List_Id, index: int) {
	list(l).pos = pos_before(list_positions(list(l).board, l), index)
	touch()
}

new_card :: proc(l: List_Id, title: string) -> Card_Id {
	ps := card_positions(l, 0)
	t := now()
	append(&db.cards, Card{list = l, title = strings.clone(title), pos = pos_before(ps, len(ps)), created = t})
	c := Card_Id(len(db.cards) - 1)
	activity(c, fmt.tprintf("Added to %s", untitled(list(l).title)))
	touch()
	return c
}

@(private = "file")
card_positions :: proc(l: List_Id, skip: Card_Id) -> []f32 {
	out := make([dynamic]f32, context.temp_allocator)
	for c in cards_of(l) do if c != skip do append(&out, card(c).pos)
	return out[:]
}

// move_card puts a card into list l before its index-th other card.
move_card :: proc(c: Card_Id, l: List_Id, index: int) {
	from := card(c).list
	card(c).pos = pos_before(card_positions(l, c), index)
	card(c).list = l
	if from != l do activity(c, fmt.tprintf("Moved from %s to %s", untitled(list(from).title), untitled(list(l).title)))
	touch()
}

activity :: proc(c: Card_Id, text: string) {
	append(&db.events, Event{card = c, kind = .Activity, text = strings.clone(text), at = now()})
	touch()
}

add_comment :: proc(c: Card_Id, text: string) {
	append(&db.events, Event{card = c, kind = .Comment, text = strings.clone(text), at = now()})
	touch()
}

add_item :: proc(c: Card_Id, text: string) -> int {
	ps := make([dynamic]f32, context.temp_allocator)
	for i in items_of(c) do append(&ps, db.items[i].pos)
	append(&db.items, Item{card = c, text = strings.clone(text), pos = pos_before(ps[:], len(ps))})
	touch()
	return len(db.items) - 1
}

move_item :: proc(it: int, index: int) {
	ps := make([dynamic]f32, context.temp_allocator)
	for i in items_of(db.items[it].card) do if i != it do append(&ps, db.items[i].pos)
	db.items[it].pos = pos_before(ps[:], index)
	touch()
}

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
	append(&db.labels, Label{board = b, slot = u8(slot), name = strings.clone(name), tint = tints[n % len(tints)]})
	touch()
	return Label_Id(len(db.labels) - 1)
}

delete_label :: proc(l: Label_Id) {
	lb := label(l)
	for &c, i in db.cards do if i > 0 && list(c.list).board == lb.board do c.labels -= {int(lb.slot)}
	lb.deleted = true
	touch()
}

toggle_label :: proc(c: Card_Id, l: Label_Id) {
	s := int(label(l).slot)
	if s in card(c).labels do card(c).labels -= {s}
	else do card(c).labels += {s}
	touch()
}

// Archiving and deleting.

Archived_Kind :: enum u8 {
	Board,
	List,
	Card,
}

Archived :: struct {
	kind: Archived_Kind,
	id:   i32,
	at:   Time,
}

// archived lists what's archived, the latest first.
archived :: proc() -> []Archived {
	out := make([dynamic]Archived, context.temp_allocator)
	for b, i in db.boards do if i > 0 && !b.deleted && b.archived != 0 do append(&out, Archived{.Board, i32(i), b.archived})
	for l, i in db.lists do if i > 0 && !l.deleted && l.archived != 0 && !board(l.board).deleted do append(&out, Archived{.List, i32(i), l.archived})
	for c, i in db.cards {
		if i == 0 || c.deleted || c.archived == 0 do continue
		l := list(c.list)
		if l.deleted || board(l.board).deleted do continue
		append(&out, Archived{.Card, i32(i), c.archived})
	}
	slice.sort_by(out[:], proc(a, b: Archived) -> bool {return a.at > b.at})
	return out[:]
}

archive_board :: proc(b: Board_Id) {board(b).archived = now(); touch()}
archive_list :: proc(l: List_Id) {list(l).archived = now(); touch()}
archive_card :: proc(c: Card_Id) {card(c).archived = now(); touch()}

restore :: proc(a: Archived) {
	switch a.kind {
	case .Board:
		board(Board_Id(a.id)).archived = 0
	case .List:
		list(List_Id(a.id)).archived = 0
	case .Card:
		c := Card_Id(a.id)
		card(c).archived = 0
		// Its list may be archived too: it comes back with the card.
		list(card(c).list).archived = 0
		board(board_of(c)).archived = 0
	}
	touch()
}

// delete_for_good drops a row and what's in it. Text goes at once; the
// slot stays, so indexes hold.
delete_for_good :: proc(a: Archived) {
	switch a.kind {
	case .Board:
		b := Board_Id(a.id)
		for &l, i in db.lists do if l.board == b do drop_list(List_Id(i))
		for &l in db.labels do if l.board == b do l.deleted = true
		drop(&db.boards[b])
	case .List:
		drop_list(List_Id(a.id))
	case .Card:
		drop_card(Card_Id(a.id))
	}
	touch()
}

@(private = "file")
drop :: proc(r: ^$T) {
	row_free(r)
	r.deleted = true
}

@(private = "file")
drop_list :: proc(l: List_Id) {
	for &c, i in db.cards do if i > 0 && c.list == l do drop_card(Card_Id(i))
	drop(list(l))
}

@(private = "file")
drop_card :: proc(c: Card_Id) {
	for &it in db.items do if it.card == c do drop(&it)
	for &e in db.events do if e.card == c do drop(&e)
	for &f in db.files do if f.card == c do drop(&f)
	drop(card(c))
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
