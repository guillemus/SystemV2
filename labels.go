package main

import (
	"strings"

	s "github.com/egoist/mygo/style"
	"github.com/egoist/mygo/ui"

	"systemv2/db"
)

// The label picker: tick to add, type to find or make one, the pencil to rename, recolour or
// delete.

var (
	labelsAnchor ui.Element
	labelQuery   = ui.NewSignal("")
)

func openLabels(c CardID, anchor ui.Element) {
	labelsAnchor = anchor
	labelEditing.Set(0)
	labelQuery.Set("")
	labelsOpen.Set(labelsState{card: c})
}

func closeLabels() {
	if labelsOpen.Peek().card == 0 {
		return
	}
	labelsOpen.Set(labelsState{})
	labelEditing.Set(0)
	blur()
}

func labelPicker() {
	panelStyles := s.Of(
		s.Width(260), s.Padding(tight), s.Gap(fused), s.Radius(10), s.Background(popoverBG),
		s.BorderWidth(1), s.BorderColor(borderColor), s.Shadow(popShadow), s.Overflow(s.Scroll),
		s.TextColor(fg), s.LineHeight(1.3),
	)

	ui.DynamicOn(func() CardID { return labelsOpen.Get().card }, func(c CardID) {
		if c == 0 || !labelsAnchor.Valid() {
			return
		}
		ui.AttachTo(labelsAnchor, ui.Placement{Offset: 6}, func(panel ui.Element) {
			panel.Style(panelStyles).Role(ui.RoleDialog).Label("Label picker")
			panel.OnPressOutside(closeLabels)
			labelList(c)
		})
	})
}

func labelList(c CardID) {
	fieldStyles := s.Of(
		s.Width(s.Fill), s.Padding(tight), s.Radius(7), s.Background(cardBG),
		s.BorderWidth(1), s.BorderColor(inputColor), s.FocusWithin(s.BorderColor(fg)),
	)

	b := ui.Untrack(func() BoardID { return boardOf(c) })
	look := fieldLook{size: 13.5, color: fg, placeholder: "Find or create a label"}
	submit := func() {
		q := strings.TrimSpace(labelQuery.Peek())
		if q == "" {
			return
		}
		var found LabelID
		for _, l := range labelsOf(b) {
			if strings.EqualFold(label(l).Name, q) {
				found = l
			}
		}
		if found == 0 {
			found = newLabel(b, q)
		}
		if !hasLabel(c, found) {
			toggleLabel(c, found)
		}
		labelQuery.Set("")
	}
	var query *ui.TextAreaElement

	ui.Box().Style(s.Padding(0, tight, fused)).Children(func() {
		ui.Text("LABELS").Style(font(11, muted), s.FontWeight(s.Semibold))
	})
	ui.Box().Style(fieldStyles).Children(func() {
		query = textField(labelQuery, look, fieldKeys{cancel: closeLabels, submit: submit})
		query.Label("Find or create a label")
		query.AutoFocus()
	})
	ui.Box().Style(s.Height(fused))
	ui.For(func() []LabelID {
		q := strings.TrimSpace(labelQuery.Get())
		var out []LabelID
		for _, l := range labelsOf(b) {
			if q == "" || containsFold(label(l).Name, q) {
				out = append(out, l)
			}
		}
		return out
	}, same[LabelID], func(l LabelID) {
		ui.Show(func() bool { return labelEditing.Get() == l }, func() {
			labelEditor(l, func() {
				labelEditing.Set(0)
				ui.Flush()
				query.Focus()
			})
		}, func() { labelRow(c, l) })
	})
}

func labelRow(c CardID, l LabelID) {
	rowStyles := s.Of(
		s.Width(s.Fill), s.Height(32), s.NoShrink(true), s.Padding(0, fused, 0, tight),
		s.Gap(tight), s.Align(s.Center), s.Radius(6), s.Hover(s.Background(accentBG)), clickable,
	)

	row := ui.Row().Style(rowStyles).
		Role(ui.RoleMenuItem).Label(func() string { return label(l).Name }).
		OnClick(func() { toggleLabel(c, l) })
	row.KeepFocus()
	row.Children(func() {
		checkbox(func() bool { return hasLabel(c, l) }, func() { toggleLabel(c, l) }).KeepFocus()
		ui.Row().Style(s.Grow(1), s.MinWidth(0)).Children(func() {
			ui.DynamicOn(func() Label { return label(l) }, func(x Label) { labelChip(x.Name, x.Tint) })
		})
		iconButton(iconPencil, 24, 14, "Edit label", func() { labelEditing.Set(l) })
	})
}

func labelEditor(l LabelID, done func()) {
	colStyles := s.Of(
		s.Width(s.Fill), s.NoShrink(true), s.Padding(tight), s.Gap(tight),
		s.Radius(7), s.Background(cardBG),
	)
	inputStyles := s.Of(
		s.Width(s.Fill), s.Padding(tight), s.Radius(6), s.BorderWidth(1), s.BorderColor(fg),
	)

	ui.Column().Style(colStyles).Children(func() {
		ui.Box().Style(inputStyles).Children(func() {
			t, value := bound("label-name",
				func() string { return label(l).Name },
				func(v string) { setLabelName(l, v) },
				fieldLook{size: 13.5, color: fg},
				fieldKeys{submit: done, cancel: done})
			t.Label("Label name")
			focusEnd(t, value, false)
		})
		ui.Row().Style(s.Gap(tight), s.Align(s.Center)).Children(func() {
			for tint := db.Gray; tint <= db.Red; tint++ {
				chosen := func() bool { return label(l).Tint == tint }
				swatchStyles := s.Of(
					s.Width(22), s.Height(22), s.Radius(5), s.Background(tints[tint]), clickable, ringable,
					s.When(chosen, s.BorderWidth(2), s.BorderColor(fg)),
				)

				ui.Box().Style(swatchStyles).
					Role(ui.RoleButton).Label("Colour").KeepFocus().
					OnClick(func() { setLabelTint(l, tint) })
			}
			ui.Spacer()
			iconButton(iconTrash, 26, 14, "Delete label", func() {
				labelEditing.Set(0)
				deleteLabel(l)
			})
		})
	})
}
