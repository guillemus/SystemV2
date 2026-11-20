<img src="assets/icon.svg" width="64" height="64" alt="">

# SystemV2

A small notes app for one person. Notes inside notes, a Today list with its
history, a board of lists, and search. Native on macOS, drawn immediate mode
with SDL3's GPU API, stored in one SQLite file.

- **Notes** nest in a tree in the sidebar. `[[title]]` links one note from
  another, and a note shows what links to it.
- **Today** is a list of lines and tasks. Tasks stay on it until they're done;
  past days fold under History, in the order they were written.
- **Boards** are lists of cards, as columns or one table. Cards drag between
  lists; each list scrolls on its own, and the board scrolls sideways with a
  trackpad, Shift and the wheel, or its scrollbar. A card opens as a page with
  its subtasks, notes and log.
- **Search** with ⌘K over tasks, notes and days.

Right-click anything (a note, a board, a list, a card, a line) for what can be
done to it: open, rename, add inside, put on Today, move, delete. Every change
can be undone with ⌘Z and redone with ⇧⌘Z while the app stays open.

## Run

Needs Odin (see `mise.toml`) and SDL3, FreeType and HarfBuzz from Homebrew.

```sh
brew install sdl3 freetype harfbuzz
mise run sqlite     # once: builds the vendored SQLite
./build.sh && ./build/systemv2
```

`mise run install` puts `SystemV2.app` in `/Applications`, `systemv2` in
`~/.local/bin` and the agent skill in `~/.agents/skills` and
`~/.claude/skills`; run it again to update. Quit the app first.

Notes live in `~/Library/Application Support/SystemV2/notes.db`, which starts
empty (`mise run prod`, or `mise run app` for a double-clickable
`build/SystemV2.app` with its icon). `mise run dev` opens `build/dev.db`
instead, filled with sample notes; `mise run db stale` (or `empty`, `big`,
`edge`) refills it with another scenario. `SV2_DB=:memory:` runs on a
throwaway database and `SV2_TODAY=2026-11-07` pins the date.

## Command line

`systemv2 COMMAND` reads and changes the same store, for you or an agent:

```sh
systemv2 ls                      # today, unfiled tasks, boards and lists, pages
systemv2 ls today --json
systemv2 add task "call the bank" --today
systemv2 mv "call the bank" Errands
systemv2 done 87
systemv2 sql "select title from notes where kind = 3 and done = 0"
systemv2 --help                  # commands; systemv2 ls --help for one
```

`skills/systemv2` is an agent skill that points agents to the CLI.

While the app is open, commands go to it over a socket next to the database
(`notes.db.sock`) and show up at once; otherwise they open the store
themselves. The app locks the file while it runs, so a write from anywhere
else fails instead of getting lost.

## Keys

| | |
|---|---|
| ⌘K or / | Search |
| ⌘N or N | New note |
| ⌘Z | Undo: typing in the current field first, then any earlier change |
| ⇧⌘Z or ⌘Y | Redo |
| ⌘1 | Today |
| ⌘← ⌘→ | Back, forward |
| ⌃⌘F | Leave or enter full screen |
| Esc | Close search or a menu, or leave a page |

Today reads as one outline: ↑ ↓ move between rows, Enter splits a row (an
empty task becomes a plain line), ⌫ at the start of a row moves up and on an
empty row deletes it, Tab and ⇧Tab indent, ⌘Enter ticks, ⌥⇧↑ ⌥⇧↓ move a row,
⇧Enter opens a task with the caret in its notes.

Drag across rows, press ⇧↑ ⇧↓ at a row's edge, or ⌘A twice to select several.
Then ⌘C copies them, ⌘X cuts, ⌫ takes them off Today, ⌘Enter ticks them and Esc
lets go. Tasks that live on a board stay there.

Writing: `[ ]` on Today makes a task, `[[` links a note or task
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
- `model.odin`, `db.odin`, `seed.odin`: notes, logs and their storage.
- `app.odin`, `shell.odin`, `today.odin`, `board.odin`, `page.odin`,
  `search.odin`: the screens. `menu.odin`: the right-click menu.
  `move.odin`: moving a task to a list.
- `cli.odin`: the command line and its socket.
- `script.odin`: scripted runs (`SV2_DO`), for screenshots and checks without
  a person. `mise run shot` saves each screen into `build/shots`.
- `control.odin`: drives a running app. Start it with `mise run control`
  (hidden; add `SV2_SHOW=1` to see it), then send it script steps:

  ```sh
  ./build/systemv2 ctl go:board view:table "shot:build/t.png"
  ./build/systemv2 ctl "rclick:640,300" "swheel:-10"   # right-click, Shift+wheel
  ./build/systemv2 ctl state      # where it is, what's focused
  ./build/systemv2 ctl bench:300  # time 300 frames back to back
  ./build/systemv2 ctl mem        # peak memory, glyph atlas use
  ./build/systemv2 ctl quit
  ```

  Each call answers once its steps are done, with how long their frames took.
