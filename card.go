package main

import (
	"fmt"
	"strings"
	"time"

	s "github.com/egoist/mygo/style"
	"github.com/egoist/mygo/ui"

	"systemv2/db"
)

// A card opens as a sheet over its board: cover, title, labels, description, checklist, files
// and comments. Files dropped or pasted anywhere on it are attached.

const (
	sheetWidth  = 720
	headIcon    = 16
	indent      = headIcon + tight // what's under a heading starts where its text does
	coverHeight = 200
)

var commentDraft = ui.NewSignal("")

var sheetMotion = s.Of(ui.Animate(&ui.Transition{
	Animation: ui.Animation{Duration: 120 * time.Millisecond},
	Opacity:   true, Pose: true,
}), s.Enter(s.Opacity(0), s.Y(10)), s.Exit(s.Opacity(0), s.Y(10)))

var scrimMotion = s.Of(ui.Animate(&ui.Transition{
	Animation: ui.Animation{Duration: 120 * time.Millisecond},
	Opacity:   true,
}), s.Enter(s.Opacity(0)), s.Exit(s.Opacity(0)))

func attachFiles(c CardID, paths []string) {
	commit("")
	for _, p := range paths {
		attach(c, p)
	}
	commit("")
}

func cardSheet() {
	ui.DynamicOn(func() CardID { return at.Get().Card }, func(c CardID) {
		if c == 0 {
			return
		}
		ui.Overlay(func() { sheet(c) })
	})
}

func sheet(c CardID) {
	scrimStyles := s.Of(
		s.Position(s.Absolute), s.Top(0), s.Left(0), s.Width(s.Fill), s.Height(s.Fill),
		s.Background(s.RGBA(0, 0, 0, 178.0/255)), s.LineHeight(1.3), s.TextColor(fg), scrimMotion,
	)
	scrollStyles := s.Of(s.Width(s.Fill), s.Height(s.Fill), s.Align(s.Center), s.Padding(section, 0))
	panelStyles := s.Of(
		s.Width(sheetWidth), s.NoShrink(true), s.Radius(14), s.Overflow(s.Clip),
		s.Background(popoverBG), s.BorderWidth(1), s.BorderColor(borderColor),
		s.Shadow(sheetShadow), sheetMotion,
	)

	dropping := ui.NewSignal(false)
	// Not a modal: that would keep focus from the label picker and keys like ⌘K; the scrim
	// already keeps the board out of reach.
	scrim := ui.Box().Style(scrimStyles).
		Label("Close card").OnClick(closeCard).
		OnFileDragOver(dropping.Set).
		OnFileDrop(func(paths []string) { attachFiles(c, paths) })
	scrim.Children(func() {
		ui.ScrollView().Style(scrollStyles).Children(func() {
			panel := ui.Column().Style(panelStyles).
				Role(ui.RoleDialog).Label(func() string { return "Card " + untitled(card(c).Title) })
			// Otherwise a click on a blank spot falls through to the scrim.
			panel.OnClick(func() { blur() })
			panel.Children(func() {
				sheetCover(c)
				ui.Column().Style(s.Width(s.Fill), s.Padding(section), s.Gap(section)).Children(func() {
					ui.Column().Style(s.Width(s.Fill), s.Gap(related)).Children(func() {
						sheetHead(c)
						sheetLabels(c)
					})
					sheetDescription(c)
					sheetChecklist(c)
					sheetFiles(c)
					sheetComments(c)
				})
			})
		})
		ui.Show(dropping, dropOverlay)
	})
}

func dropOverlay() {
	overlayStyles := s.Of(
		s.Position(s.Absolute), s.Top(section), s.Bottom(section), s.Left(0), s.Right(0),
		s.Align(s.Center),
	)
	frameStyles := s.Of(
		s.Width(sheetWidth), s.Grow(1), centered, s.Radius(14), s.Background(s.RGBA(10, 10, 10, 210.0/255)),
		s.BorderWidth(2), s.BorderColor(fg), s.BorderStyle(s.Dashed),
	)
	chipStyles := s.Of(
		s.Padding(tight, related), s.Gap(tight), s.Align(s.Center), s.Radius(8),
		s.Background(popoverBG), s.BorderWidth(1), s.BorderColor(inputColor),
	)

	ui.Box().PassThrough(true).Style(overlayStyles).Children(func() {
		ui.Column().Style(frameStyles).Children(func() {
			ui.Row().Style(chipStyles).Children(func() {
				icon(iconClip, 16)
				ui.Text("Drop to attach").Style(s.FontSize(15), s.FontWeight(s.Medium))
			})
		})
	})
}

