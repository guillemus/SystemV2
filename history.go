package main

import "slices"

// Undo and redo while the app stays open. The database logs how to take back each change
// (db/history.go); a step is what one event changed, and typing in one field makes one step,
// not one per key.

const historyLimit = 200

type step struct {
	from, to      int64  // log entries
	run           string // what a run of changes belongs to, as the field typed in
	before, after Place
}

var history struct {
	on         bool
	pending    bool
	undo, redo []step
	mark       int64 // the log as of the last commit
	at         Place // where that was
}

func historyStart() {
	base.StartHistory()
	history.on = true
	history.undo, history.redo = nil, nil
	history.mark = 0
	history.at = at.Peek()
}

// historyPend makes a step of whatever this event changed, once it is done.
func historyPend() {
	if history.on && !history.pending && post != nil {
		history.pending = true
		post(func() {
			history.pending = false
			commit(pickRun())
		})
	}
}

// historyMoved notes where the app went: navigating alone logs nothing, and undoing the next
// change comes back here.
func historyMoved() {
	if history.on && base.Mark() <= history.mark {
		history.at = at.Peek()
	}
}

func dropSteps(steps *[]step) {
	for _, s := range *steps {
		base.DropSteps(s.from, s.to)
	}
	*steps = nil
}

// commit makes a step of what changed since the last one. Changes with the same run join it.
func commit(run string) {
	if !history.on {
		return
	}
	top := base.Mark()
	if top <= history.mark {
		history.at = at.Peek()
		return
	}
	n := len(history.undo)
	if run != "" && n > 0 && history.undo[n-1].run == run && len(history.redo) == 0 {
		last := &history.undo[n-1]
		base.MergeSteps(last.from, last.to)
		last.to = base.Mark()
		last.after = at.Peek()
	} else {
		dropSteps(&history.redo)
		history.undo = append(history.undo, step{history.mark + 1, top, run, history.at, at.Peek()})
		if len(history.undo) > historyLimit {
			base.DropSteps(history.undo[0].from, history.undo[0].to)
			history.undo = slices.Delete(history.undo, 0, 1)
		}
	}
	history.mark = base.Mark()
	history.at = at.Peek()
}

// endRun stops a typing run once its field loses focus.
func endRun() {
	if n := len(history.undo); n > 0 {
		history.undo[n-1].run = ""
	}
}

// cancelRun takes back the latest step if it belongs to run, leaving nothing to redo.
func cancelRun(run string) {
	commit(run)
	n := len(history.undo)
	if n == 0 || history.undo[n-1].run != run {
		return
	}
	s := history.undo[n-1]
	history.undo = history.undo[:n-1]
	from, to, err := base.ApplyStep(s.from, s.to)
	changed()
	if err != nil {
		return
	}
	base.DropSteps(from, to)
	history.mark = base.Mark()
}

func historyStep(from, to *[]step, undoing bool) {
	pickDrop()
	commit("")
	n := len(*from)
	if n == 0 {
		return
	}
	s := (*from)[n-1]
	*from = (*from)[:n-1]
	newFrom, newTo, err := base.ApplyStep(s.from, s.to)
	if err != nil {
		changed()
		return
	}
	*to = append(*to, step{newFrom, newTo, "", s.before, s.after})
	history.mark = base.Mark()
	changed()
	p := s.after
	if undoing {
		p = s.before
	}
	setPlace(p, false)
	history.at = at.Peek()
	blur()
}

func undo() { historyStep(&history.undo, &history.redo, true) }
func redo() { historyStep(&history.redo, &history.undo, false) }
