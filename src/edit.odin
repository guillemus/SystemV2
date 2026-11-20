package systemv2

import "core:math"
import "core:strings"
import "core:unicode"
import "core:unicode/utf8"

// Text editing. One field has the keyboard at a time; it keeps its text here
// while focused and hands every change back to whoever drew it, so the
// model always holds what's on screen. A field is drawn from a doc layout, so
// the text a person edits wraps and looks exactly like the text they read.

Snapshot :: struct {
	text:   string,
	caret:  int,
	anchor: int,
}

Editor :: struct {
	id:          Id,
	buf:         [dynamic]u8,
	caret:       int,
	anchor:      int,
	want_x:      f32, // the x Up and Down aim for, -1 for none
	undo:        [dynamic]Snapshot,
	redo:        [dynamic]Snapshot,
	last_kind:   int, // 1 typing, 2 deleting, 3 anything else
	last_at:     f64,
	typed_at:    f64, // the caret shows solid for a moment after this
	drag:        bool,
	grain:       int, // a drag extends by 0 characters, 1 words, 2 paragraphs
	grain_lo:    int,
	grain_hi:    int,
	scroll_x:    f32,
	claimed:     bool, // a field took this frame's press
	seen:        bool, // the focused field was drawn this frame
	pending:     string, // text the next focus starts with, for fields opened by typing
	select_all:  bool, // the next focus selects everything
	caret_end:   bool, // the next focus puts the caret at the end
	must_draw:   bool,
	place_at:    int, // or here, -1 for not
	place_x:     f32, // or under this x on screen, on its first or last line, -1 for not
	place_last:  bool,
	rect:        Rect,
	caret_box:   Rect, // where the caret is on screen
	link:        Link_Suggest,
	follow:      Id, // the scroll region to bring the caret into view, this frame
}

ed := Editor{place_at = -1, place_x = -1}

Field_Opts :: struct {
	placeholder: string,
	place_color: Color,
	multiline:   bool, // Enter makes a new line instead of submitting
	caret_color: Color,
	min_h:       f32,
	no_click:    bool, // a press doesn't focus it; the caller focuses it
}

Field :: struct {
	text:      string,
	changed:   bool,
	submitted: bool, // Enter in a one-line field
	cancelled: bool, // Escape
	focused:   bool,
	height:    f32,
	doc:       Doc,
	caret_y:   f32, // the caret's line, from the field's top
	backspace_empty: bool, // Backspace in an empty field
	backspace_start: bool, // Backspace with the caret at the start of a field with text
	up, down:  bool, // arrows past the first or last line
	link:      string, // a link was clicked, to this title
}

SELECTION :: Color{139, 124, 246, 82}

focus :: proc(fid: Id, text: string = "") {
	if ed.id == fid do return
	ed.id = fid
	clear(&ed.buf)
	append(&ed.buf, text)
	ed.caret = len(ed.buf)
	ed.anchor = ed.caret
	ed.want_x = -1
	clear(&ed.undo)
	clear(&ed.redo)
	ed.last_kind = 0
	ed.typed_at = ui.t
	ed.scroll_x = 0
	ed.drag = false
}

// focus_later focuses fid as it's next drawn, with the caret at the end or
// everything selected.
focus_later :: proc(fid: Id, select_all := false) {
	ed.id = fid
	ed.pending = "\x00"
	ed.select_all = select_all
	ed.caret_end = !select_all
	ed.place_at = -1
	ed.place_x = -1
}

// focus_at focuses fid as it's next drawn with the caret at byte at, or at
// the end for -1.
focus_at :: proc(fid: Id, at: int) {
	focus_later(fid)
	ed.place_at = at
	ed.place_x = -1
}

// focus_x focuses fid as it's next drawn with the caret under screen x, on
// its first line, or its last for coming up from below.
focus_x :: proc(fid: Id, x: f32, last: bool) {
	focus_later(fid)
	ed.place_at = -1
	ed.place_x = x
	ed.place_last = last
}

blur :: proc() {
	ed.id = 0
	ed.drag = false
}

focused :: proc(fid: Id) -> bool {
	return ed.id == fid && fid != 0
}

