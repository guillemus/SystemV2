package main

import (
	"cmp"
	"fmt"
	"slices"
	"strings"
	"time"

	s "github.com/egoist/mygo/style"
	"github.com/egoist/mygo/ui"

	"systemv2/db"
)

// Search, ⌘K from anywhere: cards, comments and file names on every board. With nothing typed
// it offers the cards opened last and the boards. Enter opens what's picked.

type hit struct {
	card        CardID
	board       BoardID // for a hit that is a board
	icon        *ui.SVG
	title, path string
	label       Label // shown at the end of a card's row
}

type hitGroup struct {
	name string
	hits []hit
}

var (
	searchQuery = ui.NewSignal("")
	searchAt    = ui.NewSignal(0)
)

func openSearch() {
	searchAt.Set(0)
	searching.Set(true)
}

func closeSearch() {
	if searching.Peek() {
		searching.Set(false)
		blur()
	}
}

func toggleSearch() {
	if searching.Peek() {
		closeSearch()
	} else {
		openSearch()
	}
}

func openHit(h hit) {
	closeSearch()
	if h.board != 0 {
		goBoard(h.board)
	} else {
		openCard(h.card)
	}
}

func cardHit(c CardID) hit {
	h := hit{card: c, icon: iconBoard, title: untitled(card(c).Title), path: cardPath(c)}
	if labels := cardLabels(c); len(labels) > 0 {
		h.label = label(labels[0])
	}
	return h
}

func find(q string) (groups []hitGroup) {
	add := func(name string, hits []hit) {
		if len(hits) > 0 {
			groups = append(groups, hitGroup{name, hits})
		}
	}
	all := allTexts()

	if q == "" {
		recent := slices.Clone(all.cards)
		recent = slices.DeleteFunc(recent, func(c db.CardText) bool { return c.Opened == 0 || c.Archived })
		slices.SortStableFunc(recent, func(a, b db.CardText) int { return cmp.Compare(b.Opened, a.Opened) })
		var hits []hit
		for _, c := range first(recent, 3) {
			hits = append(hits, cardHit(c.ID))
		}
		add("Recent", hits)

		hits = nil
		for _, b := range liveBoards() {
			hits = append(hits, hit{board: b, icon: iconBoard, title: untitled(board(b).Title), path: "Board"})
		}
		add("Boards", hits)
		return groups
	}

	// Cards whose title holds q come before those where only the description does.
	var titled, described []hit
	for _, c := range all.cards {
		switch {
		case c.Archived:
		case containsFold(c.Title, q):
			titled = append(titled, cardHit(c.ID))
		case containsFold(c.Body, q):
			described = append(described, cardHit(c.ID))
		}
	}
	add("Cards", first(append(titled, described...), 8))

	comments := slices.Clone(all.comments)
	slices.SortStableFunc(comments, func(a, b db.CommentText) int { return cmp.Compare(b.At, a.At) })
	var hits []hit
	for _, e := range comments {
		if !e.Archived && containsFold(e.Text, q) && len(hits) < 5 {
			hits = append(hits, hit{card: e.Card, icon: iconComment, title: "“" + e.Text + "”",
				path: fmt.Sprintf("On %s · %s", untitled(card(e.Card).Title), ago(e.At))})
		}
	}
	add("Comments", hits)

	hits = nil
	for _, f := range all.files {
		if !f.Archived && containsFold(f.Name, q) && len(hits) < 5 {
			hits = append(hits, hit{card: f.Card, icon: fileIcon(f.Kind), title: f.Name,
				path: fmt.Sprintf("%s on %s", fileKindName(f.Kind), untitled(card(f.Card).Title))})
		}
	}
	add("Attachments", hits)
	return groups
}

var searchMotion = s.Of(ui.Animate(&ui.Transition{
	Animation: ui.Animation{Duration: 120 * time.Millisecond},
	Opacity:   true, Pose: true,
}), s.Enter(s.Opacity(0), s.Y(-6)), s.Exit(s.Opacity(0), s.Y(-6)))

func searchPalette() {
	scrimStyles := s.Of(
		s.Position(s.Absolute), s.Top(0), s.Left(0), s.Width(s.Fill), s.Height(s.Fill),
		s.Align(s.Center), s.PaddingTop(96), s.Background(s.RGBA(0, 0, 0, 153.0/255)),
		s.LineHeight(1.3), s.TextColor(fg), scrimMotion,
	)

	ui.Show(searching, func() {
		ui.Overlay(func() {
			scrim := ui.Column().Style(scrimStyles).Modal().Label("Close search").OnClick(closeSearch)
			scrim.Children(searchPanel)
		})
	})
}

