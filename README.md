<img src="assets/icon.svg" width="64" height="64" alt="">

# SystemV2

Trello-style boards for one person. Native on macOS, drawn with the
[dui](../dui) immediate-mode UI library, stored in one SQLite file.

- **Boards** show as tiles with a live miniature. Drag to reorder.
- **A board** is its lists of cards and nothing else. Cards drag between
  lists, lists drag by their header. Double-click the bare board to add a list
  there, or a list's title to rename it.
- **A card** opens over its board: labels, description, checklist, files,
  comments. Drop images, videos, files or folders on it, or paste them with ⌘V; they're linked where
  they lie, not copied. A pasted image that isn't a file is saved in the app's folder. The first
  image becomes the cover.
- **Search** with ⌘K over cards, comments and file names on every board.
- **Archived** keeps boards, lists and cards put away, to restore or delete.

Every change can be undone with ⌘Z and redone with ⇧⌘Z while the app stays
open. The app comes back to the board and card you left open.

## Run

Needs Odin (see `mise.toml`) dui checked out and built in `../dui`, and
dsql checked out in `../dsql`.

```sh
mise run dev        # unoptimized, on build/dev.db refilled with sample boards
mise run open:main  # optimized, on your real store
```

`mise run app:install` puts `SystemV2.app` in `/Applications`, `systemv2` in
`~/.local/bin` and the agent skill in `~/.agents/skills` and
`~/.claude/skills`; run it again to update. Quit the app first.

Boards live in `~/Library/Application Support/SystemV2/boards.db`. On first
run it imports the old `notes.db` next to it, if there is one: lists and open
tasks become cards, done tasks come over archived. A store from an older build
is brought up to date on open, after a copy to `boards.db.v0.bak`.
`mise run db:seed empty` (or `sample`, `big`, `edge`) refills `build/dev.db`.
`SV2_DB=:memory:` runs on a throwaway database and `SV2_NOW=2026-11-17` pins
the date.

## Command line

`systemv2 COMMAND` reads and changes the same store, for you or an agent:

```sh
systemv2 ls                      # boards and their lists
systemv2 ls Work --json
systemv2 add card Doing "Call the bank"
systemv2 mv "call the bank" Waiting
systemv2 check c12 1
systemv2 attach c12 ~/Desktop/shot.png
systemv2 --help                  # commands; systemv2 add --help for one
```

`skills/systemv2` is an agent skill that points agents to the CLI.

While the app is open, commands go to it over a socket next to the database
(`boards.db.sock`) and show up at once; otherwise they open the store
themselves.

## Keys

| | |
|---|---|
| H J K L | Move the selection |
| Enter | Go into it: a board, a list, a card, a field |
| ⌘K | Search |
| ⌘V | Attach the copied image or files to the open card |
| ⌘Z | Undo: typing in the current field first, then any earlier change |
| ⇧⌘Z or ⌘Y | Redo |
| Esc | Back out: typing, the card, the list, the board; closes search and menus |
| ← → or H L | Step through a card's images and videos in the viewer |

## Code

`src/`, one package:

- `main.odin`: app state, navigation and the frame. `look.odin`: colors,
  spacing, fonts, icons and small widgets. `edit.odin`: text fields.
- `db/`: all SQL ([notes](src/db/AGENTS.md)).
- `model.odin`, `seed.odin`: cached reads of boards, lists and cards, and the
  changes to them.
- `boards.odin` (Boards and Archived), `board.odin`, `card.odin`,
  `viewer.odin`, `search.odin`: the screens. `keys.odin`: keyboard navigation. `files.odin`: attaching and
  opening files. `history.odin`: undo and redo.
- `cli.odin`: the command line and its socket.

`mise run test` runs the db tests. `mise run test:shots` renders each screen hidden with dui's test harness into
`build/shots`.
