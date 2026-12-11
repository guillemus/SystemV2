package main

import (
	"fmt"
	"slices"
	"strings"
	"time"

	s "github.com/egoist/mygo/style"
	"github.com/egoist/mygo/ui"

	"systemv2/db"
)

// A board: its lists of cards side by side, nothing else on screen. Cards drag between lists,
// lists drag by their header, and a card opens over the board when clicked. Click between two
// cards to add one there.

const listWidth = 280

type cardDrag struct{ card CardID }

type cardDragState struct {
	card   CardID // being dragged, 0 for none
	list   ListID // where it lands if let go now
	index  int
	height float32
}

var (
	draggingCard = ui.NewSignal(cardDragState{})
	cardElements = map[CardID]ui.Element{} // to find where a dragged card lands
	listElements = map[ListID]ui.Element{}
	revealList   ListID // a new list scrolls into view
	openings     int
)

// Whether card c is being dragged, alone or as part of the selection.
func draggedAlong(c, dragged CardID) bool {
	return c == dragged || picked(dragged) && picked(c)
}

type listEntry struct {
	list     ListID
	composer int
}

func boardScreen(b BoardID) {
	areaStyles := s.Of(
		s.Grow(1), s.MinHeight(0), s.Width(s.Fill), s.Overflow(s.ScrollX),
		s.Padding(related, inset, inset), s.Gap(related), s.Align(s.Stretch),
	)

	topBar(Place{Screen: db.ScreenBoard, Board: b})
	order := newReorder(func() []ListID { return listsOf(b) }, moveList)
	size := ui.Current().Size()
	maxHeight := func() float32 { return size.Get().Height - topHeight - related - inset }

	area := ui.Row().Style(areaStyles).Label("Board")
	order.room(area)
	area.OnPointer(func(e ui.PointerEvent) {
		if e.Kind == ui.PointerPress && e.Button == 0 && e.Clicks == 2 {
			startList(listsBefore(b, e.Window.X))
		}
	})
	area.Children(func() {
		ui.For(func() []listEntry {
			var out []listEntry
			composer := listComposer.Get()
			lists := order.items()
			for i, l := range lists {
				if composer.open && i == composer.index {
					out = append(out, listEntry{composer: composer.opened})
				}
				out = append(out, listEntry{list: l})
			}
			if composer.open && composer.index >= len(lists) {
				out = append(out, listEntry{composer: composer.opened})
			}
			return out
		}, same[listEntry], func(e listEntry) {
			if e.list == 0 {
				listComposerView(b)
			} else {
				listColumn(e.list, order, maxHeight)
			}
		})
		ui.Show(func() bool { return !listComposer.Get().open }, func() { addListButton(b) })
	})
}

func listsBefore(b BoardID, x float32) (n int) {
	for _, l := range ui.Untrack(func() []ListID { return listsOf(b) }) {
		if el, ok := listElements[l]; ok && el.Valid() {
			if r := el.Bounds(); x > r.X+r.W/2 {
				n++
			}
		}
	}
	return
}

// dropIndex is where a card let go at height y would go in l: before the first card whose middle
// is below.
func dropIndex(l ListID, dragged CardID, y float32) int {
	target, k := 0, 0
	for _, c := range ui.Untrack(func() []CardID { return cardsOf(l) }) {
		if draggedAlong(c, dragged) {
			continue
		}
		if el, ok := cardElements[c]; ok && el.Valid() {
			if r := el.Bounds(); y > r.Y+r.H/2 {
				target = k + 1
			}
		}
		k++
	}
	return target
}