func searchPanel() {
	size := ui.Current().Size()

	panelStyles := s.Of(
		s.Width(680), s.Radius(14), s.Background(popoverBG), s.BorderWidth(1),
		s.BorderColor(borderColor), s.Shadow(sheetShadow), s.Overflow(s.Clip), searchMotion,
	)
	barStyles := s.Of(
		s.Width(s.Fill), s.Height(54), s.NoShrink(true), s.Padding(0, related, 0, inset),
		s.Gap(related), s.Align(s.Center), s.BorderWidth(0, 0, 1, 0), s.BorderColor(borderColor),
	)
	scrollStyles := s.Of(
		s.Width(s.Fill), s.Grow(0), s.Padding(tight, tight, tight, 0),
		s.MaxHeight(func() float32 { return size.Get().Height - 260 }),
	)

	ui.Shortcut(ui.Cmd, ui.KeyK, closeSearch)
	ui.Shortcut(ui.Cmd, ui.KeyF, closeSearch)
	ui.Shortcut(0, ui.KeyEscape, closeSearch)

	var (
		hits []hit
		rows []ui.Element
	)
	// The results may shrink under the picked one.
	picked := func(i int) int { return min(i, len(hits)-1) }
	step := func(by int) {
		if n := len(hits); n > 0 {
			i := (picked(searchAt.Peek()) + by + n) % n
			searchAt.Set(i)
			rows[i].ScrollIntoView(ui.ScrollIntoViewOptions{})
		}
	}

	look := fieldLook{size: 17, color: fg, placeholder: "Search cards, comments and files"}
	keys := fieldKeys{
		change: func() { searchAt.Set(0) },
		cancel: closeSearch,
		submit: func() {
			if i := picked(searchAt.Peek()); i >= 0 {
				openHit(hits[i])
			}
		},
		key: func(k ui.TextKey) bool {
			switch {
			case k.Key == ui.KeyDown && k.Mods == 0, k.Key == ui.KeyN && k.Mods == ui.Ctrl:
				step(1)
			case k.Key == ui.KeyUp && k.Mods == 0, k.Key == ui.KeyP && k.Mods == ui.Ctrl:
				step(-1)
			default:
				return false
			}
			return true
		},
	}

	panel := ui.Column().Style(panelStyles).Role(ui.RoleDialog).Label("Search").OnClick(func() {})
	panel.Children(func() {
		ui.Row().Style(barStyles).Children(func() {
			icon(iconSearch, 15, s.TextColor(muted))
			ui.Box().Style(s.Grow(1), s.MinWidth(0)).Children(func() {
				t := textField(searchQuery, look, keys)
				t.Label("Search cards, comments and files")
				focusEnd(t, searchQuery, true)
			})
			iconButton(iconX, 28, 14, "Close", closeSearch)
		})

		type results struct {
			q   string
			rev int
		}
		query := func() results { return results{strings.TrimSpace(searchQuery.Get()), rev.Get()} }
		ui.DynamicOn(query, func(r results) {
			ui.Untrack(func() int {
				groups := find(r.q)
				hits, rows = nil, nil
				if len(groups) == 0 {
					ui.Box().Style(s.Width(s.Fill), s.Height(112), centered).Children(func() {
						message := "Nothing here yet"
						if r.q != "" {
							message = "Nothing matches “" + r.q + "”"
						}
						ui.Text(message).Style(font(15, fg), s.FontWeight(s.Medium))
					})
					return 0
				}
				ui.ScrollView().Style(scrollStyles).Children(func() {
					for _, g := range groups {
						sectionLabel(g.name)
						for _, h := range g.hits {
							i := len(hits)
							rows = append(rows, hitRow(h, i, func() bool { return picked(searchAt.Get()) == i }))
							hits = append(hits, h)
						}
					}
				})
				return 0
			})
		})
	})
}

func hitRow(h hit, i int, active func() bool) ui.Element {
	rowStyles := s.Of(
		s.Width(s.Fill), s.NoShrink(true), s.Padding(tight), s.Gap(related),
		s.Align(s.Center), s.Radius(8), clickable, s.When(active, s.Background(accentBG)),
	)

	row := ui.Row().Style(rowStyles).Role(ui.RoleMenuItem).Label(h.title).OnClick(func() { openHit(h) })
	row.OnPointer(func(e ui.PointerEvent) {
		if e.Kind == ui.PointerMove {
			searchAt.Set(i)
		}
	})
	row.KeepFocus()
	row.Children(func() {
		icon(h.icon, 14, s.TextColor(muted))
		ui.Column().Style(s.Grow(1), s.MinWidth(0), s.Gap(fused)).Children(func() {
			ui.Text(h.title).Style(font(13.5, fg), s.FontWeight(s.Medium), s.SingleLine(true))
			ui.Text(h.path).Style(font(12, muted), s.SingleLine(true))
		})
		if h.label.ID != 0 {
			labelChip(h.label.Name, h.label.Tint)
		}
	})
	return row
}
