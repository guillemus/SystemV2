## db

All SQL lives here; the app calls typed procs, named noun first (`card_delete`). They run it with
dsql (`~/projects/dsql`) on `conn`. One file per table; uppercase keywords, explicit columns.
Procs return dsql's `Error`.

## Schema

`schema.sql` is the current schema. `schema.odin` has a struct per table, column for column.

To change it, edit both and append a step to `migrations` in `migrate.odin`. Never edit a shipped
step.

No `ON DELETE CASCADE` or schema triggers: delete children explicitly, in the parent's `*_delete`.

## Undo

`history.odin` makes temporary triggers that log the inverse of every change. A new table that
undo should cover goes in `TRACKED`.
