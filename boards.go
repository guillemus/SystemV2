package main

import (
	"fmt"
	"time"

	s "github.com/egoist/mygo/style"
	"github.com/egoist/mygo/ui"

	"systemv2/db"
)

// The Boards screen: every board as a tile with a live miniature of its lists, dragged to
// reorder, and the way to what's archived.

const (
	tileWidth      = 360
	previewHeight  = 140
	tileNameHeight = 44
	tileHeight     = previewHeight + tileNameHeight
)

// tileFit narrows the tiles in a small window, where three still make a row.
func tileFit() func() float32 {
	size := ui.Current().Size()
	return func() float32 { return min(float32(int(size.Get().Width-2*inset-2*related)/3), tileWidth) }
}

// slide moves things to their new place instead of jumping there, and eases the usual colors.
var slide = ui.Animate(&ui.Transition{
	Animation: ui.Animation{Duration: 90 * time.Millisecond, Ease: ui.EaseOut},
	Position:  true, Colors: true,
})

func first[T any](items []T, n int) []T {
	return items[:min(len(items), n)]
}

func same[T any](v T) T { return v }

func boardsScreen() {
	topBar(Place{Screen: db.ScreenBoards})
	order := newReorder(liveBoards, moveBoard)
	tile := tileFit()

	scrollStyles := s.Of(
		s.Grow(1), s.MinHeight(0), s.Width(s.Fill),
		s.Align(s.Center), s.Padding(section, inset),
	)
	colStyles := s.Of(
		s.Width(func() float32 { return 3*tile() + 2*related }),
		s.NoShrink(true), s.Gap(section), s.Align(s.Start),
	)
	linkStyles := s.Of(
		s.Height(30), s.Padding(0, tight), s.Translate(-tight, 0), s.Gap(tight), s.Align(s.Center),
		s.Radius(7), clickable, hoverMuted, s.FontSize(13.5),
	)

	ui.ScrollView().Style(scrollStyles).Children(func() {
		ui.Column().Style(colStyles).Children(func() {
			grid := ui.Row().Style(s.Width(s.Fill), s.Wrap(true), s.Gap(related))
			order.room(grid)
			grid.Children(func() {
				ui.For(order.items, same[BoardID], func(b BoardID) { boardTile(b, order) })
				newBoardTile()
			})

			link := ui.Row().Style(linkStyles).Role(ui.RoleLink).Label("Archived").OnClick(goArchived)
			ringed(link, selected(spot{kind: spotArchived}))
			link.Children(func() {
				icon(iconArchive, 14)
				ui.Text("Archived")
			})
		})
	})
}

func boardTile(b BoardID, order *reorder[BoardID]) {
	editing := func() bool { return renaming.Get() == b }
	menuOpen := ui.NewSignal(false)

	tileStyles := s.Of(
		s.Width(tileFit()), s.NoShrink(true), s.Radius(10), s.Background(cardBG),
		s.BorderWidth(1), s.BorderColor(borderColor), s.Hover(s.BorderColor(inputColor)),
		s.Overflow(s.Clip), clickable, slide,
	)
	nameRowStyles := s.Of(
		s.Height(tileNameHeight), s.Width(s.Fill), s.Padding(0, tight, 0, related),
		s.Gap(tight), s.Align(s.Center),
	)
	emptyStyles := s.TextColor(muted)
	namedStyles := s.TextColor(fg)
	nameColor := s.Dynamic(func() s.Attr {
		if board(b).Title == "" {
			return emptyStyles
		}
		return namedStyles
	})
	nameStyles := s.Of(
		s.FontSize(14), s.FontWeight(s.Medium), s.SingleLine(true),
		s.Grow(1), s.MinWidth(0), nameColor,
	)
	moreStyles := s.Of(
		s.Background(accentBG), s.Opacity(0), s.GroupHover(s.Opacity(1)),
		s.When(menuOpen, s.Opacity(1)),
	)

	menu := func(m *ui.Menu) {
		m.Item("Rename").OnClick(func() { renameBoard(b) })
		pin := "Pin"
		if board(b).Pinned != 0 {
			pin = "Unpin"
		}
		m.Item(pin).OnClick(func() { pinToggle(b) })
		m.Item("Copy reference").OnClick(func() { copyReference(boardReference(b)) })
		m.Item("Archive").OnClick(func() { archiveBoard(b) })
	}

	tile := ui.Column().Group().Style(tileStyles).
		Role(ui.RoleLink).Label(func() string { return untitled(board(b).Title) }).
		OnHover(hovering(spot{kind: spotBoard, id: int64(b)})).
		OnClick(func() {
			if renaming.Peek() != b {
				goBoard(b)
			}
		})
	ringed(tile, selected(spot{kind: spotBoard, id: int64(b)}))
	contextMenu(tile, menu)
	order.item(tile, b)
	tile.Children(func() {
		miniLists(b)
		ui.Show(editing, func() { nameField(b) }, func() {
			ui.Row().Style(nameRowStyles).Children(func() {
				ui.Text(func() string { return untitled(board(b).Title) }).Style(nameStyles)
				more := iconButton(iconDots, 24, 14, "Board menu", nil)
				more.Style(moreStyles)
				more.PopoverMenuButton(func(m *ui.Menu) {
					menuStyle(m)
					menu(m)
				}, ui.PopoverMenuButtonOptions{Open: menuOpen})
			})
		})
	})
}

