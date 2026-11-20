---
name: systemv2
description: Read and change the user's notes, tasks, Today list and boards in SystemV2 with the `systemv2` CLI. Use when the user mentions SystemV2, their notes, todos, tasks, today, boards or pages, or asks to add, log, tick, move or find something in them.
---

`systemv2` is a CLI on the user's PATH for their SystemV2 notes app. It works whether the app is open or not; changes show in the app at once.

- `systemv2 --help` lists commands; `systemv2 COMMAND --help` explains one.
- Start with `systemv2 ls` for an overview, or `systemv2 ls today`.
- Once you know a note's id, use it instead of its title: titles can match several notes.
- Add `--json` when you need to parse the output.
- Don't run `seed` or `ctl`; they're for development.
