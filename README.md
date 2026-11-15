<img src="assets/icon.svg" width="64" height="64" alt="">

# SystemV2

A small notes app for one person, after Obsidian. Everything is a note: a
day's log, a task, a board, a page. Native on macOS, drawn immediate mode with
SDL3's GPU API, stored in one SQLite file.

- **Today** is a daily log. Tasks put on it stay until they're done, and show
  how many days they've carried over. Lines written on the day keep their
  time. Earlier days fold below.
- **Boards** are lists of lists, shown as columns, a list or a table. Cards
  drag between lists.
- **Peek**: clicking a task opens it at the side, with its fields, subtasks
  and log. "Open as page" shows it whole.
- **Notes** nest in a tree, link with `[[title]]`, and show what links to them
  and the files dropped on them.
- **Search** with ⌘K over tasks, notes and days.

## Run

Needs Odin (see `mise.toml`) and SDL3, FreeType and HarfBuzz from Homebrew.

```sh
brew install sdl3 freetype harfbuzz
mise run sqlite     # once: builds the vendored SQLite
./build.sh && ./build/systemv2
```

Notes live in `~/Library/Application Support/SystemV2/notes.db`; the first run
fills it with sample notes. `SV2_DB=:memory:` runs on a throwaway database and
`SV2_TODAY=2026-11-07` pins the date.

## Keys

| | |
|---|---|
| ⌘K or / | Search |
| ⌘N or N | New note |
| ⌘1 | Today |
| ⌘← ⌘→ | Back, forward |
| ⌃⌘F | Leave or enter full screen |
| Esc | Close the menu, peek or page |

Writing: `[ ]` in Today's composer makes a task, `[[` links a note or task
anywhere, `**bold**`, `*italic*`, `` `code` ``, `- ` lists, `> ` quotes and
`# ` headings. ⌘B and ⌘I wrap the selection. Mac text keys work as
everywhere else: ⌥ and ⌘ arrows, ⌥⌫, ⌘⌫, the Control keys (A, E, K, F, B, N,
P, D, H), undo a word at a time.

## Code

`src/`, one package:

- `main.odin`: the loop and the frame. `platform.odin`, `gpu.odin`,
  `draw.odin`: window, input and drawing.
- `font.odin`, `ft_hb.odin`, `text.odin`: shaping and laying out text, rich
  paragraphs included. `edit.odin`: text fields.
- `ui.odin`, `widgets.odin`, `icons.odin`: immediate-mode basics.
- `model.odin`, `db.odin`, `seed.odin`: notes, logs, tags and their storage.
- `app.odin`, `shell.odin`, `today.odin`, `board.odin`, `peek.odin`,
  `page.odin`, `search.odin`, `menus.odin`, `embeds.odin`: the screens.
- `script.odin`: scripted runs (`SV2_DO`), for screenshots and checks without
  a person. `mise run shot` saves each screen into `build/shots`.
- `control.odin`: drives a running app. Start it with `mise run control`
  (hidden; add `SV2_SHOW=1` to see it), then send it script steps:

  ```sh
  ./build/systemv2 ctl go:board view:table "shot:build/t.png"
  ./build/systemv2 ctl state      # where it is, what's focused
  ./build/systemv2 ctl bench:300  # time 300 frames back to back
  ./build/systemv2 ctl mem        # peak memory, glyph atlas use
  ./build/systemv2 ctl quit
  ```

  Each call answers once its steps are done, with how long their frames took.
