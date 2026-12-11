package db

type (
	BoardID int64
	ListID  int64
	CardID  int64
	LabelID int64
)

type Tint int

const (
	Gray Tint = iota
	Amber
	Sky
	Green
	Pink
	Red
)

type EventKind int

const (
	Comment EventKind = iota
	Activity
)

type FileKind int

const (
	PlainFile FileKind = iota
	Folder
	Image
	Video
)

type Screen int

const (
	ScreenBoards Screen = iota
	ScreenBoard
	ScreenArchived
)

// Every row is comparable, so views can tell whether one changed.

type Board struct {
	ID       BoardID
	Title    string
	Pos      float64
	Archived int64
	Pinned   int64 // its place among the pinned boards, 0 when not one
}

type List struct {
	ID       ListID
	Board    BoardID
	Title    string
	Pos      float64
	Archived int64
}

// Card is a card's row with what its tile shows.
type Card struct {
	ID       CardID
	List     ListID
	Title    string
	Body     string
	Pos      float64
	Labels   int64 // a bit per label slot of its board
	Cover    int64 // a file, shown over the title
	Created  int64
	Opened   int64
	Archived int64

	Items     int
	Done      int
	Comments  int
	Files     int
	CoverPath string // "" without an image as cover
}

type Label struct {
	ID    LabelID
	Board BoardID
	Slot  int
	Name  string
	Tint  Tint
}

type Item struct {
	ID   int64
	Card CardID
	Text string
	Done bool
	Pos  float64
}

type Event struct {
	ID   int64
	Card CardID
	Kind EventKind
	Text string
	At   int64
}

// File is a file linked where it lies on disk, not copied.
type File struct {
	ID    int64
	Card  CardID
	Kind  FileKind
	Path  string
	Name  string
	Size  int64 // bytes, for a file
	W, H  int   // pixels, for an image
	Count int   // items in a folder, seconds of a video
	Added int64
}

type Place struct {
	Screen Screen
	Board  BoardID
	Card   CardID
}