func listColumn(l ListID, order *reorder[ListID], maxHeight func() float32) {
	slotStyles := s.Of(s.Width(listWidth), s.NoShrink(true), s.Align(s.Stretch), slide)
	colStyles := s.Of(
		s.MaxHeight(maxHeight), s.Padding(tight, tight, 0), s.Overflow(s.Clip),
		s.Radius(12), s.Background(mutedBG), s.BorderWidth(1), s.BorderColor(borderColor),
	)
	targeted := func() bool {
		d := draggingCard.Get()
		return d.card != 0 && d.list == l || pickMovingList(l)
	}
	targetStyles := s.When(targeted, s.BorderWidth(1.5), s.BorderColor(fg))

	// As high as the board, so a card dragged below a short list still lands in it.
	slot := ui.Column().Style(slotStyles)
	slot.OnDragMove(func(v cardDrag, p ui.Point) {
		d := draggingCard.Peek()
		d.list, d.index = l, dropIndex(l, v.card, p.Y)
		draggingCard.Set(d)
	})
	slot.OnDrop(func(v cardDrag, p ui.Point) { dropCard(v.card, l, dropIndex(l, v.card, p.Y)) })
	slot.Children(func() {
		col := ui.Column().Style(colStyles, targetStyles).
			Label(func() string { return "List " + untitled(list(l).Title) }).
			OnHover(hovering(spot{kind: spotList, id: int64(l)}))
		ringed(col, selected(spot{kind: spotList, id: int64(l)}))
		order.item(col, l)
		col.Ref(&col)
		listElements[l] = col
		col.OnPointer(func(e ui.PointerEvent) {
			// The header's title, renamed by a double click. It takes no press of its own, which
			// would stop the list dragging by it.
			if e.Kind == ui.PointerPress && e.Button == 0 && e.Clicks == 2 && e.Y <= tight+30 && e.X < listWidth-tight-26 {
				listRenaming.Set(l)
			}
		})
		col.Children(func() {
			listHead(l)
			listCards(l, maxHeight)
			ui.Show(func() bool { return cardComposer.Get().list != l }, func() {
				ui.Column().Style(s.PaddingBottom(tight), s.NoShrink(true)).Children(func() {
					row := addRow("Add a card", func() { startCard(l, -1) })
					ringed(row, selected(spot{kind: spotAddCard, id: int64(l)}))
				})
			})
		})
		if revealList == l {
			revealList = 0
			col.ScrollIntoView(ui.ScrollIntoViewOptions{})
		}
	})
}

func listHead(l ListID) {
	headStyles := s.Of(
		s.Height(30), s.NoShrink(true), s.Padding(0, 0, 0, tight),
		s.Gap(tight), s.Align(s.Center), s.Cursor(s.CursorGrab),
	)
	renameStyles := s.Of(
		s.Grow(1), s.MinWidth(0), s.Padding(fused, tight), s.Translate(-tight, 0),
		s.Radius(6), s.BorderWidth(1.5), s.BorderColor(fg),
	)
	titleStyles := s.Of(
		font(13.5, fg), s.FontWeight(s.Semibold),
		s.SingleLine(true), s.Grow(1), s.MinWidth(0),
	)

	menu := func(m *ui.Menu) {
		menuStyle(m)
		m.Item("Add a card").OnClick(func() { startCard(l, -1) })
		m.Item("Rename list").OnClick(func() { listRenaming.Set(l) })
		m.Item("Copy reference").OnClick(func() { copyList(l) })
		m.Separator()
		m.Item("Archive list").OnClick(func() { archiveList(l) })
	}
	ui.Row().Style(headStyles).Children(func() {
		ui.Show(func() bool { return listRenaming.Get() == l }, func() {
			end := func() {
				if listRenaming.Peek() == l {
					listRenaming.Set(0)
					blur()
				}
			}
			box := ui.Box().Style(renameStyles)
			box.OnPressOutside(end)
			box.Children(func() {
				t, value := bound(fmt.Sprintf("list-%d", l),
					func() string { return list(l).Title },
					func(v string) { setListTitle(l, v) },
					fieldLook{size: 13.5, color: fg, weight: s.Semibold},
					fieldKeys{submit: end, cancel: end})
				t.Label("List name")
				focusEnd(t, value, true)
			})
		}, func() {
			ui.Text(func() string { return untitled(list(l).Title) }).Style(titleStyles)
		})
		iconButton(iconDots, 26, 14, "List menu", nil).PopoverMenuButton(menu)
	})
}

type cardEntryKind int

const (
	entryCard cardEntryKind = iota
	entryComposer
	entrySlot
	entryTail
)

type cardEntry struct {
	kind   cardEntryKind
	card   CardID
	opened int
}