edit_begin :: proc() {
	ed.claimed = false
	ed.seen = false
}

// edit_end drops the focus when the press of this frame landed outside the
// focused field, or that field wasn't drawn at all.
edit_end :: proc() {
	must_draw := ed.must_draw
	ed.must_draw = false
	if ed.id == 0 do return
	if must_draw && !ed.seen {
		ed.pending = ""
		blur()
		return
	}
	if plat.pressed && !ed.claimed && !contains(ed.rect, plat.mouse) do blur()
	else if !ed.seen && ed.pending == "" do blur()
}

text_of :: proc() -> string {
	return string(ed.buf[:])
}

edit_forget :: proc() {
	for s in ed.undo do delete(s.text)
	for s in ed.redo do delete(s.text)
	clear(&ed.undo)
	clear(&ed.redo)
	ed.last_kind = 0
}

sel :: proc() -> (lo, hi: int) {
	return min(ed.caret, ed.anchor), max(ed.caret, ed.anchor)
}

@(private = "file")
snapshot :: proc(kind: int) {
	fresh := kind != ed.last_kind || ui.t - ed.last_at > 1 || kind == 3
	ed.last_kind = kind
	ed.last_at = ui.t
	if !fresh do return
	append(&ed.undo, Snapshot{strings.clone(text_of()), ed.caret, ed.anchor})
	if len(ed.undo) > 300 {
		delete(ed.undo[0].text)
		ordered_remove(&ed.undo, 0)
	}
	for s in ed.redo do delete(s.text)
	clear(&ed.redo)
}

@(private = "file")
restore :: proc(from, to: ^[dynamic]Snapshot) {
	if len(from) == 0 do return
	s := pop(from)
	append(to, Snapshot{strings.clone(text_of()), ed.caret, ed.anchor})
	clear(&ed.buf)
	append(&ed.buf, s.text)
	ed.caret, ed.anchor = s.caret, s.anchor
	delete(s.text)
	ed.last_kind = 0
}

// replace puts s where the selection is.
@(private = "file")
replace :: proc(s: string, kind: int) {
	lo, hi := sel()
	snapshot(lo < hi ? 3 : kind)
	remove_range(&ed.buf, lo, hi)
	inject_at(&ed.buf, lo, s)
	ed.caret = lo + len(s)
	ed.anchor = ed.caret
	ed.want_x = -1
	ed.typed_at = ui.t
}

@(private = "file")
delete_range :: proc(lo, hi: int) {
	if lo >= hi do return
	snapshot(2)
	remove_range(&ed.buf, lo, hi)
	ed.caret, ed.anchor = lo, lo
	ed.want_x = -1
	ed.typed_at = ui.t
}

@(private = "file")
prev_rune :: proc(s: string, at: int) -> int {
	if at <= 0 do return 0
	_, n := utf8.decode_last_rune_in_string(s[:at])
	return at - n
}

@(private = "file")
next_rune :: proc(s: string, at: int) -> int {
	if at >= len(s) do return len(s)
	_, n := utf8.decode_rune_in_string(s[at:])
	return at + n
}

@(private = "file")
is_word :: proc(s: string, at: int) -> bool {
	if at < 0 || at >= len(s) do return false
	r, _ := utf8.decode_rune_in_string(s[at:])
	if r == '\'' || r == '’' {
		// An apostrophe between letters is part of the word, as in don't.
		p := prev_rune(s, at)
		n := next_rune(s, at)
		return p < at && n < len(s) && is_word(s, p) && is_word(s, n)
	}
	return unicode.is_letter(r) || unicode.is_digit(r) || r == '_'
}

// word_left and word_right move as Option-arrows do on a Mac: over any
// spaces and punctuation, then over the word.
word_left :: proc(s: string, at: int) -> int {
	i := at
	for i > 0 && !is_word(s, prev_rune(s, i)) do i = prev_rune(s, i)
	for i > 0 && is_word(s, prev_rune(s, i)) do i = prev_rune(s, i)
	return i
}

word_right :: proc(s: string, at: int) -> int {
	i := at
	for i < len(s) && !is_word(s, i) do i = next_rune(s, i)
	for i < len(s) && is_word(s, i) do i = next_rune(s, i)
	return i
}

