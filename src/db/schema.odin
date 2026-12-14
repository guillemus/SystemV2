package db

// A struct per table of schema.sql, column for column.

Board_Id :: distinct i32
List_Id :: distinct i32
Card_Id :: distinct i32
Label_Id :: distinct i32

Tint :: enum u8 {
	Gray,
	Amber,
	Sky,
	Green,
	Pink,
	Red,
}

Event_Kind :: enum u8 {
	Comment,
	Activity,
}

File_Kind :: enum u8 {
	File,
	Folder,
	Image,
	Video,
}

Screen :: enum u8 {
	Boards,
	Board,
	Archived,
}

Board_Row :: struct {
	id:       Board_Id,
	title:    string,
	pos:      f32,
	archived: i64,
	pinned:   i64, // its place among the pinned boards, 0 when not one
}

List_Row :: struct {
	id:       List_Id,
	board:    Board_Id,
	title:    string,
	pos:      f32,
	archived: i64,
}

Card_Row :: struct {
	id:        Card_Id,
	list:      List_Id,
	title:     string,
	body:      string,
	pos:       f32,
	labels:    i64, // a bit per label slot of its board
	cover:     int, // a file, shown over the title
	created:   i64,
	opened:    i64,
	archived:  i64,
	completed: i64, // when it was marked complete, 0 while not
}

Label_Row :: struct {
	id:    Label_Id,
	board: Board_Id,
	slot:  u8,
	name:  string,
	tint:  Tint,
}

Item_Row :: struct {
	id:   int,
	card: Card_Id,
	text: string,
	done: bool,
	pos:  f32,
}

Event_Row :: struct {
	id:   int,
	card: Card_Id,
	kind: Event_Kind,
	text: string,
	at:   i64,
}

// A file is linked where it lies on disk, not copied.
File_Row :: struct {
	id:    int,
	card:  Card_Id,
	kind:  File_Kind,
	path:  string,
	name:  string,
	size:  i64, // bytes, for a file
	w:     i32, // pixels, for an image
	h:     i32,
	count: i32, // items in a folder, seconds of a video
	added: i64,
}

Place_Row :: struct {
	id:     int,
	screen: Screen,
	board:  Board_Id,
	card:   Card_Id,
}

@(private)
Schema_Table :: struct {
	table: string,
	row:   typeid,
}

@(private, rodata)
schema_rows := [?]Schema_Table {
	{"boards", Board_Row},
	{"cards", Card_Row},
	{"events", Event_Row},
	{"files", File_Row},
	{"items", Item_Row},
	{"labels", Label_Row},
	{"lists", List_Row},
	{"place", Place_Row},
}
