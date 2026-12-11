package main

import (
	"slices"
	"time"

	s "github.com/egoist/mygo/style"
	"github.com/egoist/mygo/ui"

	"systemv2/db"
)

// The bar over every screen: the logo and "Boards" on the Boards screen, or the way back to it
// and where you are, then the search pill, with up to five pinned boards at its end.

const topHeight = 52

func topBar(p Place) {
	size := ui.Current().Size()
	titlebar := ui.Current().TitleBar()
	// Both sides get the same width, so search sits on the middle of the screen from board to board.
	search := func() float32 { return min(max(size.Get().Width*0.4-120, 200), 520) }
	side := func() float32 { return max((size.Get().Width-search()-4*inset)/2, 0) }

	barStyles := s.Of(
		s.Height(topHeight), s.NoShrink(true), s.Width(s.Fill), s.Padding(0, inset), s.Gap(inset),
		s.Align(s.Center), s.BorderWidth(0, 0, 1, 0), s.BorderColor(borderColor),
	)
	leftStyles := s.Of(
		s.Width(side), s.NoShrink(true), s.Height(s.Fill), s.Gap(tight), s.Align(s.Center),
		s.Overflow(s.Clip), s.PaddingLeft(func() float32 { return titlebar.Get().Left }),
	)
	rightStyles := s.Of(
		s.Width(side), s.NoShrink(true), s.Justify(s.End), s.Align(s.Center), s.Overflow(s.Clip),
	)

	ui.Row().DragWindow().Style(barStyles).Children(func() {
		ui.Row().Style(leftStyles).Children(func() {
			crumbs(p)
		})
		searchPill(search)
		ui.Row().Style(rightStyles).Children(func() {
			pinsBar(p, side)
		})
	})
}

func crumbs(p Place) {
	linkStyles := s.Of(
		s.Height(30), s.NoShrink(true), s.Padding(0, tight), s.Justify(s.Center),
		s.Radius(8), s.FontSize(15), s.FontWeight(s.Semibold),
	)
	titleStyles := s.Of(font(15, fg), s.FontWeight(s.Semibold), s.SingleLine(true))
	crumbStyles := s.Of(s.Height(30), s.MinWidth(0), s.Shrink(1), s.Justify(s.Center))

	logo(26)
	home := p.Screen == db.ScreenBoards
	// The same box on every screen, so "Boards" doesn't move when it stops being a link.
	link := ui.Box().Style(linkStyles)
	if home {
		link.Style(s.TextColor(fg))
	} else {
		link.Style(hoverMuted, clickable, s.Hover(s.Background(secondaryBG))).Role(ui.RoleLink).Label("Boards").OnClick(goBoards)
	}
	link.Children(func() { ui.Text("Boards") })
	if home {
		return
	}

	ui.Text("/").Style(font(15, inputColor))
	if p.Screen != db.ScreenBoard {
		ui.Text("Archived").Style(titleStyles)
		return
	}

	b := p.Board
	crumb := ui.Box().Style(crumbStyles)
	crumb.Children(func() { ui.Text(func() string { return untitled(board(b).Title) }).Style(titleStyles) })
	contextMenu(crumb, func(m *ui.Menu) {
		m.Item("Copy reference").OnClick(func() { copyReference(boardReference(b)) })
	})

	pinned := func() bool { return board(b).Pinned != 0 }
	ui.Show(pinned, func() {
		iconButton(iconStarFilled, 26, 14, "Unpin board", func() { pinToggle(b) })
	}, func() {
		iconButton(iconStar, 26, 14, "Pin board", func() { pinToggle(b) })
	})
}

func searchPill(width func() float32) {
	pillStyles := s.Of(
		s.Width(width), s.NoShrink(true), s.Height(36), s.Padding(0, tight, 0, related), s.Gap(tight),
		s.Align(s.Center), s.Radius(8), s.Background(cardBG), s.BorderWidth(1), s.BorderColor(borderColor),
		s.Hover(s.Background(secondaryBG)), clickable, s.TextColor(muted),
	)

	ui.Row().Style(pillStyles).Role(ui.RoleButton).Label("Search").OnClick(openSearch).Children(func() {
		icon(iconSearch, 15)
		ui.Text("Search").Style(s.FontSize(14), s.Grow(1))
		keyHint("⌘K")
	})
}

const (
	pinLimit = 5
	pinMax   = 160
	// Narrower than this, a chip's star only shows under the pointer, so the name fits.
	pinRoomy = 110
)

func pinnedBoards() []BoardID {
	var pinned []BoardID
	for _, b := range liveBoards() {
		if board(b).Pinned != 0 {
			pinned = append(pinned, b)
		}
	}
	slices.SortFunc(pinned, func(a, b BoardID) int { return int(board(a).Pinned - board(b).Pinned) })
	return pinned
}

func pinToggle(b BoardID) {
	if board(b).Pinned != 0 {
		setBoardPinned(b, 0)
		return
	}
	if len(pinnedBoards()) >= pinLimit {
		toast("5 boards are pinned. Unpin one first.", 3*time.Second)
		return
	}
	setBoardPinned(b, base.BoardPinnedEnd())
}

var pinMotion = ui.Animate(&ui.Transition{
	Animation: ui.Animation{Duration: 180 * time.Millisecond, Ease: ui.EaseOut},
	Opacity:   true, Width: true,
})

func pinsBar(p Place, room func() float32) {
	width := func() float32 { return min(room()/pinLimit, pinMax) }

	slotStyles := s.Of(
		s.Width(width), s.NoShrink(true), s.PaddingLeft(fused), s.Overflow(s.Clip), pinMotion,
		s.Enter(s.Opacity(0), s.Width(0)), s.Exit(s.Opacity(0), s.Width(0)),
	)
	chipStyles := s.Of(
		s.Width(s.Fill), s.Height(30), s.Padding(0, fused, 0, tight), s.Gap(fused),
		s.Align(s.Center), s.Radius(8), s.BorderWidth(1), s.BorderColor(borderColor),
		s.Hover(s.Background(secondaryBG)), clickable, s.TextColor(muted),
	)
	nameStyles := s.Of(
		s.FontSize(13), s.FontWeight(s.Medium), s.SingleLine(true), s.Grow(1), s.MinWidth(0),
	)

	ui.For(pinnedBoards, func(b BoardID) BoardID { return b }, func(b BoardID) {
		current := p.Screen == db.ScreenBoard && p.Board == b
		over := ui.NewSignal(false)
		ui.Box().Style(slotStyles).Children(func() {
			chip := ui.Row().Style(chipStyles).
				Role(ui.RoleLink).Label(func() string { return board(b).Title }).
				OnHover(over.Set).OnClick(func() { goBoard(b) })
			if current {
				chip.Style(s.Background(secondaryBG), s.TextColor(fg))
			}
			chip.Children(func() {
				ui.Text(func() string { return untitled(board(b).Title) }).Style(nameStyles)
				ui.Show(func() bool { return width() >= pinRoomy || over.Get() }, func() {
					iconButton(iconStarFilled, 22, 12, "Unpin", func() { pinToggle(b) })
				})
			})
		})
	})
}