// word_range is the word at, or the run of spaces or the one character.
word_range :: proc(s: string, at: int) -> (lo, hi: int) {
	if len(s) == 0 do return 0, 0
	i := min(at, len(s) - 1)
	if s[i] == '\n' && i > 0 do i = prev_rune(s, i)
	if is_word(s, i) {
		lo, hi = i, i
		for lo > 0 && is_word(s, prev_rune(s, lo)) do lo = prev_rune(s, lo)
		for hi < len(s) && is_word(s, hi) do hi = next_rune(s, hi)
		return
	}
	if s[i] == ' ' {
		lo, hi = i, i
		for lo > 0 && s[lo - 1] == ' ' do lo -= 1
		for hi < len(s) && s[hi] == ' ' do hi += 1
		return
	}
	return i, next_rune(s, i)
}

para_range :: proc(s: string, at: int) -> (lo, hi: int) {
	lo, hi = at, at
	for lo > 0 && s[lo - 1] != '\n' do lo -= 1
	for hi < len(s) && s[hi] != '\n' do hi += 1
	return
}

@(private = "file")
move :: proc(to: int, extend: bool) {
	ed.caret = clamp(to, 0, len(ed.buf))
	if !extend do ed.anchor = ed.caret
	ed.typed_at = ui.t
}