func sheetCover(c CardID) {
	coverStyles := s.Of(
		s.Width(s.Fill), s.Height(coverHeight), s.Radius(8),
		s.Background(secondaryBG), s.Overflow(s.Clip), clickable,
	)

	ui.Show(func() bool { return card(c).CoverPath != "" }, func() {
		// Inset, as only all four corners can be rounded.
		ui.Box().Style(s.Width(s.Fill), s.Padding(tight, tight, 0)).Children(func() {
			ui.Box().Style(coverStyles).Role(ui.RoleButton).Label("Preview cover").
				OnClick(func() { openFile(card(c).Cover) }).
				Children(func() {
					ui.Image(func() ui.ImageSource { return bitmap(card(c).CoverPath, 1440) }).Fit(ui.Contain).
						Style(s.Width(s.Fill), s.Height(s.Fill))
				})
		})
	})
}

// ringable keeps room for the keyboard's selection around what has no border of its own.
var ringable = s.Of(s.BorderWidth(1.5), s.BorderColor(s.Transparent))

func sheetHead(c CardID) {
	titleStyles := s.Of(
		s.Grow(1), s.MinWidth(0), s.Padding(2, tight), s.Translate(-tight, 0), s.Radius(6),
		ringable, s.FocusWithin(s.BorderColor(fg)),
	)

	ui.Row().Style(s.Width(s.Fill), s.Gap(related), s.Align(s.Start)).Children(func() {
		box := ui.Box().Style(titleStyles)
		ringed(box, selected(spot{kind: spotTitle, id: int64(c)}))
		box.Children(func() {
			t, value := bound(fmt.Sprintf("title-%d", c),
				func() string { return card(c).Title },
				func(v string) { setCardTitle(c, v) },
				fieldLook{size: 23, color: fg, weight: s.Semibold, lh: 1.25, placeholder: "Untitled"},
				fieldKeys{submit: blur, cancel: blur})
			t.Label("Title")
			focusOn(spot{kind: spotTitle, id: int64(c)}, t, value)
		})
		iconButton(iconLink, 30, 14, "Copy reference", func() { copyCards([]CardID{c}) }).
			Style(s.Background(secondaryBG))
		iconButton(iconX, 30, 14, "Close", closeCard).Style(s.Background(secondaryBG))
	})
}

func sheetLabels(c CardID) {
	rowStyles := s.Of(s.Width(s.Fill), s.Gap(tight), s.Align(s.Center), s.Wrap(true))
	addStyles := s.Of(
		s.Width(24), s.Height(22), centered, s.Radius(5), s.Background(secondaryBG),
		ringable, s.Hover(s.Background(accentBG)), hoverMuted, clickable,
	)

	ui.Row().Style(rowStyles).Children(func() {
		ui.For(func() []Label {
			var out []Label
			for _, l := range cardLabels(c) {
				out = append(out, label(l))
			}
			return out
		}, func(l Label) LabelID { return l.ID }, func(l Label) { labelChip(l.Name, l.Tint) })

		var add ui.Element
		add = ui.Box().Style(addStyles).Role(ui.RoleButton).Label("Labels")
		add.OnClick(func() {
			if labelsOpen.Peek().card == c {
				closeLabels()
			} else {
				openLabels(c, add)
			}
		})
		here := spot{kind: spotLabels, id: int64(c)}
		ringed(add, selected(here))
		activateOn(here, func() { openLabels(c, add) })
		add.Children(func() { icon(iconPlus, 13) })
	})
}

func sectionHead(i *ui.SVG, title string) {
	icon(i, headIcon, s.TextColor(muted))
	ui.Text(title).Style(s.FontSize(14), s.FontWeight(s.Semibold), s.Grow(1))
}

