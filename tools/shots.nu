#!/usr/bin/env nu
# Each screen, rendered hidden by dui's test harness, into build/shots.
use lib.nu repo

cd $repo
mkdir build/shots
let steps = [
  idle "shot:build/shots/boards.png"
  "rclick:@link:Work" idle "shot:build/shots/board-menu.png" "key:escape"
  "click:@link:Work" idle "shot:build/shots/board.png"
  "rclick:@button:Scrollbars everywhere" idle "shot:build/shots/card-menu.png" "key:escape"
  "click:@button:Scrollbars everywhere" idle "shot:build/shots/card.png"
  "click:@button:Labels" idle "shot:build/shots/labels.png" "key:escape" "key:escape"
  "key:cmd+k" idle "shot:build/shots/search-empty.png"
  "type:scroll" idle "shot:build/shots/search.png"
  "type:zzz" idle "shot:build/shots/search-none.png" "key:escape"
  "click:@link:Boards" "click:@link:Archived" idle "shot:build/shots/archived.png"
  quit
] | str join ";"
with-env {SV2_DB: ":memory:", SV2_SEED: sample, SV2_NOW: "2026-11-17"} {
  ^./build/systemv2-test --dui-size=1440x900 --dui-clock=virtual $"--dui-do=($steps)"
}