// edit_keys applies this frame's typing and editing keys to the focused
// field. Arrows up and down across lines need the layout, so they're left
// for the field.
@(private = "file")
edit_keys :: proc(f: ^Field, opts: Field_Opts, rich: bool) {
	s := text_of()
	for &e in plat.events {
		if e.used do continue
		if e.kind == .Text {
			if .Cmd in plat.mods do continue
			t := e.text
			if !opts.multiline do t, _ = strings.replace_all(t, "\n", " ", context.temp_allocator)
			// Undo takes back a word at a time: a space after a word starts a new step.
			if t == " " && ed.caret > 0 && is_word(s, prev_rune(s, ed.caret)) do ed.last_kind = 0
			replace(t, 1)
			// Typing "- " or "> " at a line's start is enough to make it a list
			// or a quote; nothing to do, the layout reads it from the text.
			e.used = true
			s = text_of()
			continue
		}
		m := e.mods & {.Shift, .Cmd, .Alt, .Ctrl}
		// The Control keys every Mac text field knows, from Emacs.
		if m - {.Shift} == {.Ctrl} {
			#partial switch e.key {
			case .F:
				e.key = .Right
			case .B:
				e.key = .Left
			case .N:
				e.key = .Down
			case .P:
				e.key = .Up
			case .H:
				e.key = .Backspace
			case .D:
				e.key = .Delete
			}
			#partial switch e.key {
			case .Right, .Left, .Down, .Up, .Backspace, .Delete:
				e.mods -= {.Ctrl}
				m -= {.Ctrl}
			}
		}
		shift := .Shift in m
		lo, hi := sel()
		handled := true
		switch e.key {
		case .Left:
			if .Cmd in m {
				handled = false // the field knows where the visual line starts
			} else if !shift && lo < hi {
				move(lo, false)
			} else if .Alt in m {
				move(word_left(s, ed.caret), shift)
			} else {
				move(prev_rune(s, ed.caret), shift)
			}
			ed.want_x = -1
		case .Right:
			if .Cmd in m {
				handled = false
			} else if !shift && lo < hi {
				move(hi, false)
			} else if .Alt in m {
				move(word_right(s, ed.caret), shift)
			} else {
				move(next_rune(s, ed.caret), shift)
			}
			ed.want_x = -1
		case .Home:
			move(0, shift)
		case .End:
			move(len(s), shift)
		case .Backspace:
			if lo < hi {
				delete_range(lo, hi)
			} else if len(s) == 0 {
				f.backspace_empty = true
			} else if ed.caret == 0 {
				f.backspace_start = true
			} else if .Cmd in m {
				pl, _ := para_range(s, ed.caret)
				delete_range(pl == ed.caret ? prev_rune(s, pl) : pl, ed.caret)
			} else if .Alt in m {
				delete_range(word_left(s, ed.caret), ed.caret)
			} else if rich {
				// Backspace right after "- " undoes the list item first.
				pl, _ := para_range(s, ed.caret)
				kind, pre, _ := para_kind(s[pl:])
				if kind != .Text && ed.caret == pl + pre {
					delete_range(pl, pl + pre)
				} else {
					delete_range(prev_rune(s, ed.caret), ed.caret)
				}
			} else {
				delete_range(prev_rune(s, ed.caret), ed.caret)
			}
		case .Delete:
			if lo < hi do delete_range(lo, hi)
			else if .Alt in m do delete_range(ed.caret, word_right(s, ed.caret))
			else if .Cmd in m {
				_, ph := para_range(s, ed.caret)
				delete_range(ed.caret, ph == ed.caret ? next_rune(s, ph) : ph)
			} else do delete_range(ed.caret, next_rune(s, ed.caret))
		case .Enter:
			if !opts.multiline || .Cmd in m {
				if m == {} || .Cmd in m {
					f.submitted = true
					if .Cmd in m do handled = false
				} else do handled = false
			} else if shift {
				replace("\n", 3)
			} else {
				// A new line keeps the list going; on an empty item it ends it.
				pl, _ := para_range(s, ed.caret)
				kind, pre, _ := para_kind(s[pl:])
				_, ph := para_range(s, ed.caret)
				if rich && kind == .Bullet && ph == pl + pre && lo == hi {
					delete_range(pl, ph)
				} else if rich && (kind == .Bullet || kind == .Quote) {
					replace(strings.concatenate({"\n", s[pl:pl + pre]}, context.temp_allocator), 3)
				} else {
					replace("\n", 3)
				}
			}
		case .Escape:
			f.cancelled = true
		case .Tab:
			handled = false
		case .A:
			if .Cmd in m {
				ed.anchor, ed.caret = 0, len(s)
			} else if .Ctrl in m {
				pl, _ := para_range(s, ed.caret)
				move(pl, shift)
				ed.want_x = -1
			} else do handled = false
		case .E:
			if .Ctrl in m {
				_, ph := para_range(s, ed.caret)
				move(ph, shift)
				ed.want_x = -1
			} else do handled = false
		case .K:
			if .Ctrl in m {
				// Kill to the paragraph's end, or the line break when already there.
				_, ph := para_range(s, ed.caret)
				end := ph == ed.caret ? next_rune(s, ph) : ph
				if end > ed.caret do clipboard_set(s[ed.caret:end])
				delete_range(ed.caret, end)
			} else do handled = false
		case .C, .X:
			if .Cmd in m {
				if lo < hi do clipboard_set(s[lo:hi])
				if e.key == .X do delete_range(lo, hi)
			} else do handled = false
		case .V:
			if .Cmd in m {
				t := clipboard_get()
				t, _ = strings.replace_all(t, "\r", "", context.temp_allocator)
				if !opts.multiline do t, _ = strings.replace_all(t, "\n", " ", context.temp_allocator)
				replace(t, 3)
			} else do handled = false
		case .Z:
			if .Cmd in m {
				if shift do restore(&ed.redo, &ed.undo)
				else do restore(&ed.undo, &ed.redo)
				ed.typed_at = ui.t
			} else do handled = false
		case .Y:
			if .Cmd in m do restore(&ed.redo, &ed.undo)
			else do handled = false
		case .B, .I:
			if .Cmd in m && rich {
				wrap_marks(s, e.key == .B ? "**" : "*")
			} else do handled = false
		case .Up, .Down, .Page_Up, .Page_Down, .None, .Space, .N, .P, .F, .H, .D, .Slash, .Num1, .Num2, .Num3:
			handled = false
		}
		if handled do e.used = true
		s = text_of()
		if f.submitted || f.cancelled do break
	}
}

