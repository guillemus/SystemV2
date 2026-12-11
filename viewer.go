package main

import (
	"fmt"
	"slices"
	"time"

	s "github.com/egoist/mygo/style"
	"github.com/egoist/mygo/ui"

	"systemv2/db"
)

// The viewer: a preview of a card's images over it, ← → stepping through its images and
// videos. A video plays in the app macOS picks.

const (
	viewerTop    = 56
	viewerBottom = 130
	viewerSide   = 120
	viewerPixels = 2880
)

func viewerIndex() (i int64, media []int64, at int) {
	i = viewing.Peek()
	media = mediaOf(file(i).Card)
	return i, media, max(slices.Index(media, i), 0)
}

func viewerStep(by int) {
	if viewing.Peek() == 0 {
		return
	}
	_, media, at := viewerIndex()
	if k := at + by; k >= 0 && k < len(media) {
		viewing.Set(media[k])
	}
}

// Deleting shows the file next to it, if the card has one.
func viewerDelete() {
	i, _, at := viewerIndex()
	if i == 0 {
		return
	}
	c := file(i).Card
	deleteFile(i)
	rest := mediaOf(c)
	next := int64(0)
	if len(rest) > 0 {
		next = rest[min(at, len(rest)-1)]
	}
	viewing.Set(next)
}

func downloadFile(i int64) {
	message := "Saved to Downloads"
	if err := download(i); err != nil {
		message = "Couldn't save to Downloads"
	}
	toast(message, 2*time.Second)
}

func viewerOverlay() {
	scrimStyles := s.Of(
		s.Position(s.Absolute), s.Top(0), s.Left(0), s.Width(s.Fill), s.Height(s.Fill),
		s.LineHeight(1.3), s.TextColor(fg), s.Background(s.RGBA(0, 0, 0, 242.0/255)), scrimMotion,
	)

	// It may go from under the viewer: undone, or by the CLI.
	ui.Watch(func() bool {
		i := viewing.Get()
		return i != 0 && file(i).ID == 0
	}, func(gone, _ bool) {
		if gone {
			viewing.Set(0)
		}
	})

	ui.Show(func() bool { return viewing.Get() != 0 }, func() {
		ui.Overlay(func() {
			ui.Box().Style(scrimStyles).OnClick(func() { viewing.Set(0) }).Children(func() {
				ui.DynamicOn(viewing.Get, func(i int64) {
					if i != 0 {
						viewerFile(i)
					}
				})
			})
		})
	})
}

func viewerFile(i int64) {
	size := ui.Current().Size()

	topStyles := s.Of(
		s.Width(s.Fill), s.Height(viewerTop), s.NoShrink(true),
		s.Padding(0, inset), s.Align(s.Center), s.Justify(s.End),
	)

	// What's watched may be gone a moment before the viewer is.
	media := func() []int64 { return mediaOf(file(i).Card) }
	position := func() int { return max(slices.Index(media(), i), 0) }
	kind := ui.Untrack(func() db.FileKind { return file(i).Kind })

	ui.Column().Style(s.Width(s.Fill), s.Height(s.Fill)).
		Role(ui.RoleDialog).Label(func() string { return file(i).Name }).
		Children(func() {
			ui.Row().DragWindow().Style(topStyles).Children(func() {
				iconButton(iconX, 30, 14, "Close", func() { viewing.Set(0) }).Style(s.Background(secondaryBG))
			})
			viewerPicture(i, kind, size)
			viewerFoot(i, kind, position, func() int { return len(media()) })
		})

	round := func(i *ui.SVG, label string, by int, at s.Attr) {
		buttonStyles := s.Of(
			s.Position(s.Absolute), at, s.Top(func() float32 { return size.Get().Height/2 - 19 }),
			s.Width(38), s.Height(38), s.Radius(19), centered,
			s.Background(secondaryBG), s.Hover(s.Background(accentBG)), clickable,
		)

		ui.Box().Style(buttonStyles).Role(ui.RoleButton).Label(label).
			OnClick(func() { viewerStep(by) }).
			Children(func() { icon(i, 16) })
	}
	ui.Show(func() bool { return position() > 0 }, func() { round(iconBack, "Previous", -1, s.Left(48)) })
	ui.Show(func() bool { return position() < len(media())-1 }, func() { round(iconNext, "Next", 1, s.Right(48)) })
}

