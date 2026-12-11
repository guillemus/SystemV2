## db

All SQL lives here; the app calls typed methods on `DB`. Uppercase keywords, explicit columns.

## Schema

`schema.sql` is the current schema. `rows.go` has a struct per table.

To change it, edit both and append a step to `migrations` in `migrate.go`. Never edit a shipped
step.

No `ON DELETE CASCADE` or schema triggers: delete children explicitly, with the parent.

## Undo

`history.go` makes temporary triggers that log the inverse of every change. A new table that
undo should cover goes in `tracked`.