// field draws an editable text at x, y, w wide, from text, and edits it when
// focused. A press on it focuses it; the caller writes changed text back.
field :: proc(fid: Id, x, y, w: f32, text: string, ds: Doc_Style, opts: Field_Opts = {}) -> Field {
	f := Field{text = text}
	is_focused := focused(fid)
	if is_focused && ed.pending != "" {
		clear(&ed.buf)
		append(&ed.buf, text)
		ed.caret = len(ed.buf)
		if ed.place_at >= 0 do ed.caret = min(ed.place_at, len(ed.buf))
		ed.place_at = -1
		ed.anchor = ed.select_all ? 0 : ed.caret
		ed.pending = ""
		ed.want_x = -1
		clear(&ed.undo)
		clear(&ed.redo)
		ed.typed_at = ui.t
	}

	rich := ds.rich
	if is_focused {
		ed.seen = true
		if ed.link.field == fid do link_keys()
		edit_keys(&f, opts, rich)
		f.text = text_of()
		f.changed = f.text != text
	}

	// The input method's composition shows at the caret, underlined.
	shown := f.text
	ime_at, ime_len := -1, 0
	if is_focused && plat.ime != "" {
		lo, hi := sel()
		shown = strings.concatenate({f.text[:lo], plat.ime, f.text[hi:]}, context.temp_allocator)
		ime_at, ime_len = lo, len(plat.ime)
	}

	reveal := [2]int{-1, -1}
	if is_focused do reveal = {min(ed.caret, ed.anchor), max(ed.caret, ed.anchor)}
	d := layout(shown, ds, ds.wrap ? w : 1e9, reveal)
	h := max(d.height, opts.min_h)
	f.height = h
	if is_focused && ed.place_x >= 0 && len(d.lines) > 0 {
		ed.caret = hit_line(&d, ed.place_last ? len(d.lines) - 1 : 0, ed.place_x - x)
		ed.anchor = ed.caret
		ed.want_x = ed.place_x - x
		ed.place_x = -1
	}

	r := Rect{x, y, w, h}
	if is_focused do ed.rect = r

	// One-line fields scroll sideways to keep the caret in view.
	ox: f32 = 0
	if !ds.wrap && is_focused {
		cx, _ := caret_at(&d, ed.caret)
		if cx - ed.scroll_x > w - 2 do ed.scroll_x = cx - w + 2
		if cx - ed.scroll_x < 0 do ed.scroll_x = cx
		ed.scroll_x = clamp(ed.scroll_x, 0, max(d.widest - w + 2, 0))
		ox = -ed.scroll_x
	}

	// Mouse: click to place, drag to select, double for words, triple for
	// paragraphs, shift-click to extend.
	h_on := hover(fid, r)
	on_link := false
	if h_on {
		lt, ok := link_at(&d, plat.mouse - {x + ox, y})
		on_link = ok && (!is_focused || .Cmd in plat.mods)
		ui.cursor = on_link ? .Pointer : .Text
		if on_link && plat.pressed {
			f.link = lt
			ed.claimed = true
		}
	}
	if h_on && plat.pressed && !opts.no_click && !on_link {
		ed.claimed = true
		if !is_focused {
			focus(fid, text)
			is_focused = true
			ed.seen = true
			ed.rect = r
			f.text = text
			d = layout(text, ds, ds.wrap ? w : 1e9, {-1, -1})
		}
		ui.active = fid
		at := hit(&d, plat.mouse - {x + ox, y})
		s := text_of()
		ed.grain = clamp(plat.clicks - 1, 0, 2)
		switch ed.grain {
		case 0:
			if .Shift in plat.mods {
				ed.caret = at
			} else {
				ed.caret, ed.anchor = at, at
			}
			ed.grain_lo, ed.grain_hi = ed.anchor, ed.anchor
		case 1:
			ed.grain_lo, ed.grain_hi = word_range(s, at)
			ed.anchor, ed.caret = ed.grain_lo, ed.grain_hi
		case 2:
			ed.grain_lo, ed.grain_hi = para_range(s, at)
			ed.anchor, ed.caret = ed.grain_lo, ed.grain_hi
		}
		ed.drag = true
		ed.want_x = -1
		ed.typed_at = ui.t
	}
	if is_focused && ed.drag && plat.down && ui.active == fid {
		at := hit(&d, plat.mouse - {x + ox, y})
		s := text_of()
		lo, hi := at, at
		if ed.grain == 1 do lo, hi = word_range(s, at)
		if ed.grain == 2 do lo, hi = para_range(s, at)
		if at < ed.grain_lo {
			ed.anchor, ed.caret = ed.grain_hi, lo
		} else {
			ed.anchor, ed.caret = ed.grain_lo, max(hi, ed.grain_hi)
		}
		ui.cursor = .Text
	}
	if !plat.down do ed.drag = false

	if is_focused {
		// Keys that need the layout: up and down by visual line, Cmd-arrows
		// to the line's ends.
		_, cl := caret_at(&d, ed.caret)
		for &e in plat.events {
			if e.used || e.kind != .Key do continue
			m := e.mods & {.Shift, .Cmd, .Alt, .Ctrl}
			shift := .Shift in m
			#partial switch e.key {
			case .Up, .Down:
				if .Cmd in m {
					move(e.key == .Up ? 0 : len(ed.buf), shift)
					e.used = true
					continue
				}
				if cl < 0 do continue
				target := cl + (e.key == .Up ? -1 : 1)
				if target < 0 || target >= len(d.lines) {
					if e.key == .Up do f.up = true
					else do f.down = true
					// A doc of its own has nowhere else to go: the caret goes to its start or end.
					if opts.multiline {
						move(e.key == .Up ? 0 : len(ed.buf), shift)
						e.used = true
					}
					continue
				}
				if ed.want_x < 0 do ed.want_x, _ = caret_at(&d, ed.caret)
				move(hit_line(&d, target, ed.want_x), shift)
				_, cl = caret_at(&d, ed.caret)
				e.used = true
			case .Left, .Right:
				if .Cmd not_in m || cl < 0 do continue
				lo, hi := line_span(&d, cl)
				move(e.key == .Left ? lo : hi, shift)
				e.used = true
			}
		}
	}

	if is_focused do clip_push({x - 2, y - 4, w + 6, h + 8})
	defer if is_focused do clip_pop()

	// Selection under the text.
	if is_focused {
		lo, hi := sel()
		if lo < hi do draw_selection(&d, x + ox, y, lo, hi)
	}

	if len(shown) == 0 && opts.placeholder != "" {
		pst := ds.base
		pst.color = opts.place_color.a > 0 ? opts.place_color : with_alpha(ds.base.color, 0.4)
		pd := layout(opts.placeholder, Doc_Style{base = pst, lh = ds.lh, wrap = ds.wrap}, w)
		doc_draw(&pd, x, y)
		f.height = max(f.height, pd.height)
	} else {
		doc_draw(&d, x + ox, y)
	}

	if ime_at >= 0 {
		x0, l0 := caret_at(&d, ime_at)
		x1, _ := caret_at(&d, ime_at + ime_len)
		if l0 >= 0 {
			ln := d.lines[l0]
			fill({x + ox + x0, snap(y + ln.base + 2), x1 - x0, 1}, ds.base.color)
		}
	}

	if is_focused {
		cx, cl := caret_at(&d, ime_at >= 0 ? ime_at + plat.ime_caret : ed.caret)
		if cl >= 0 {
			ln := d.lines[cl]
			f.caret_y = ln.y
			ed.caret_box = {x + ox + cx, y + ln.y, 2, ln.h}
			if ed.typed_at == ui.t && !ed.drag && !plat.pressed && len(ui.scroll_stack) > 0 do ed.follow = ui.scroll_stack[len(ui.scroll_stack) - 1]
			set_text_area({x + ox + cx, y + ln.y, 2, ln.h}, x + ox + cx)
			lo, hi := sel()
			// Solid while typing, then blinking: half a second on, half off.
			since := ui.t - ed.typed_at
			on := lo == hi && (since < 0.5 || math.mod(since - 0.5, 1.0) < 0.5)
			if lo == hi do wake_in(since < 0.5 ? 0.5 - since + 0.001 : 0.5 - math.mod(since - 0.5, 0.5) + 0.001)
			if on && !script_running() || (lo == hi && script_running()) {
				size := ds.base.size
				if d.lines[cl].para < len(d.paras) && d.paras[d.lines[cl].para].kind == .Heading do size = ds.heading.size
				top := y + ln.base - size * 0.92
				cc := opts.caret_color.a > 0 ? opts.caret_color : ds.base.color
				fill({snap(x + ox + cx), snap(top), 1.5, snap(size * 1.18)}, cc)
			}
		}
	}

	if is_focused && rich do link_query(fid)
	f.focused = is_focused
	f.doc = d
	if f.cancelled do blur()
	return f
}