func listCards(l ListID, maxHeight func() float32) {
	scrollStyles := s.Of(
		s.Grow(0), s.Shrink(1), s.MinHeight(0),
		s.MaxHeight(func() float32 { return maxHeight() - 84 }),
	)

	// The space around the cards is the gaps, so the column and scroll have none.
	ui.ScrollView().Style(scrollStyles).Children(func() {
		ui.For(func() []cardEntry {
			var out []cardEntry
			d, composer := draggingCard.Get(), cardComposer.Get()
			k := 0
			insert := func(last bool) {
				if d.card != 0 && d.list == l && (d.index == k || last && d.index > k) {
					out = append(out, cardEntry{kind: entrySlot})
				}
				if composer.list == l && (composer.index == k || last && composer.index > k) {
					out = append(out, cardEntry{kind: entryComposer, opened: composer.opened})
				}
			}
			for _, c := range cardsOf(l) {
				if d.card != 0 && draggedAlong(c, d.card) {
					continue
				}
				insert(false)
				out = append(out, cardEntry{kind: entryCard, card: c})
				k++
			}
			insert(true)
			return append(out, cardEntry{kind: entryTail})
		}, same[cardEntry], func(e cardEntry) {
			switch e.kind {
			case entryCard:
				cardGap(l, e.card, true)
				cardTile(e.card)
			case entryComposer:
				cardGap(l, 0, false)
				cardComposerView(l)
			case entrySlot:
				cardGap(l, 0, false)
				dropSlot()
			case entryTail:
				cardGap(l, 0, true)
			}
		})
	})
}

// It waits a moment, so crossing the list does not flash lines.
var gapMotion = ui.Animate(&ui.Transition{
	Animation: ui.Animation{Duration: 60 * time.Millisecond, Delay: 30 * time.Millisecond},
	Opacity:   true,
})

// cardGap is the space before card c, or at the end for 0. Hovering it offers a new card there.
func cardGap(l ListID, c CardID, offer bool) {
	gapStyles := s.Of(s.Height(tight), s.NoShrink(true), s.Width(s.Fill), s.Justify(s.Center))
	shown := s.Of(s.Opacity(0), s.GroupHover(s.Opacity(1)), gapMotion)
	lineStyles := s.Of(
		s.Width(s.Fill), s.Height(1), s.BorderWidth(1, 0, 0),
		s.BorderColor(muted), s.BorderStyle(s.Dashed), shown,
	)
	buttonStyles := s.Of(
		s.Attach(s.AnchorCenter, s.AnchorCenter), s.Width(28), s.Height(20), centered,
		s.Radius(6), s.Background(secondaryBG), s.BorderWidth(1), s.BorderColor(inputColor),
		s.Hover(s.Background(inputColor)), s.TextColor(fg), clickable, shown,
	)

	gap := ui.Box().Style(gapStyles)
	if !offer {
		return
	}
	add := func() {
		cards := cardsOf(l)
		index := slices.Index(cards, c)
		if index < 0 {
			index = len(cards)
		}
		startCard(l, index)
	}
	gap.Group().Style(clickable, s.ZIndex(1)).OnClick(add)
	gap.Children(func() {
		ui.Box().Style(lineStyles)
		ui.Box().Style(buttonStyles).
			Role(ui.RoleButton).Label("Add a card here").OnClick(add).
			Children(func() { icon(iconPlusBold, 12) })
	})
}

func dropSlot() {
	slotStyles := s.Of(
		s.Width(s.Fill), s.NoShrink(true), s.Radius(8),
		s.Height(func() float32 { return max(draggingCard.Get().height, 40) }),
		s.Background(cardBG.Alpha(0.6)), s.BorderStyle(s.Dashed),
		s.BorderWidth(1), s.BorderColor(inputColor),
	)

	ui.Box().Style(slotStyles)
}

// faceState is all a card's face shows, so it's drawn anew only when that changes.
type faceState struct {
	card   Card
	labels string
}

func faceOf(c CardID) faceState {
	var labels strings.Builder
	for _, l := range cardLabels(c) {
		x := label(l)
		fmt.Fprintf(&labels, "%d %d %s\n", x.ID, x.Tint, x.Name)
	}
	n := card(c)
	// Opening a card changes only when it was opened, which the face doesn't show.
	n.Opened, n.Pos = 0, 0
	return faceState{n, labels.String()}
}