var headRow = s.Of(s.Width(s.Fill), s.Gap(tight), s.Align(s.Center))

func sheetDescription(c CardID) {
	boxStyles := s.Of(
		s.Width(s.Fill), s.Padding(tight, tight, tight, indent), s.Radius(8),
		ringable, s.FocusWithin(s.BorderColor(fg)),
	)

	ui.Column().Style(s.Width(s.Fill), s.Gap(fused)).Children(func() {
		ui.Row().Style(headRow).Children(func() { sectionHead(iconText, "Description") })
		box := ui.Box().Style(boxStyles)
		here := spot{kind: spotDescription, id: int64(c)}
		ringed(box, selected(here))
		box.Children(func() {
			look := fieldLook{
				size: 14, color: fg, lh: 1.55, multiline: true, rows: 3, placeholder: "Add a description",
			}
			t, value := bound(fmt.Sprintf("desc-%d", c),
				func() string { return card(c).Body },
				func(v string) {
					if strings.TrimSpace(v) == "" {
						v = ""
					}
					setCardBody(c, v)
				},
				look,
				fieldKeys{submit: blur, cancel: blur})
			t.Label("Description")
			focusOn(here, t, value)
		})
	})
}

func sheetChecklist(c CardID) {
	order := newReorder(func() []int64 { return itemsOf(c) }, moveItem)
	ui.Column().Style(s.Width(s.Fill), s.Gap(related)).Children(func() {
		ui.Row().Style(headRow).Children(func() { sectionHead(iconChecklist, "Checklist") })
		ui.Show(func() bool { return card(c).Items > 0 }, func() { checklistProgress(c) })
		// Rows reach tight left of the sheet's content, so their padding leaves checkboxes and
		// the plus in the headings' icon column.
		rows := ui.Column().Style(s.Width(sheetWidth-2*section+tight), s.Translate(-tight, 0))
		order.room(rows)
		rows.Children(func() {
			ui.For(order.items, same[int64], func(it int64) { checkItem(it, order) })
			ui.Show(addingItem, func() { addItemComposer(c) }, func() {
				row := addRow("Add an item", startItem)
				row.Style(ringable)
				here := spot{kind: spotAddItem, id: int64(c)}
				ringed(row, selected(here))
			})
		})
	})
}

func checklistProgress(c CardID) {
	const track = sheetWidth - 2*section - indent - 2
	trackStyles := s.Of(
		s.Width(track), s.Height(6), s.Radius(3), s.Background(secondaryBG), s.Overflow(s.Clip),
	)
	fillStyles := s.Of(
		s.Height(6), s.Radius(3), s.Background(fg),
		ui.Animate(&ui.Transition{
			Animation: ui.Animation{Duration: 300 * time.Millisecond, Ease: ui.EaseOut},
			Width:     true,
		}),
		s.Width(func() float32 {
			n := card(c)
			return track * float32(n.Done) / float32(max(n.Items, 1))
		}),
	)

	ui.Row().Style(s.Width(s.Fill), s.Gap(tight), s.Align(s.Center)).Children(func() {
		ui.Box().Style(s.Width(headIcon), s.Align(s.Center)).Children(func() {
			ui.Text(func() string {
				n := card(c)
				if n.Items == 0 {
					return ""
				}
				return fmt.Sprintf("%d%%", n.Done*100/n.Items)
			}).Style(font(11, muted), s.NoWrap(true))
		})
		ui.Row().Style(trackStyles).Children(func() {
			ui.Box().Style(fillStyles)
		})
	})
}

