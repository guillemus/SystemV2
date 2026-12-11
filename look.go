package main

import (
	_ "embed"
	"strings"

	s "github.com/egoist/mygo/style"
	"github.com/egoist/mygo/ui"

	"systemv2/db"
)

// The look: the SystemV2 theme from the designs, fonts, icons and the small parts every screen
// is made of. Black and white; colour only on labels.

// Spacing says how related two things are: the closer, the more they read as one. Gaps and
// paddings use these and nothing else.
const (
	fused   = 4  // a name and its detail, an icon and its count
	tight   = 8  // parts of one thing
	related = 12 // things in one group
	inset   = 16 // from the edge of a screen or panel to what's in it
	section = 32 // separate groups
)

var (
	bg           = s.Hex("#0a0a0a")
	mutedBG      = s.Hex("#101010")
	cardBG       = s.Hex("#141414")
	cardHover    = s.Hex("#191919")
	popoverBG    = s.Hex("#171717")
	secondaryBG  = s.Hex("#1f1f1f")
	accentBG     = s.Hex("#262626")
	borderColor  = s.Hex("#242424")
	inputColor   = s.Hex("#303030")
	fg           = s.Hex("#ededed")
	muted        = s.Hex("#8a8a8a")
	secondaryFG  = s.Hex("#c9c9c9")
	white        = s.Hex("#ffffff")
	selectionBG  = s.RGBA(0xed, 0xed, 0xed, 60.0/255)
	popShadow    = s.BoxShadow{Y: 16, Blur: 40, Color: s.RGBA(0, 0, 0, 140.0/255)}
	sheetShadow  = s.BoxShadow{Y: 30, Blur: 80, Color: s.RGBA(0, 0, 0, 153.0/255)}
	scrollThumb  = s.RGBA(255, 255, 255, 30.0/255)
	cardShadow   = s.BoxShadow{Y: 1, Color: s.RGBA(0, 0, 0, 90.0/255)}
	invisibleRow = s.RGBA(0, 0, 0, 0)
)

var tints = map[db.Tint]s.Color{
	db.Gray:  s.Hex("#a3a3a3"),
	db.Amber: s.Hex("#f5a524"),
	db.Sky:   s.Hex("#38bdf8"),
	db.Green: s.Hex("#34d399"),
	db.Pink:  s.Hex("#f472b6"),
	db.Red:   s.Hex("#ef4b5a"),
}

var (
	//go:embed assets/fonts/Inter-Regular.ttf
	interRegular []byte
	//go:embed assets/fonts/Inter-Medium.ttf
	interMedium []byte
	//go:embed assets/fonts/Inter-SemiBold.ttf
	interSemiBold []byte
)

func loadFonts() {
	for _, data := range [][]byte{interRegular, interMedium, interSemiBold} {
		ui.RegisterFont(data, "Inter")
	}
}

func theme() *ui.Theme {
	t := *ui.DarkTheme()
	t.Background = bg
	t.Surface = secondaryBG
	t.SurfaceHover = accentBG
	t.SurfacePressed = accentBG
	t.Border = borderColor
	t.BorderStrong = inputColor
	t.Text = fg
	t.TextMuted = muted
	t.Accent = fg
	t.AccentHover = white
	t.AccentPressed = fg
	t.AccentText = bg
	t.Selection = selectionBG
	t.Focus = fg.Alpha(0.5)
	t.Scrollbar = scrollThumb
	t.ScrollbarWidth = 4
	t.Inverse = popoverBG
	t.InverseText = fg
	t.Font = "Inter"
	t.FontSize = 13
	return &t
}

func font(size float32, color s.Color) s.Attr {
	return s.Of(s.FontSize(size), s.TextColor(color))
}

// svg is an icon of the designs: strokes on a 24-unit grid, drawn in the text's color.
func svg(body string, stroke string) *ui.SVG {
	return ui.MustParseSVG([]byte(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="` +
		stroke + `" stroke-linecap="round" stroke-linejoin="round">` + body + `</svg>`))
}

func icon18(body string) *ui.SVG { return svg(body, "1.8") }

const starPath = `m12 3 2.7 5.6 6.1.8-4.5 4.2 1.2 6-5.5-3-5.5 3 1.2-6L3.2 9.4l6.1-.8Z`

