#!/usr/bin/env nu
# Renders assets/icon.svg with headless Chrome, which keeps the corners
# transparent (QuickLook fills them white).
use lib.nu repo

cd $repo
let t = mktemp -d
$'<html><body style="margin:0;background:transparent"><img src="file://($repo)/assets/icon.svg" width="1024" height="1024"></body></html>' | save $"($t)/r.html"
^"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --disable-gpu --hide-scrollbars --allow-file-access-from-files --default-background-color=00000000 --window-size=1024,1024 $"--screenshot=($t)/icon.svg.png" $"file://($t)/r.html" err> /dev/null
let png = $"($t)/icon.svg.png"
let set = $"($t)/icon.iconset"
mkdir $set
for s in [16 32 128 256 512] {
  ^sips -z $s $s $png --out $"($set)/icon_($s)x($s).png" | ignore
  ^sips -z ($s * 2) ($s * 2) $png --out $"($set)/icon_($s)x($s)@2x.png" | ignore
}
^iconutil -c icns $set -o assets/icon.icns
^sips -z 256 256 $png --out assets/icon.png | ignore
rm -rf $t