func checkItem(it int64, order *reorder[int64]) {
	editing := func() bool { return itemEditing.Get() == it }
	// As tall as the first line of text, so the checkbox stays next to it.
	checkHeight := func() float32 {
		if editing() {
			return 34
		}
		return 22
	}
	rowStyles := s.Of(
		s.Width(s.Fill), s.Padding(5, 0, 5, tight), s.Gap(tight), s.Align(s.Start), slide,
	)
	checkStyles := s.Of(s.Justify(s.Center), s.Height(checkHeight))
	textStyles := s.Of(
		s.Grow(1), s.MinWidth(0), s.Padding(1, fused), s.Translate(-fused, 0), s.Radius(5),
		ringable, s.Cursor(s.CursorText),
	)

	row := ui.Row().Style(rowStyles).
		OnHover(hovering(spot{kind: spotItemText, id: it}))
	order.item(row, it)
	row.Children(func() {
		ui.Box().Style(checkStyles).Children(func() {
			box := checkbox(func() bool { return item(it).Done }, func() { setItemDone(it, !item(it).Done) })
			ringed(box, selected(spot{kind: spotCheck, id: it}))
		})
		ui.Show(editing, func() { itemEditor(it) }, func() {
			text := ui.Box().Style(textStyles).Role(ui.RoleButton).Label(func() string { return item(it).Text }).
				OnClick(func() { editItem(it) })
			ringed(text, selected(spot{kind: spotItemText, id: it}))
			contextMenu(text, func(m *ui.Menu) {
				m.Item("Copy reference").OnClick(func() { copyReference(itemReference(it)) })
				m.Item("Delete").OnClick(func() { deleteItem(it) })
			})
			text.Children(func() {
				ui.Text(func() string { return item(it).Text }).Style(s.FontSize(13.5))
			})
		})
	})
}

func startItem() {
	itemEditing.Set(0)
	addingItem.Set(true)
}

func editItem(it int64) {
	addingItem.Set(false)
	itemEditing.Set(it)
}

func itemEditor(it int64) {
	original := ui.Untrack(func() string { return item(it).Text }) // what cancelling puts back
	draft := ui.NewSignal(original)
	run := fmt.Sprintf("item-%d", it)
	end := func() {
		if itemEditing.Peek() != it {
			return
		}
		itemEditing.Set(0)
		if item(it).ID != 0 && item(it).Text == "" {
			deleteItem(it)
		}
		blur()
	}
	cancel := func() {
		setItemText(it, original)
		commit(run)
		end()
	}
	change := func() {
		setItemText(it, draft.Peek())
		commit(run)
	}
	box := ui.Box().Style(s.Grow(1), s.MinWidth(0))
	box.OnPressOutside(end)
	box.Children(func() { composer(draft, "Item", "Save", 13.5, end, cancel, change) })
}

func addItemComposer(c CardID) {
	draft := ui.NewSignal("")
	end := func() {
		if addingItem.Peek() {
			addingItem.Set(false)
			blur()
		}
	}
	add := func() {
		text := strings.TrimSpace(draft.Peek())
		if text == "" {
			end()
			return
		}
		draft.Set("")
		addItem(c, text)
	}
	box := ui.Box().Style(s.Width(s.Fill), s.Padding(fused, 0, 0, tight+indent))
	box.OnPressOutside(end)
	box.Children(func() { composer(draft, "New item", "Add", 13.5, add, end, nil) })
	box.ScrollIntoView(ui.ScrollIntoViewOptions{})
}

func showAttachPanel() {
	c := at.Peek().Card
	chooseFiles(func(paths []string) { attachFiles(c, paths) })
}

func sheetFiles(c CardID) {
	ui.Column().Style(s.Width(s.Fill), s.Gap(related)).Children(func() {
		ui.Row().Style(headRow).Children(func() {
			sectionHead(iconClip, "Attachments")
			add := button("Add", iconPlus, false, showAttachPanel)
			add.Style(ringable)
			ringed(add, selected(spot{kind: spotAttach, id: int64(c)}))
		})
		ui.Show(func() bool { return card(c).Files > 0 }, func() {
			ui.Column().Style(s.Width(s.Fill), s.PaddingLeft(indent-tight)).Children(func() {
				ui.For(func() []int64 { return filesOf(c) }, same[int64], func(f int64) { fileRow(c, f) })
			})
		})
	})
}

func openFile(i int64) {
	f := file(i)
	if f.Kind == db.Image || f.Kind == db.Video {
		blur()
		viewing.Set(i)
		return
	}
	run("open", f.Path)
}

func revealFile(i int64) { run("open", "-R", file(i).Path) }

