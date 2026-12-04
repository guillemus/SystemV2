#!/usr/bin/env nu
# Each screen, rendered hidden by dui's test harness, into build/shots.
use lib.nu repo

cd $repo
mkdir build/shots
let steps = [
  idle "shot:build/shots/today.png"
  "click:@button:Work" idle "shot:build/shots/board.png"
  "click:@tab:Table" idle "shot:build/shots/table.png"
  "click:@tab:Board" "click:@button:Scrollbars everywhere" idle "shot:build/shots/task.png"
  "click:@button:Data model" idle "shot:build/shots/note.png"
  quit
] | str join ";"
with-env {SV2_DB: ":memory:", SV2_SEED: sample, SV2_TODAY: "2026-11-15"} {
  ^./build/systemv2-test --dui-size=1440x900 --dui-clock=virtual $"--dui-do=($steps)"
}
