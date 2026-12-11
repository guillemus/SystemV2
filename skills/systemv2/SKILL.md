---
name: systemv2
description: Read and change the user's boards, lists and cards in SystemV2 with the `systemv2` CLI. Use when the user mentions SystemV2, their boards, cards, todos or tasks, or asks to add, move, check off, label, attach or find something in them.
---

`systemv2` is a CLI on the user's PATH for their SystemV2 boards app (Trello-style: boards of lists of cards). It works whether the app is open or not; changes show in the app at once.

- `systemv2 --help` lists commands; `systemv2 COMMAND --help` explains one.
- Start with `systemv2 ls` for the boards, then `systemv2 ls BOARD`.
- Once you know a ref (`b12`, `l12`, `c12`), use it instead of a title: titles can match several rows.
- The app's "Copy reference" pastes as `SystemV2 card c12 "…"`. `systemv2 show` takes any of those refs, also `i12` (checklist item) and `e12` (comment).
- Add `--json` when you need to parse the output.
- Don't run `seed`; it's for development.
