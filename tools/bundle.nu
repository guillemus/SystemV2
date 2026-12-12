#!/usr/bin/env nu
use lib.nu repo

def main [binary = "build/systemv2"] {
  cd $repo
  let bundle = "build/SystemV2.app"
  let contents = $"($bundle)/Contents"

  rm -rf $bundle
  mkdir $"($contents)/MacOS" $"($contents)/Resources"
  cp assets/Info.plist $"($contents)/Info.plist"
  cp assets/icon.icns $"($contents)/Resources/icon.icns"
  cp $binary $"($contents)/MacOS/systemv2"

  ^codesign --force --sign - $bundle
  ^codesign --verify --strict $bundle

  print $"bundled ($bundle)"
}