func toggleCover(c CardID, i int64) {
	if card(c).Cover == i {
		i = 0
	}
	setCardCover(c, i)
}

func fileRow(c CardID, i int64) {
	rowStyles := s.Of(
		s.Width(s.Fill), s.Padding(tight), s.Gap(related), s.Align(s.Center), s.Radius(8),
		ringable, s.Hover(s.Background(secondaryBG.Alpha(0.6))), clickable,
	)

	here := spot{kind: spotFile, id: i}
	row := ui.Row().Style(rowStyles).
		Role(ui.RoleButton).Label(func() string { return file(i).Name }).OnHover(hovering(here)).
		OnClick(func() {
			if fileRenaming.Peek() != i {
				openFile(i)
			}
		})
	ringed(row, selected(here))
	row.Children(func() {
		thumb(i, 88, 60)
		ui.Column().Style(s.Grow(1), s.MinWidth(0), s.Gap(fused)).Children(func() {
			ui.Show(func() bool { return fileRenaming.Get() == i }, func() { fileNameField(i) }, func() {
				ui.Text(func() string { return file(i).Name }).
					Style(s.FontSize(13.5), s.FontWeight(s.Medium), s.SingleLine(true))
			})
			ui.Text(func() string {
				if file(i).Kind == db.Image {
					measure(i)
				}
				meta := fileMeta(i)
				if card(c).Cover == i {
					meta += " · Cover"
				}
				return meta
			}).Style(font(12, muted), s.SingleLine(true))
		})
		iconButton(iconDots, 28, 14, "File menu", nil).PopoverMenuButton(func(m *ui.Menu) {
			menuStyle(m)
			m.Item("Reveal in Finder").OnClick(func() { revealFile(i) })
			m.Item("Rename").OnClick(func() { fileRenaming.Set(i) })
			if file(i).Kind == db.Image {
				name := "Make cover"
				if card(c).Cover == i {
					name = "Remove cover"
				}
				m.Item(name).OnClick(func() { toggleCover(c, i) })
			}
			m.Separator()
			m.Item("Remove").OnClick(func() { deleteFile(i) })
		}, ui.PopoverMenuButtonOptions{Placement: ui.Placement{Align: s.End}})
	})
}

func fileNameField(i int64) {
	end := func() {
		if fileRenaming.Peek() != i {
			return
		}
		fileRenaming.Set(0)
		if file(i).ID != 0 && file(i).Name == "" {
			setFileName(i, "Untitled")
		}
		blur()
	}
	box := ui.Box().Style(s.Width(s.Fill))
	box.OnPressOutside(end)
	box.Children(func() {
		t, value := bound(fmt.Sprintf("file-%d", i),
			func() string { return file(i).Name },
			func(v string) { setFileName(i, v) },
			fieldLook{size: 13.5, color: fg, weight: s.Medium},
			fieldKeys{submit: end, cancel: end})
		t.Label("File name")
		focusEnd(t, value, true)
	})
}

// thumb is a file's picture: the image itself, a video's first frame with a play mark, or the
// icon of its kind.
func thumb(i int64, w, h float32) {
	boxStyles := s.Of(
		s.Width(w), s.Height(h), s.NoShrink(true), centered, s.Radius(6),
		s.Background(secondaryBG), s.BorderWidth(1), s.BorderColor(borderColor), s.Overflow(s.Clip),
	)
	fill := s.Of(s.Position(s.Absolute), s.Top(0), s.Left(0), s.Width(s.Fill), s.Height(s.Fill))
	playStyles := s.Of(
		s.Width(24), s.Height(24), s.Radius(12), centered,
		s.Background(s.RGBA(0, 0, 0, 140.0/255)), s.TextColor(white),
	)

	ui.Box().Style(boxStyles).Children(func() {
		kind := ui.Untrack(func() db.FileKind { return file(i).Kind })
		switch kind {
		case db.Image:
			ui.Image(func() ui.ImageSource { return bitmap(file(i).Path, 176) }).Fit(ui.Cover).Style(fill)
		case db.Video:
			ui.Image(func() ui.ImageSource { return bitmap(videoThumb(i), 640) }).Fit(ui.Cover).Style(fill)
			ui.Box().Style(playStyles).Children(func() { icon(iconPlay, 12) })
		default:
			icon(fileIcon(kind), 14, s.TextColor(muted))
		}
	})
}