// Typing [[ in a rich field offers the notes and tasks it could link to,
// narrowed as the title is typed; Enter or Tab puts the pick in, closed.

Link_Suggest :: struct {
	field: Id, // the field it's open on, 0 for none
	from:  int, // where the title starts, just after [[
	items: [dynamic]Note_Id,
	at:    int,
	query: string,
}

@(private = "file")
link_query :: proc(fid: Id) {
	s := text_of()
	lo, hi := sel()
	ed.link.field = 0
	if lo != hi do return
	pl, _ := para_range(s, lo)
	open := strings.last_index(s[pl:lo], "[[")
	if open < 0 do return
	from := pl + open + 2
	q := s[from:lo]
	if strings.contains(q, "]]") || len(q) > 60 do return
	if q != ed.link.query || ed.link.from != from {
		ed.link.at = 0
		delete(ed.link.query)
		ed.link.query = strings.clone(q)
	}
	ed.link.from = from
	clear(&ed.link.items)
	link_matches(q, &ed.link.items, 7)
	if len(ed.link.items) == 0 do return
	ed.link.at = clamp(ed.link.at, 0, len(ed.link.items) - 1)
	ed.link.field = fid
}

@(private = "file")
link_keys :: proc() {
	n := len(ed.link.items)
	if n == 0 do return
	for &e in plat.events {
		if e.used || e.kind != .Key do continue
		m := e.mods & {.Shift, .Cmd, .Alt, .Ctrl}
		#partial switch e.key {
		case .Down:
			if m != {} && m != {.Ctrl} do continue
			ed.link.at = (ed.link.at + 1) % n
		case .Up:
			if m != {} && m != {.Ctrl} do continue
			ed.link.at = (ed.link.at + n - 1) % n
		case .N, .P:
			if m != {.Ctrl} do continue
			ed.link.at = (ed.link.at + (e.key == .N ? 1 : n - 1)) % n
		case .Enter, .Tab:
			if m != {} do continue
			link_pick(ed.link.items[ed.link.at])
		case .Escape:
			ed.link.field = 0
		case:
			continue
		}
		e.used = true
		if ed.link.field == 0 do return
	}
}