var (
	iconSearch     = icon18(`<circle cx="11" cy="11" r="7"/><path d="m20 20-4-4"/>`)
	iconPlus       = icon18(`<path d="M5 12h14M12 5v14"/>`)
	iconPlusBold   = svg(`<path d="M5 12h14M12 5v14"/>`, "2.2")
	iconDots       = icon18(`<circle cx="5" cy="12" r="1"/><circle cx="12" cy="12" r="1"/><circle cx="19" cy="12" r="1"/>`)
	iconBoard      = icon18(`<rect x="3" y="3" width="18" height="18" rx="2"/><path d="M8 7v7M12 7v4M16 7v9"/>`)
	iconComment    = icon18(`<path d="M21 12a8 8 0 0 1-11.6 7.1L4 20l1-4.6A8 8 0 1 1 21 12Z"/>`)
	iconText       = icon18(`<path d="M4 6h16M4 12h16M4 18h10"/>`)
	iconChecklist  = icon18(`<path d="m3 7 2 2 4-4M3 17l2 2 4-4M13 7h8M13 17h8"/>`)
	iconX          = icon18(`<path d="M6 6l12 12M18 6 6 18"/>`)
	iconArchive    = icon18(`<rect x="3" y="4" width="18" height="5" rx="1"/><path d="M5 9v10a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1V9M10 13h4"/>`)
	iconClip       = icon18(`<path d="m21 11-8.5 8.5a5 5 0 0 1-7-7L14 4a3.5 3.5 0 0 1 5 5l-8.5 8.5a2 2 0 0 1-3-3L15 7"/>`)
	iconImage      = icon18(`<rect x="3" y="3" width="18" height="18" rx="2"/><circle cx="9" cy="9" r="2"/><path d="m21 15-5-5L5 21"/>`)
	iconVideo      = icon18(`<rect x="2" y="5" width="14" height="14" rx="2"/><path d="m16 10 6-3v10l-6-3"/>`)
	iconFolder     = icon18(`<path d="M3 6a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z"/>`)
	iconFile       = icon18(`<path d="M14 3H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V9Z"/><path d="M14 3v6h6"/>`)
	iconPlay       = icon18(`<path d="M8 5v14l11-7Z" fill="currentColor"/>`)
	iconBack       = icon18(`<path d="m15 18-6-6 6-6"/>`)
	iconNext       = icon18(`<path d="m9 18 6-6-6-6"/>`)
	iconPencil     = icon18(`<path d="M4 20h4L19 9l-4-4L4 16Z"/>`)
	iconCheck      = svg(`<path d="m5 12 5 5 9-10"/>`, "2.6")
	iconTrash      = icon18(`<path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13"/>`)
	iconFinder     = icon18(`<path d="M14 4h6v6M20 4l-9 9M18 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h5"/>`)
	iconRestore    = icon18(`<path d="M3 12a9 9 0 1 0 3-6.7L3 8M3 3v5h5"/>`)
	iconLink       = icon18(`<path d="M10 14a4 4 0 0 0 6 0l3-3a4 4 0 0 0-6-6l-1 1M14 10a4 4 0 0 0-6 0l-3 3a4 4 0 0 0 6 6l1-1"/>`)
	iconDownload   = icon18(`<path d="M12 4v11M7 11l5 5 5-5M5 20h14"/>`)
	iconStar       = icon18(`<path d="` + starPath + `"/>`)
	iconStarFilled = icon18(`<path d="` + starPath + `" fill="currentColor"/>`)
)

func fileIcon(k db.FileKind) *ui.SVG {
	switch k {
	case db.Image:
		return iconImage
	case db.Video:
		return iconVideo
	case db.Folder:
		return iconFolder
	}
	return iconFile
}

// The logo: the app icon's mark on its light tile.
const logoMark = `M81 75 L205 75 A6 6 0 0 1 211 81 L211 132 A6 6 0 0 1 205 138 L195 138 A6 6 0 0 1 189 132 L189 103 A6 6 0 0 0 183 97 L103 97 A6 6 0 0 0 97 103 L97 183 A6 6 0 0 0 103 189 L132 189 A6 6 0 0 1 138 195 L138 205 A6 6 0 0 1 132 211 L81 211 A6 6 0 0 1 75 205 L75 81 A6 6 0 0 1 81 75 Z`

var logoSVG = ui.MustParseSVG([]byte(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 400"><rect width="400" height="400" rx="92" fill="#F3F3F1"/><g fill="#111318"><path d="` +
	logoMark + `"/><path d="` + logoMark + `" transform="rotate(180 200 200)"/><rect x="160" y="160" width="80" height="80" rx="6"/></g></svg>`))

func logo(size float32) {
	ui.Image(logoSVG).Style(s.Width(size), s.Height(size), s.NoShrink(true))
}

func icon(i *ui.SVG, size float32, attrs ...s.Attr) ui.Element {
	return ui.Icon(i).Style(s.Width(size), s.Height(size), s.NoShrink(true)).Style(attrs...)
}

var (
	centered   = s.Of(s.Align(s.Center), s.Justify(s.Center))
	clickable  = s.Of(s.Cursor(s.CursorPointer))
	hoverMuted = s.Of(s.TextColor(muted), s.Hover(s.TextColor(fg)))
)

// iconButton is a square button with an icon in its middle.
func iconButton(i *ui.SVG, box, size float32, label string, onClick func()) ui.Element {
	boxStyles := s.Of(
		s.Width(box), s.Height(box), s.NoShrink(true), s.Radius(6),
		centered, clickable, hoverMuted, s.Hover(s.Background(accentBG)),
	)

	el := ui.Box().Style(boxStyles).Role(ui.RoleButton).Label(label)
	if onClick != nil {
		el.OnClick(onClick)
	}
	el.Children(func() { icon(i, size) })
	return el
}