func renameBoard(b BoardID) {
	renaming.Set(b)
}

// nameField names a board in place of its name; Enter keeps it.
func nameField(b BoardID) {
	fieldStyles := s.Of(
		s.Width(s.Fill), s.Grow(1), s.Padding(0, tight), s.Justify(s.Center),
		s.Radius(7), s.BorderWidth(1.5), s.BorderColor(fg),
	)

	box := ui.Box().Style(s.Width(s.Fill), s.Height(tileNameHeight), s.Padding(fused))
	box.OnPressOutside(endNaming)
	box.Children(func() {
		ui.Box().Style(fieldStyles).Children(func() {
			t, value := bound(fmt.Sprintf("board-%d", b),
				func() string { return board(b).Title },
				func(v string) { setBoardTitle(b, v) },
				fieldLook{size: 14, color: fg, weight: s.Medium},
				fieldKeys{submit: endNaming, cancel: endNaming})
			t.Label("Board name")
			focusEnd(t, value, true)
		})
	})
}

// endNaming ends a rename. A new board left without a name goes again.
func endNaming() {
	b := renaming.Peek()
	if b == 0 {
		return
	}
	renaming.Set(0)
	if app.newBoard == b && board(b).Title == "" {
		deleteBoard(b)
	}
	app.newBoard = 0
	blur()
}

func newBoardTile() {
	tileStyles := s.Of(
		s.Width(tileFit()), s.Height(tileHeight+2), s.NoShrink(true), s.Gap(tight), centered,
		s.Radius(10), s.BorderWidth(1), s.BorderColor(inputColor), s.BorderStyle(s.Dashed),
		s.Hover(s.Background(mutedBG)), clickable, hoverMuted, s.FontSize(15), slide,
	)

	tile := ui.Row().Style(tileStyles).Role(ui.RoleButton).Label("New board").OnClick(startBoard)
	ringed(tile, selected(spot{kind: spotNewBoard}))
	tile.Children(func() {
		icon(iconPlus, 16)
		ui.Text("New board")
	})
}

func startBoard() {
	endNaming()
	b := newBoard("")
	app.newBoard = b
	renaming.Set(b)
}

// The miniature: a board's first lists, with their first cards, drawn to scale, off the spacing
// scale.
func miniLists(b BoardID) {
	rowStyles := s.Of(
		s.Width(s.Fill), s.Height(previewHeight), s.NoShrink(true), s.Padding(tight, tight, 0),
		s.Gap(tight), s.Align(s.Start), s.Background(mutedBG), s.Overflow(s.Clip),
		s.BorderWidth(0, 0, 1, 0), s.BorderColor(borderColor),
	)

	ui.Row().Style(rowStyles).Children(func() {
		ui.For(func() []ListID { return first(listsOf(b), 4) }, same[ListID], miniList)
	})
}