@(private = "file")
link_pick :: proc(nid: Note_Id) {
	s := text_of()
	end := ed.caret
	close := strings.has_prefix(s[end:], "]]")
	title := note(nid).title
	ed.anchor = ed.link.from
	ed.caret = end
	replace(close ? title : strings.concatenate({title, "]]"}, context.temp_allocator), 3)
	if close do ed.caret += 2
	ed.anchor = ed.caret
	ed.link.field = 0
}

// link_matches finds what a link could point to: notes and boards, then
// open tasks, then done ones; titles that start with q first.
link_matches :: proc(q: string, out: ^[dynamic]Note_Id, limit: int) {
	ql := strings.to_lower(q, context.temp_allocator)
	pass :: proc(ql: string, out: ^[dynamic]Note_Id, limit: int, prefix: bool) {
		for want in 0 ..< 3 {
			for &n, i in db.notes {
				if len(out) >= limit do return
				if i == 0 || n.deleted || n.title == "" || n.kind == .List do continue
				group := n.kind == .Task ? (n.done ? 2 : 1) : 0
				if group != want do continue
				tl := strings.to_lower(n.title, context.temp_allocator)
				hit := prefix ? strings.has_prefix(tl, ql) : (strings.contains(tl, ql) && !strings.has_prefix(tl, ql))
				if hit do append(out, Note_Id(i))
			}
		}
	}
	pass(ql, out, limit, true)
	pass(ql, out, limit, false)
}