// button is secondary, or primary for the one that commits.
func button(label string, i *ui.SVG, primary bool, onClick func()) ui.Element {
	rowStyles := s.Of(
		s.Height(30), s.NoShrink(true), s.Padding(0, related), s.Gap(tight),
		centered, s.Radius(7), clickable, s.FontSize(13),
	)
	secondaryStyles := s.Of(
		s.Background(secondaryBG), s.TextColor(secondaryFG),
		s.FontWeight(s.Medium), s.Hover(s.Background(accentBG)),
	)
	primaryStyles := s.Of(
		s.Background(fg), s.TextColor(bg),
		s.FontWeight(s.Semibold), s.Hover(s.Background(white)),
	)
	look := secondaryStyles
	if primary {
		look = primaryStyles
	}

	el := ui.Row().Style(rowStyles, look).Role(ui.RoleButton).Label(label).OnClick(onClick)
	el.Children(func() {
		if i != nil {
			icon(i, 14)
		}
		ui.Text(label).Style(s.SingleLine(true))
	})
	return el
}

// labelChip is a card's label: its name on its colour.
func labelChip(name string, tint db.Tint) {
	textStyles := s.Of(font(11, bg), s.FontWeight(s.Semibold), s.LineHeight(1), s.SingleLine(true))

	ui.Box().Style(s.Padding(fused, tight), s.Radius(4), s.Background(tints[tint])).Children(func() {
		ui.Text(name).Style(textStyles)
	})
}

// badge is an icon and a count under a card's title.
func badge(i *ui.SVG, text string) {
	ui.Row().Style(s.Gap(fused), s.Align(s.Center), s.TextColor(muted)).Children(func() {
		icon(i, 14)
		if text != "" {
			ui.Text(text).Style(s.FontSize(12))
		}
	})
}

// checkbox is a 16px box, white with a tick when on.
func checkbox(on func() bool, onClick func()) ui.Element {
	boxStyles := s.Of(
		s.Width(16), s.Height(16), s.NoShrink(true), s.Radius(4),
		centered, clickable, s.TextColor(bg),
	)
	onStyles := s.Of(s.Background(fg), s.BorderWidth(0))
	offStyles := s.Of(
		s.Background(invisibleRow), s.BorderWidth(1.5),
		s.BorderColor(inputColor), s.Hover(s.BorderColor(muted)),
	)
	lookStyles := s.Dynamic(func() s.Attr {
		if on() {
			return onStyles
		}
		return offStyles
	})
	name := func() string {
		if on() {
			return "Done"
		}
		return "Not done"
	}

	el := ui.Box().Style(boxStyles, lookStyles).Role(ui.RoleCheckBox).Label(name).OnClick(onClick)
	el.Children(func() {
		ui.Show(on, func() { icon(iconCheck, 12) })
	})
	return el
}

// keyHint is a key cap, as in the search pill.
func keyHint(label string) {
	ui.Box().Style(s.Padding(fused), s.Radius(4), s.Background(secondaryBG)).Children(func() {
		ui.Text(label).Style(font(11, muted), s.FontWeight(s.Medium), s.LineHeight(1.2))
	})
}

// addRow is a quiet "+ label" row.
func addRow(label string, onClick func()) ui.Element {
	rowStyles := s.Of(
		s.Height(32), s.NoShrink(true), s.Padding(0, tight), s.Gap(tight), s.Align(s.Center),
		s.Radius(7), clickable, hoverMuted, s.FontSize(13),
		s.Hover(s.Background(accentBG.Alpha(0.6))),
	)

	el := ui.Row().Style(rowStyles).Role(ui.RoleButton).Label(label).OnClick(onClick)
	el.Children(func() {
		ui.Box().Style(s.Width(16), s.Align(s.Center)).Children(func() { icon(iconPlus, 14) })
		ui.Text(label)
	})
	return el
}

// sectionLabel is an uppercase group heading, as search has.
func sectionLabel(label string) {
	ui.Box().Style(s.Padding(tight, tight, tight, inset)).Children(func() {
		ui.Text(strings.ToUpper(label)).Style(font(11, muted), s.FontWeight(s.Semibold))
	})
}

// ringed draws the keyboard's selection around an element and scrolls it into view.
func ringed(e ui.Element, on func() bool) {
	ringStyles := s.When(on, s.BorderWidth(1.5), s.BorderColor(fg))

	e.Style(ringStyles)
	reveal(e, on)
}

var menuPanel = s.Of(s.Background(popoverBG), s.BorderWidth(1), s.BorderColor(borderColor), s.Radius(10),
	s.Shadow(popShadow), s.Padding(fused), s.MinWidth(200))

var menuRow = s.Of(s.Height(30), s.Padding(0, tight), s.Radius(6), s.FontSize(13), s.TextColor(secondaryFG))

func menuStyle(m *ui.Menu) {
	m.Style(menuPanel)
	m.ItemStyle(menuRow)
}

// contextMenu gives el a menu of the app's look.
func contextMenu(el ui.Element, build func(m *ui.Menu)) {
	el.ContextMenu(func(m *ui.Menu) {
		menuStyle(m)
		build(m)
	})
}
