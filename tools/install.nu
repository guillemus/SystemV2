#!/usr/bin/env nu
use lib.nu repo

cd $repo
let apps = $env.INSTALL_APPS? | default /Applications
let bin = $env.INSTALL_BIN? | default $"($env.HOME)/.local/bin"
let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

mkdir $apps $bin
let target = $"($apps)/SystemV2.app"
let staged = $"($apps)/.SystemV2.app.new"
let old = $"($apps)/.SystemV2.app.old"

rm -rf $staged $old
^ditto $"build/darwin-(^go env GOARCH | str trim)/SystemV2.app" $staged
if ($target | path exists) { mv $target $old }

mv $staged $target
rm -rf $old

^ln -sfn $"($target)/Contents/MacOS/SystemV2" $"($bin)/systemv2"
^$lsregister -f $target

let agents = $"($env.HOME)/.agents/skills"
let claude = $"($env.HOME)/.claude/skills"
mkdir $agents $claude
^ln -sfn $"($repo)/skills/systemv2" $"($agents)/systemv2"
^ln -sfn $"($agents)/systemv2" $"($claude)/systemv2"

print $"installed ($target)"
print $"linked ($bin)/systemv2 and the systemv2 skill"
if $bin not-in $env.PATH { print $"add ($bin) to your PATH" }
