#!/bin/sh
# Builds build/systemv2 (or with "debug", build/systemv2-debug).
set -e
cd "$(dirname "$0")"
FLAGS="-extra-linker-flags:-L/opt/homebrew/opt/sdl3/lib -L/opt/homebrew/opt/freetype/lib -L/opt/homebrew/opt/harfbuzz/lib"
if [ "$1" = debug ]; then odin build src -out:build/systemv2-debug -debug "$FLAGS"; else odin build src -out:build/systemv2 -o:speed "$FLAGS"; fi
