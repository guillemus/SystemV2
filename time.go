package main

import (
	"fmt"
	"os"
	"time"
)

// $SV2_NOW (2026-11-15) pins the clock to noon that day, so screenshots stay put.
var pinnedNow int64

func pinNow() {
	if t, err := time.ParseInLocation("2006-01-02", os.Getenv("SV2_NOW"), time.Local); err == nil {
		pinnedNow = t.Add(12 * time.Hour).Unix()
	}
}

// now is in unix seconds.
func now() int64 {
	if pinnedNow != 0 {
		return pinnedNow
	}
	return time.Now().Unix()
}

func dateText(t int64) string {
	return time.Unix(t, 0).Format("Jan 2, 2006")
}

// ago says when t was: "Just now", "2h ago", "Yesterday", "Mon", "Nov 14".
func ago(t int64) string {
	n := now()
	s := n - t
	then, today := time.Unix(t, 0), time.Unix(n, 0)
	day := func(t time.Time) int { return t.Year()*400 + t.YearDay() }
	days := day(today) - day(then)
	switch {
	case s < 60:
		return "Just now"
	case s < 3600:
		return fmt.Sprintf("%dm ago", s/60)
	case days == 0:
		return fmt.Sprintf("%dh ago", s/3600)
	case days == 1:
		return "Yesterday"
	case days < 7 && days > 0:
		return then.Format("Mon")
	case today.Year() != then.Year():
		return then.Format("Jan 2, 2006")
	}
	return then.Format("Jan 2")
}