func sheetComments(c CardID) {
	boxStyles := s.Of(
		s.Width(s.Fill), s.Padding(tight, related), s.Radius(8), s.Background(cardBG),
		s.BorderWidth(1), s.BorderColor(inputColor), s.FocusWithin(s.BorderColor(fg)),
	)

	submit := func() {
		if text := strings.TrimSpace(commentDraft.Peek()); text != "" {
			commentDraft.Set("")
			addComment(c, text)
		}
	}
	look := fieldLook{size: 13.5, color: fg, lh: 1.45, placeholder: "Write a comment…"}
	keys := fieldKeys{submit: submit, cancel: blur}

	ui.Column().Style(s.Width(s.Fill), s.Gap(related)).Children(func() {
		ui.Row().Style(headRow).Children(func() { sectionHead(iconComment, "Comments") })
		ui.Column().Style(s.Width(s.Fill), s.PaddingLeft(indent), s.Gap(related)).Children(func() {
			box := ui.Box().Style(boxStyles)
			here := spot{kind: spotCommentBox, id: int64(c)}
			ringed(box, selected(here))
			box.Children(func() {
				t := textField(commentDraft, look, keys)
				t.Label("Comment")
				focusOn(here, t, commentDraft)
			})
			ui.For(func() []int64 {
				var out []int64
				for _, e := range eventsOf(c) {
					if event(e).Kind == db.Comment {
						out = append(out, e)
					}
				}
				return out
			}, same[int64], commentView)
		})
	})
}

var arriving = s.Of(ui.Animate(&ui.Transition{
	Animation: ui.Animation{Duration: 180 * time.Millisecond, Ease: ui.EaseOut},
	Opacity:   true, Position: true,
}), s.Enter(s.Opacity(0)))

func commentView(e int64) {
	bubbleStyles := s.Of(
		s.Width(s.Fill), s.Padding(tight, related), s.Radius(8), s.Background(secondaryBG),
		s.BorderWidth(1), s.BorderColor(borderColor), s.Cursor(s.CursorText),
		s.FocusWithin(s.BorderColor(fg)),
	)

	editing := func() bool { return commentEditing.Get() == e }
	here := spot{kind: spotComment, id: e}
	ui.Column().Style(s.Width(s.Fill), s.Gap(fused), arriving).OnHover(hovering(here)).Children(func() {
		ui.Text(func() string { return ago(event(e).At) }).Style(font(12, muted))
		bubble := ui.Box().Style(bubbleStyles).
			Role(ui.RoleButton).Label(func() string { return event(e).Text })
		bubble.OnClick(func() {
			if commentEditing.Peek() != e {
				commentEditing.Set(e)
			}
		})
		ringed(bubble, selected(here))
		contextMenu(bubble, func(m *ui.Menu) {
			m.Item("Copy reference").OnClick(func() { copyReference(commentReference(e)) })
			m.Item("Delete").OnClick(func() { deleteEvent(e) })
		})
		bubble.Children(func() {
			ui.Show(editing, func() { commentEditor(e) }, func() {
				ui.Text(func() string { return event(e).Text }).Style(s.FontSize(13.5), s.LineHeight(1.45))
			})
		})
	})
}

func commentEditor(e int64) {
	end := func() {
		if commentEditing.Peek() != e {
			return
		}
		commentEditing.Set(0)
		if event(e).ID != 0 && strings.TrimSpace(event(e).Text) == "" {
			deleteEvent(e)
		}
		blur()
	}
	box := ui.Box().Style(s.Width(s.Fill))
	box.OnPressOutside(end)
	box.Children(func() {
		t, value := bound(fmt.Sprintf("comment-%d", e),
			func() string { return event(e).Text },
			func(v string) { setEventText(e, v) },
			fieldLook{size: 13.5, color: fg, lh: 1.45},
			fieldKeys{submit: end, cancel: end})
		t.Label("Edit comment")
		focusEnd(t, value, false)
	})
}
