package main

import (
	"slices"

	"github.com/egoist/mygo/ui"
)

// Dragging boards, lists and checklist items into another order, which shows as they go.

type dragged[T comparable] struct{ item T }

type reorder[T comparable] struct {
	stored  func() []T
	move    func(item T, index int)
	preview *ui.Signal[[]T] // nil while nothing is dragged
}

func newReorder[T comparable](stored func() []T, move func(T, int)) *reorder[T] {
	return &reorder[T]{stored, move, ui.NewSignalFunc[[]T](nil, nil)}
}

// items are in the order to show.
func (r *reorder[T]) items() []T {
	if p := r.preview.Get(); p != nil {
		return p
	}
	return r.stored()
}

// MyGo ends a drag before it delivers the drop, which still needs what the drag was showing.
func afterDrop(fn func()) { post(fn) }

// item makes el, showing item, something to drag and a place to drag to.
func (r *reorder[T]) item(el ui.Element, item T) {
	el.Drag(dragged[T]{item}).
		OnDragging(func(on bool) {
			if !on {
				afterDrop(func() { r.preview.Set(nil) })
			}
		}).
		OnDragMissed(func(ui.Point) { r.drop(item) }).
		OnDragMove(func(v dragged[T], _ ui.Point) { r.over(v.item, item) }).
		OnDrop(func(v dragged[T], _ ui.Point) { r.drop(v.item) })
}

// room makes el, holding the items, take a drop between them.
func (r *reorder[T]) room(el ui.Element) {
	el.OnDrop(func(v dragged[T], _ ui.Point) { r.drop(v.item) })
}

func (r *reorder[T]) over(moving, target T) {
	order := slices.Clone(r.preview.Peek())
	if order == nil {
		order = slices.Clone(ui.Untrack(r.stored))
	}
	from, to := slices.Index(order, moving), slices.Index(order, target)
	if from < 0 || to < 0 || from == to {
		return
	}
	order = slices.Insert(slices.Delete(order, from, from+1), to, moving)
	r.preview.Set(order)
}

func (r *reorder[T]) drop(item T) {
	order := r.preview.Peek()
	if order == nil {
		return
	}
	to := slices.Index(order, item)
	stored := ui.Untrack(r.stored)
	r.preview.Set(nil)
	if to >= 0 && to != slices.Index(stored, item) {
		r.move(item, to)
	}
}