// link_suggest_draw draws the open suggestions under the caret, over
// everything; it's called once the frame's screens are drawn.
link_suggest_draw :: proc() {
	if ed.link.field == 0 || !focused(ed.link.field) do return
	@(static) last_mouse: Vec2
	moved := plat.mouse != last_mouse
	last_mouse = plat.mouse
	w: f32 = 340
	rows := len(ed.link.items)
	h := 12 + f32(rows) * 32
	x := min(ed.caret_box.x - 12, plat.w - w - 12)
	y := ed.caret_box.y + ed.caret_box.height + 6
	if y + h > plat.h - 8 do y = ed.caret_box.y - 6 - h
	r := Rect{x, y, w, h}
	if contains(r, plat.mouse) && plat.pressed do ed.claimed = true
	shadow(r, 10, {0, 12}, 32, 0, {0, 0, 0, 110})
	rrect(r, 10, CARD)
	stroke(r, 10, 1, LINE)
	for nid, i in ed.link.items {
		n := note(nid)
		row := Rect{r.x + 6, r.y + 6 + f32(i) * 32, w - 12, 32}
		rid := id("link-sugg", int(nid))
		if clicked(rid, row) {
			link_pick(nid)
			return
		}
		if ui.hot == rid && moved do ed.link.at = i
		if i == ed.link.at do rrect(row, 6, MENU_HOVER)
		cy := row.y + 16
		switch n.kind {
		case .Task:
			checkbox(0, row.x + 10, cy, n.done, .Search)
		case .Board:
			draw_icon(.Board, row.x + 9, cy - 7.5, 15, 15, MUTED)
		case .Page, .List:
			draw_icon(.Note, row.x + 9, cy - 7.5, 15, 15, MUTED)
		}
		loc := ""
		if n.kind == .Task {
			if _, l := board_of(nid); l != 0 do loc = note(l).title
		} else if n.parent != 0 {
			loc = note(n.parent).title
		}
		wst := style(.Regular, 12, FAINT)
		ww := loc == "" ? 0 : measure(loc, wst)
		tst := style(.Regular, 13.5, TEXT)
		mid_text(row.x + 32, cy, fit(n.title, tst, row.width - 32 - ww - 22), tst)
		if loc != "" do mid_text(row.x + row.width - 10 - ww, cy, fit(loc, wst, 120), wst)
	}
}

draw_selection :: proc(d: ^Doc, x, y: f32, lo, hi: int) {
	for l, li in d.lines {
		a, b := line_span(d, li)
		if b < lo || a > hi do continue
		s := max(a, lo)
		e := min(b, hi)
		x0, _ := caret_at(d, s)
		x1, _ := caret_at(d, e)
		// A selection running past the line's end shows a little of the break.
		if hi > b && li + 1 < len(d.lines) do x1 += 5
		if x1 <= x0 do continue
		fill({x + x0, y + l.y, x1 - x0, l.h}, SELECTION)
	}
}

// wrap_marks puts mark around the selection, or takes it off when it's already
// there; with nothing selected the caret lands between the two.
@(private = "file")
wrap_marks :: proc(s, mark: string) {
	lo, hi := sel()
	n := len(mark)
	if lo >= n && hi + n <= len(s) && s[lo - n:lo] == mark && s[hi:hi + n] == mark && (n == 2 || !(lo >= 2 && s[lo - 2] == '*')) {
		t := strings.clone(s[lo:hi], context.temp_allocator)
		ed.anchor, ed.caret = lo - n, hi + n
		replace(t, 3)
		ed.anchor, ed.caret = lo - n, hi - n
		return
	}
	t := strings.concatenate({mark, s[lo:hi], mark}, context.temp_allocator)
	replace(t, 3)
	ed.anchor, ed.caret = lo + n, hi + n
}

// edit_set replaces the focused field's text, for a caller that consumed it,
// as the composer does on Enter.
edit_set :: proc(fid: Id, text: string) {
	if !focused(fid) do return
	clear(&ed.buf)
	append(&ed.buf, text)
	ed.caret = len(ed.buf)
	ed.anchor = ed.caret
	ed.want_x = -1
	clear(&ed.undo)
	clear(&ed.redo)
}
