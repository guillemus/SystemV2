// SystemV2: one person's Trello-style boards. Boards of lists of cards, a card opening over its
// board, search over everything. Drawn with MyGo's native UI and kept in one SQLite file. Given
// a command it's the CLI instead (cli.go).
package main

import (
	"fmt"
	"os"
	"strconv"
	"strings"
	"time"

	"github.com/egoist/mygo"
	"github.com/egoist/mygo/ui"

	"systemv2/db"
)

func main() {
	pinNow()
	if len(os.Args) > 1 {
		os.Exit(cliMain(os.Args[1:]))
	}

	// Commands wait for the window.
	ready := make(chan struct{})
	stop, err := serve(func(fn func()) {
		<-ready
		done := make(chan struct{})
		app.window.Update(func() {
			fn()
			close(done)
		})
		<-done
	})
	if err != nil {
		fmt.Fprintln(os.Stderr, "systemv2:", err)
		os.Exit(1)
	}
	if err := storeOpen(2 * time.Second); err != nil {
		stop()
		fmt.Fprintf(os.Stderr, "systemv2: can't open %s: %v\n", db.Path(), err)
		os.Exit(1)
	}
	restorePlace()
	historyStart()
	loadFonts()

	mygo.App.WhenReady(func() {
		mygo.App.SetMenu(mygo.NewMenu([]*mygo.MenuItem{
			{Role: mygo.RoleAppMenu},
			{Role: mygo.RoleEditMenu},
			{Role: mygo.RoleWindowMenu},
		}))
		app.window = mygo.NewWindow(windowOptions())
		close(ready)
	})
	err = mygo.App.Run()
	stop()
	base.Close()
	if err != nil {
		fmt.Fprintln(os.Stderr, "systemv2:", err)
		os.Exit(1)
	}
}

func windowOptions() mygo.WindowOptions {
	o := mygo.WindowOptions{
		Title:                "SystemV2",
		Width:                1440,
		Height:               900,
		MinWidth:             900,
		MinHeight:            560,
		Maximized:            true,
		TitleBarStyle:        mygo.TitleBarHiddenInset,
		TrafficLightPosition: &mygo.Point{X: 18, Y: 19},
		Content:              ui.View(view),
	}
	// $SV2_SIZE (1200x800) fixes the window.
	if w, h, ok := strings.Cut(os.Getenv("SV2_SIZE"), "x"); ok {
		width, werr := strconv.Atoi(w)
		height, herr := strconv.Atoi(h)
		if werr == nil && herr == nil {
			o.Width, o.Height, o.Maximized = width, height, false
		}
	}
	return o
}