// A click around the picture closes the preview.
func viewerPicture(i int64, kind db.FileKind, window ui.Reader[ui.Size]) {
	path := func() string {
		if kind == db.Video {
			return videoThumb(i)
		}
		return file(i).Path
	}
	// As large as fits, never larger than it is.
	dimensions := func() (w, h float32) {
		room := window.Get()
		w, h = room.Width-2*viewerSide, room.Height-viewerTop-viewerBottom
		if p := path(); p != "" {
			if x := pictureOf(p, viewerPixels); x != nil && x.w > 0 && x.h > 0 {
				scale := min(1, w/float32(x.w), h/float32(x.h))
				return float32(x.w) * scale, float32(x.h) * scale
			}
		}
		return w, h
	}

	stageStyles := s.Of(s.Width(s.Fill), s.Grow(1), s.MinHeight(0), centered)
	pictureStyles := s.Of(
		s.NoShrink(true), centered,
		s.Width(func() float32 { w, _ := dimensions(); return w }),
		s.Height(func() float32 { _, h := dimensions(); return h }),
	)
	coverStyles := s.Of(
		s.Position(s.Absolute), s.Top(0), s.Left(0), s.Width(s.Fill), s.Height(s.Fill),
	)
	playStyles := s.Of(
		s.Width(64), s.Height(64), s.Radius(32), centered,
		s.Background(s.RGBA(0, 0, 0, 150.0/255)), s.TextColor(white),
	)

	ui.Box().Style(stageStyles).Label("Close preview").
		OnClick(func() { viewing.Set(0) }).Children(func() {
		picture := ui.Box().Style(pictureStyles).
			Label(func() string { return file(i).Name }).OnClick(func() {})
		if kind == db.Video {
			picture.Style(clickable).Role(ui.RoleButton).Label("Play").OnClick(func() { run("open", file(i).Path) })
		}
		picture.Children(func() {
			ui.Image(func() ui.ImageSource { return bitmap(path(), viewerPixels) }).Fit(ui.Contain).
				Style(coverStyles)
			if kind == db.Video {
				ui.Box().Style(playStyles).Children(func() { icon(iconPlay, 26) })
			}
		})
	})
}

// The file's name, what it is, and what can be done with it.
func viewerFoot(i int64, kind db.FileKind, position, count func() int) {
	footStyles := s.Of(
		s.Width(s.Fill), s.Height(viewerBottom), s.NoShrink(true), centered, s.Gap(tight),
	)
	nameStyles := s.Of(
		font(17, fg), s.FontWeight(s.Semibold), s.SingleLine(true), s.MaxWidth(700),
	)

	ui.Column().Style(footStyles).OnClick(func() {}).Children(func() {
		ui.Text(func() string { return file(i).Name }).Style(nameStyles)
		ui.Text(func() string {
			f := file(i)
			meta := fmt.Sprintf("Added %s · %s", dateText(f.Added), sizeText(f.Size))
			if f.Kind == db.Image && f.W > 0 {
				meta += fmt.Sprintf(" · %d×%d", f.W, f.H)
			}
			if n := count(); n > 1 {
				meta += fmt.Sprintf(" · %d of %d", position()+1, n)
			}
			return meta
		}).Style(font(12.5, muted))
		ui.Row().Style(s.Gap(tight), s.Align(s.Center)).Children(func() {
			button("Reveal in Finder", iconFinder, false, func() { revealFile(i) })
			button("Download", iconDownload, false, func() { downloadFile(i) })
			if kind == db.Image {
				cover := func() bool { return card(file(i).Card).Cover == i }
				ui.Show(cover, func() {
					button("Remove cover", iconImage, false, func() { toggleCover(file(i).Card, i) })
				}, func() {
					button("Make cover", iconImage, false, func() { toggleCover(file(i).Card, i) })
				})
			}
			button("Delete", iconTrash, false, viewerDelete)
		})
	})
}