func cardTile(c CardID) {
	here := spot{kind: spotCard, id: int64(c)}
	isSelected := selected(here)

	tileStyles := s.Of(
		s.Width(s.Fill), s.NoShrink(true), s.Overflow(s.Clip), clickable, slide,
		s.Radius(8), s.BorderWidth(1), s.Shadow(cardShadow),
	)
	idleStyles := s.Of(s.Background(cardBG), s.BorderColor(borderColor), s.Hover(s.Background(cardHover)))
	pickedStyles := s.Of(s.Background(secondaryBG), s.BorderColor(muted))
	lookStyles := s.Dynamic(func() s.Attr {
		if picked(c) {
			return pickedStyles
		}
		return idleStyles
	})
	ringStyles := s.When(
		func() bool { return isSelected() || labelsOpen.Get().card == c },
		s.BorderWidth(1.5), s.BorderColor(fg),
	)
	checkStyles := s.Of(
		s.Attach(s.AnchorTopRight, s.AnchorTopRight), s.Translate(-6, 6), s.Width(18), s.Height(18),
		s.Radius(9), centered, s.Background(fg), s.TextColor(bg),
	)
	countStyles := s.Of(
		s.Attach(s.AnchorBottomRight, s.AnchorBottomRight), s.Translate(-6, -6),
		s.Height(22), s.MinWidth(22), s.Padding(0, fused),
		s.Radius(11), centered, s.Background(fg),
	)
	numberStyles := s.Of(font(12, bg), s.FontWeight(s.Semibold))
	piled := func() bool {
		return draggingCard.Get().card == c && picked(c) && len(pickedInOrder()) > 1
	}

	tile := ui.Column().Group().Style(tileStyles, lookStyles, ringStyles).
		Role(ui.RoleButton).Label(func() string { return untitled(card(c).Title) }).
		OnHover(hovering(here))
	tile.Ref(&tile)
	cardElements[c] = tile
	reveal(tile, isSelected)
	tile.OnClick(func() {
		if mods := app.ctx.Modifiers(); mods&(ui.Shift|ui.Cmd) != 0 {
			pickToggle(c)
		} else {
			pickClear()
			openCard(c)
		}
	})
	tile.Drag(cardDrag{c}).
		OnDragging(func(on bool) {
			if !on {
				afterDrop(func() { draggingCard.Set(cardDragState{}) })
				return
			}
			draggingCard.Set(cardDragState{card: c, height: tile.Bounds().H})
		}).
		OnDragMissed(func(ui.Point) {
			if d := draggingCard.Peek(); d.list != 0 {
				dropCard(c, d.list, d.index)
			}
		})
	contextMenu(tile, func(m *ui.Menu) {
		// On a selected card, the menu acts on the whole selection.
		cards := []CardID{c}
		if picked(c) {
			cards = pickedInOrder()
		}
		m.Item("Copy reference").OnClick(func() { copyCards(cards) })
		m.Item("Labels").OnClick(func() { openLabels(c, tile) })
		m.Item("Archive").OnClick(func() {
			for _, chosen := range cards {
				archiveCard(chosen)
			}
		})
	})
	tile.Children(func() {
		ui.DynamicOn(func() faceState { return faceOf(c) }, func(f faceState) {
			cardFace(f.card, ui.Untrack(func() (labels []Label) {
				for _, l := range cardLabels(c) {
					labels = append(labels, label(l))
				}
				return labels
			}))
		})
		ui.Show(func() bool { return picked(c) }, func() {
			ui.Box().Style(checkStyles).Children(func() { icon(iconCheck, 12) })
		})
		ui.Show(piled, func() {
			ui.Box().Style(countStyles).Children(func() {
				ui.Text(func() string { return fmt.Sprint(len(pickedInOrder())) }).Style(numberStyles)
			})
		})
	})
}

// cardFace is made anew whenever what it shows changes, so it takes values.
func cardFace(n Card, labels []Label) {
	titleStyles := s.Of(font(14, fg), s.FontWeight(s.Medium), s.LineHeight(1.35))

	if cover := n.CoverPath; cover != "" {
		ui.Image(func() ui.ImageSource { return bitmap(cover, 640) }).Fit(ui.Cover).
			Style(s.Width(s.Fill), s.Height(120), s.NoShrink(true))
	}
	ui.Column().Style(s.Width(s.Fill), s.Padding(related), s.Gap(tight)).Children(func() {
		if len(labels) > 0 {
			ui.Row().Style(s.Wrap(true), s.Gap(tight)).Children(func() {
				for _, x := range labels {
					labelChip(x.Name, x.Tint)
				}
			})
		}
		ui.Text(untitled(n.Title)).Style(titleStyles)
		if n.Body != "" || n.Items > 0 || n.Comments > 0 || n.Files > 0 {
			ui.Row().Style(s.Gap(related), s.Align(s.Center)).Children(func() {
				if n.Body != "" {
					badge(iconText, "")
				}
				if n.Items > 0 {
					badge(iconChecklist, fmt.Sprintf("%d/%d", n.Done, n.Items))
				}
				if n.Comments > 0 {
					badge(iconComment, fmt.Sprint(n.Comments))
				}
				if n.Files > 0 {
					badge(iconClip, fmt.Sprint(n.Files))
				}
			})
		}
	})
}

