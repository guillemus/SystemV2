package systemv2

import "core:strings"
import "libs:dui"

// Text editing. Every editable text is a borderless dui text area that
// looks like the text around it; the caller draws any box around it and
// writes the changed text back.

Ed_Look :: struct {
	size:        f32,
	color:       Color,
	w:           W,
	lh:          f32,
	placeholder: string,
	multiline:   bool, // Enter makes a new line; ⌘Enter submits
	rows:        int, // lines of room it has before any more are typed
	width:       dui.Size,
}

Ed :: struct {
	id:        Id,
	text:      string,
	changed:   bool,
	submitted: bool, // Enter, or ⌘Enter on a multiline field
	cancelled: bool, // Escape
	focused:   bool,
	rect:      Rect,
}

@(private = "file")
Field_Buf :: struct {
	b:     strings.Builder,
	frame: u64,
}

@(private = "file")
Hook :: struct {
	look: Ed_Look,
	out:  ^Ed,
}

@(private = "file")
Editing :: struct {
	bufs:    map[Id]Field_Buf,
	want:    Id, // a field to focus as it's drawn
	want_lo: int,
	want_hi: int, // -1 for the end
	want_n:  int,
	hook:    Hook,
}

@(private = "file")
eds: Editing

// focus_field focuses fid as it's next drawn, with the caret at the end,
// or with everything selected.
focus_field :: proc(fid: Id, all := false) {
	eds.want = fid
	eds.want_lo, eds.want_hi = -1, -1
	if all do eds.want_lo = 0
	eds.want_n = 0
}

blur_field :: proc() {
	eds.want = 0
	dui.blur(ui)
}

focused :: proc(fid: Id) -> bool {
	return fid != 0 && (ui.focus == fid || eds.want == fid)
}

// editing_id is the field being edited, or about to be. A focused field
// that's no longer drawn, as in a popover that closed, doesn't count.
editing_id :: proc() -> Id {
	if eds.want != 0 do return eds.want
	if fb, ok := eds.bufs[ui.focus]; ok && fb.frame + 1 >= ui.frame do return ui.focus
	return 0
}

// edit_set replaces a field's text, for a caller that took it, as a
// composer does on Enter.
edit_set :: proc(fid: Id, text: string) {
	fb, ok := &eds.bufs[fid]
	if !ok do return
	strings.builder_reset(&fb.b)
	strings.write_string(&fb.b, text)
	dui.set_field_selection(ui, fid, len(text), len(text))
}

edit_end_frame :: proc() {
	if eds.want != 0 {
		eds.want_n += 1
		if eds.want_n > 4 do eds.want = 0
	}
	if ui.frame % 120 != 0 do return
	stale := make([dynamic]Id, context.temp_allocator)
	for k, fb in eds.bufs do if fb.frame + 120 < ui.frame && k != ui.focus do append(&stale, k)
	for k in stale {
		fb := eds.bufs[k]
		strings.builder_destroy(&fb.b)
		delete_key(&eds.bufs, k)
	}
}

edit_field :: proc(fid: Id, text: string, look: Ed_Look, loc := #caller_location) -> Ed {
	r := Ed {
		id   = fid,
		text = text,
	}
	look := look
	if look.lh == 0 do look.lh = 1.3
	if look.width == {} do look.width = dui.grow()

	fb, ok := &eds.bufs[fid]
	if !ok {
		eds.bufs[fid] = {}
		fb = &eds.bufs[fid]
		strings.builder_init(&fb.b)
	}
	fb.frame = ui.frame
	if (ui.focus != fid || eds.want == fid) && strings.to_string(fb.b) != text {
		strings.builder_reset(&fb.b)
		strings.write_string(&fb.b, text)
	}

	st := ui.styles.field
	st.height = 0
	st.padding = {}
	st.radius = 0
	st.border_width = 0
	st.fill, st.border, st.hover_fill, st.hover_border, st.focus_fill, st.focus_border, st.ring =
		{}, {}, {}, {}, {}, {}, {}
	st.ring_spread = 0
	st.text = ts(look.size, look.color, look.w, look.lh)
	st.placeholder = MUTED
	st.caret = FG
	st.selection_pad = 0

	eds.hook = {look, &r}
	res := dui.text_area(
		ui,
		&fb.b,
		{
			id = fid,
			rows = max(look.rows, 1),
			max_rows = 1 << 20,
			borderless = true,
			style = &st,
			placeholder = look.placeholder,
			width = look.width,
			key_hook = ed_hook,
			hook_data = &eds.hook,
			paste_hook = look.multiline ? nil : one_line_paste,
			substitutions = .Off,
		},
		loc,
	)
	eds.hook = {}
	r.rect = res.rect
	r.focused = ui.focus == fid

	if eds.want == fid {
		n := len(fb.b.buf)
		lo := eds.want_lo < 0 ? n : min(eds.want_lo, n)
		hi := eds.want_hi < 0 ? n : min(eds.want_hi, n)
		dui.set_field_selection(ui, fid, lo, hi)
		if r.focused do eds.want = 0
		else do dui.focus(ui, fid)
	}
	r.text = strings.to_string(fb.b)
	r.changed = r.text != text
	return r
}

@(private = "file")
one_line_paste :: proc(data: rawptr, text: string) -> (string, bool) {
	if !strings.contains_any(text, "\r\n") do return "", false
	s, _ := strings.replace_all(text, "\r\n", " ", context.temp_allocator)
	s, _ = strings.replace_all(s, "\n", " ", context.temp_allocator)
	return s, true
}

@(private = "file")
ed_hook :: proc(data: rawptr, k: dui.Key, mods: dui.Mods) -> bool {
	h := (^Hook)(data)
	m := mods & {.Shift, .Cmd, .Alt, .Ctrl}
	#partial switch k {
	case .Enter:
		if m == {.Cmd} || (m == {} && !h.look.multiline) {
			h.out.submitted = true
			return true
		}
	case .Escape:
		if m == {} {
			h.out.cancelled = true
			return true
		}
	}
	return false
}
