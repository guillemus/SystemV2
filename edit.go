package main

import (
	"strings"
	"unicode/utf8"

	s "github.com/egoist/mygo/style"
	"github.com/egoist/mygo/ui"
)

// Text editing. Every editable text is a borderless text area that looks like the text around
// it; the caller draws any box around it and writes the changed text back.

type fieldLook struct {
	size        float32
	color       s.Color
	weight      s.Weight
	lh          float32
	placeholder string
	multiline   bool // Enter makes a new line; ⌘Enter submits
	rows        int  // lines of room it has before any more are typed
}

type fieldKeys struct {
	change func()
	submit func()
	cancel func()
	key    func(ui.TextKey) bool // takes the key if it reports so
}

func run1(fn func()) {
	if fn != nil {
		fn()
	}
}

// textField is a wrapping field over value.
func textField(value *ui.Signal[string], look fieldLook, keys fieldKeys) *ui.TextAreaElement {
	lh := look.lh
	if lh == 0 {
		lh = 1.3
	}
	weight := look.weight
	if weight == 0 {
		weight = s.Regular
	}
	fieldStyles := s.Of(
		s.Width(s.Fill), s.MinHeight(0), s.Padding(0), s.BorderWidth(0), s.Radius(0),
		s.Background(invisibleRow), s.FontSize(look.size), s.TextColor(look.color),
		s.FontWeight(weight), s.LineHeight(lh),
	)

	t := ui.TextAreaBase(value).Lines(max(look.rows, 1), 100000).Placeholder(look.placeholder)
	t.OnTextKey(func(k ui.TextKey) bool {
		switch {
		case k.Key == ui.KeyEnter && (k.Mods == ui.Cmd || k.Mods == 0 && !look.multiline):
			run1(keys.submit)
			return true
		case k.Key == ui.KeyEscape && k.Mods == 0:
			run1(keys.cancel)
			return true
		}
		return keys.key != nil && keys.key(k)
	})
	t.OnChange(func() { run1(keys.change) })
	t.OnPaste(func(text string) bool {
		// Files copied in Finder go on the card rather than their names in the field, and so
		// does an image when there is no text.
		if attachPasted(text == "") {
			return true
		}
		if look.multiline || !strings.ContainsAny(text, "\r\n") {
			return false
		}
		start, end := t.TextSelection()
		t.ReplaceText(start, end, strings.NewReplacer("\r\n", " ", "\n", " ", "\r", " ").Replace(text))
		run1(keys.change)
		return true
	})
	t.Style(fieldStyles).FocusRing(false)
	return t
}

// focusEnd focuses a field as it shows, with the caret at the end, or everything selected.
func focusEnd(t *ui.TextAreaElement, value *ui.Signal[string], all bool) {
	n := utf8.RuneCountInString(value.Peek())
	from := n
	if all {
		from = 0
	}
	t.SetTextSelection(from, n)
	t.AutoFocus()
}

// bound is a field that follows a stored text and writes it back as it's typed in. A run of
// typing in it is one undo step.
func bound(run string, get func() string, set func(string), look fieldLook, keys fieldKeys) (*ui.TextAreaElement, *ui.Signal[string]) {
	value := ui.NewSignal(ui.Untrack(get))
	var t *ui.TextAreaElement
	ui.Watch(get, func(v, _ string) {
		// While focused the field has the say: what's stored may be a tidied version.
		if t == nil || !t.Focused() {
			value.Set(v)
		}
	})
	keys.change = func() {
		set(value.Peek())
		commit(run)
	}
	t = textField(value, look, keys)
	t.OnFocusLeave(func() {
		endRun()
		value.Set(ui.Untrack(get))
	})
	return t, value
}

// focusSink takes the focus when a field should let go of it.
var focusSink ui.Element

func makeFocusSink() {
	ui.Box().Style(s.Position(s.Absolute), s.Width(0), s.Height(0)).Focusable().FocusRing(false).Ref(&focusSink)
}

func blur() {
	if typing() && focusSink.Valid() {
		focusSink.Focus(ui.FocusOptions{PreventScroll: true})
	}
	endRun()
}

func typing() bool {
	return app.ctx != nil && app.ctx.FocusTakesText()
}
