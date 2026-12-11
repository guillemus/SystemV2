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
	// A fixed width, so search stays put from board to board.
	side := func() float32 { return min(max(size.Get().Width*0.25, 320), 360) }
	search := func() float32 { return min(max(size.Get().Width*0.4-220, 150), 420) }

	ui.Row().DragWindow().Style(s.Height(topHeight), s.NoShrink(true), s.Width(s.Fill), s.Padding(0, inset), s.Gap(inset),
		s.Align(s.Center), s.BorderWidth(0, 0, 1, 0), s.BorderColor(borderColor)).Children(func() {
		ui.Row().Style(s.Width(side), s.NoShrink(true), s.Height(s.Fill), s.Gap(tight), s.Align(s.Center), s.Overflow(s.Clip),
			s.PaddingLeft(func() float32 { return titlebar.Get().Left })).Children(func() {
			crumbs(p)
		})
		searchPill(search)
		ui.Row().Style(s.Grow(1), s.MinWidth(0), s.Justify(s.End), s.Align(s.Center), s.Overflow(s.Clip)).Children(func() {
			pinsBar(p, func() float32 { return max(size.Get().Width-side()-search()-4*inset, 0) })
		})
	})
}

func crumbs(p Place) {
	logo(26)
	home := p.Screen == db.ScreenBoards
	// The same box on every screen, so "Boards" doesn't move when it stops being a link.
	link := ui.Box().Style(s.Height(30), s.NoShrink(true), s.Padding(0, tight), s.Justify(s.Center), s.Radius(8),
		s.FontSize(15), s.FontWeight(s.Semibold))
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
	title := s.Of(font(15, fg), s.FontWeight(s.Semibold), s.SingleLine(true))
	if p.Screen != db.ScreenBoard {
		ui.Text("Archived").Style(title)
		return
	}

	b := p.Board
	crumb := ui.Box().Style(s.Height(30), s.MinWidth(0), s.Shrink(1), s.Justify(s.Center))
	crumb.Children(func() { ui.Text(func() string { return untitled(board(b).Title) }).Style(title) })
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
	ui.Row().Style(s.Width(width), s.NoShrink(true), s.Height(36), s.Padding(0, tight, 0, related), s.Gap(tight),
		s.Align(s.Center), s.Radius(8), s.Background(cardBG), s.BorderWidth(1), s.BorderColor(borderColor),
		s.Hover(s.Background(secondaryBG)), clickable, s.TextColor(muted)).
		Role(ui.RoleButton).Label("Search").OnClick(openSearch).Children(func() {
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
	ui.For(pinnedBoards, func(b BoardID) BoardID { return b }, func(b BoardID) {
		current := p.Screen == db.ScreenBoard && p.Board == b
		over := ui.NewSignal(false)
		ui.Box().Style(s.Width(width), s.NoShrink(true), s.PaddingLeft(fused), s.Overflow(s.Clip), pinMotion,
			s.Enter(s.Opacity(0), s.Width(0)), s.Exit(s.Opacity(0), s.Width(0))).Children(func() {
			chip := ui.Row().Style(s.Width(s.Fill), s.Height(30), s.Padding(0, fused, 0, tight), s.Gap(fused),
				s.Align(s.Center), s.Radius(8), s.BorderWidth(1), s.BorderColor(borderColor),
				s.Hover(s.Background(secondaryBG)), clickable, s.TextColor(muted)).
				Role(ui.RoleLink).Label(func() string { return board(b).Title }).
				OnHover(over.Set).OnClick(func() { goBoard(b) })
			if current {
				chip.Style(s.Background(secondaryBG), s.TextColor(fg))
			}
			chip.Children(func() {
				ui.Text(func() string { return untitled(board(b).Title) }).
					Style(s.FontSize(13), s.FontWeight(s.Medium), s.SingleLine(true), s.Grow(1), s.MinWidth(0))
				ui.Show(func() bool { return width() >= pinRoomy || over.Get() }, func() {
					iconButton(iconStarFilled, 22, 12, "Unpin", func() { pinToggle(b) })
				})
			})
		})
	})
}