// Composers: a field with its button, open until Escape or ×.

// startCard opens the composer before the index-th card of l, or at the end for -1.
func startCard(l ListID, index int) {
	if index < 0 {
		index = len(cardsOf(l))
	}
	openings++
	listComposer.Set(listComposerState{})
	cardComposer.Set(cardComposerState{l, index, openings})
}

var fadeIn = s.Of(ui.Animate(&ui.Transition{Animation: ui.Animation{Duration: 150 * time.Millisecond}, Opacity: true}),
	s.Enter(s.Opacity(0)))

// composer is the field of what's being added, with its button and ×.
func composer(draft *ui.Signal[string], label, verb string, size float32, add, cancel, change func()) {
	colStyles := s.Of(s.Width(s.Fill), s.Gap(tight), s.NoShrink(true), fadeIn)
	boxStyles := s.Of(
		s.Width(s.Fill), s.Padding(tight, related), s.Radius(8),
		s.Background(cardBG), s.BorderWidth(1), s.BorderColor(fg),
	)

	look := fieldLook{size: size, color: fg, lh: 1.35}
	keys := fieldKeys{change: change, submit: add, cancel: cancel}
	ui.Column().Style(colStyles).Children(func() {
		ui.Box().Style(boxStyles).Children(func() {
			t := textField(draft, look, keys)
			t.Label(label)
			focusEnd(t, draft, false)
		})
		ui.Row().Style(s.Gap(tight), s.Align(s.Center)).Children(func() {
			button(verb, nil, true, add).KeepFocus()
			iconButton(iconX, 30, 14, "Cancel", cancel)
		})
	})
}

func cardComposerView(l ListID) {
	draft := ui.NewSignal("")
	add := func() {
		state, title := cardComposer.Peek(), draft.Peek()
		if title == "" || state.list != l {
			return
		}
		draft.Set("")
		state.index++
		newCard(l, title, state.index-1)
		cardComposer.Set(state)
	}
	cancel := func() {
		cardComposer.Set(cardComposerState{})
		blur()
	}
	ui.Column().Style(s.Width(s.Fill), s.NoShrink(true)).Children(func() {
		composer(draft, "New card", "Add card", 14, add, cancel, nil)
	}).ScrollIntoView(ui.ScrollIntoViewOptions{})
}

func startList(index int) {
	openings++
	cardComposer.Set(cardComposerState{})
	listComposer.Set(listComposerState{true, index, openings})
}

func addListButton(b BoardID) {
	rowStyles := s.Of(
		s.Width(listWidth), s.NoShrink(true), s.AlignSelf(s.Start), s.Height(44),
		s.Padding(0, inset), s.Gap(tight), s.Align(s.Center),
		s.Radius(12), s.BorderWidth(1), s.BorderColor(inputColor), s.BorderStyle(s.Dashed),
		s.Hover(s.Background(mutedBG)), clickable, hoverMuted, s.FontSize(13.5), slide,
	)

	row := ui.Row().Style(rowStyles).Role(ui.RoleButton).Label("Add a list").
		OnClick(func() { startList(len(listsOf(b))) })

	ringed(row, selected(spot{kind: spotAddList}))

	row.Children(func() {
		icon(iconPlus, 14)
		ui.Text("Add a list")
	})
}

// The new list's name field, standing where the list will go.
func listComposerView(b BoardID) {
	boxStyles := s.Of(
		s.Width(listWidth), s.NoShrink(true), s.AlignSelf(s.Start), s.Padding(tight),
		s.Radius(12), s.Background(mutedBG), s.BorderWidth(1), s.BorderColor(borderColor),
	)

	draft := ui.NewSignal("")
	add := func() {
		state, title := listComposer.Peek(), draft.Peek()
		if title == "" || !state.open {
			return
		}
		l := newList(b, title, state.index)
		revealList = l
		startCard(l, -1)
	}
	cancel := func() {
		listComposer.Set(listComposerState{})
		blur()
	}
	ui.Column().Style(boxStyles).
		Children(func() {
			composer(draft, "New list", "Add list", 14, add, cancel, nil)
		}).ScrollIntoView(ui.ScrollIntoViewOptions{})
}