func miniList(l ListID) {
	colStyles := s.Of(
		s.Width(78), s.NoShrink(true), s.Padding(4, 5), s.Gap(4), s.Radius(5), s.Background(secondaryBG),
	)
	titleStyles := s.Of(
		font(7.5, fg), s.FontWeight(s.Semibold), s.LineHeight(1.2), s.SingleLine(true), s.Padding(1, 0),
	)
	cardStyles := s.Of(
		s.Width(s.Fill), s.Padding(5, 4), s.Gap(3), s.Radius(3),
		s.Background(cardBG), s.BorderWidth(1), s.BorderColor(borderColor),
	)

	ui.Column().Style(colStyles).Children(func() {
		ui.Text(func() string { return untitled(list(l).Title) }).Style(titleStyles)
		ui.For(func() []CardID { return first(cardsOf(l), 4) }, same[CardID], func(c CardID) {
			ui.Column().Style(cardStyles).Children(func() {
				ui.Show(func() bool { return len(cardLabels(c)) > 0 }, func() {
					ui.Row().Style(s.Gap(2)).Children(func() {
						ui.For(func() []LabelID { return cardLabels(c) }, same[LabelID], func(l LabelID) {
							barStyles := s.Of(
								s.Width(14), s.Height(3), s.Radius(2),
								s.Background(func() s.Color { return tints[label(l).Tint] }),
							)

							ui.Box().Style(barStyles)
						})
					})
				})
				ui.Text(func() string { return untitled(card(c).Title) }).
					Style(font(7, fg), s.FontWeight(s.Medium), s.LineHeight(1.25))
			})
		})
	})
}

// The Archived screen: boards, lists and cards put away, each with a way back or out for good.

type archivedRow struct {
	a    db.Archived
	last bool
}

func archivedRows() []archivedRow {
	items := archived()
	rows := make([]archivedRow, len(items))
	for i, a := range items {
		rows[i] = archivedRow{a, i == len(items)-1}
	}
	return rows
}

func archivedNames(a db.Archived) (title, where string) {
	switch a.Kind {
	case db.ArchivedBoard:
		return board(BoardID(a.ID)).Title, "Board"
	case db.ArchivedList:
		l := list(ListID(a.ID))
		return l.Title, untitled(board(l.Board).Title)
	}
	return card(CardID(a.ID)).Title, cardPath(CardID(a.ID))
}

func archivedScreen() {
	scrollStyles := s.Of(
		s.Grow(1), s.MinHeight(0), s.Width(s.Fill),
		s.Align(s.Center), s.Padding(section, inset),
	)
	panelStyles := s.Of(
		s.Width(760), s.NoShrink(true), s.Radius(10), s.Background(cardBG),
		s.BorderWidth(1), s.BorderColor(borderColor), s.Overflow(s.Clip),
	)
	rowStyles := s.Of(
		s.Width(s.Fill), s.Height(56), s.NoShrink(true), s.Padding(0, related, 0, inset),
		s.Gap(related), s.Align(s.Center), s.BorderColor(borderColor),
	)
	nothing := func() bool { return len(archived()) == 0 }

	topBar(Place{Screen: db.ScreenArchived})
	ui.ScrollView().Style(scrollStyles).Children(func() {
		ui.Show(nothing, func() {
			ui.Text("Nothing archived").Style(font(13.5, muted))
		}, func() {
			ui.Column().Style(panelStyles).Children(func() {
				ui.For(archivedRows, func(r archivedRow) db.Archived { return r.a }, func(r archivedRow) {
					row := ui.Row().Style(rowStyles)
					if !r.last {
						row.Style(s.BorderWidth(0, 0, 1, 0))
					}
					row.Children(func() {
						i := iconBoard
						if r.a.Kind == db.ArchivedCard {
							i = iconText
						}
						icon(i, 14, s.TextColor(muted))
						ui.Column().Style(s.Grow(1), s.MinWidth(0), s.Gap(fused)).Children(func() {
							ui.Text(func() string { title, _ := archivedNames(r.a); return untitled(title) }).
								Style(font(13.5, fg), s.FontWeight(s.Medium), s.SingleLine(true))
							ui.Text(func() string { _, where := archivedNames(r.a); return where }).
								Style(font(12, muted), s.SingleLine(true))
						})
						button("Restore", iconRestore, false, func() { restore(r.a) })
						iconButton(iconTrash, 30, 14, "Delete for good", func() { deleteForGood(r.a) }).Style(s.Radius(7))
					})
				})
			})
		})
	})
}
