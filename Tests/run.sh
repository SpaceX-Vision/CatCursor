#!/bin/zsh
set -eu
cd "${0:A:h}/.."
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

xcrun swiftc Native/Animation.swift Tests/AnimationTests.swift -o "$stage/animation"
"$stage/animation"
xcrun swiftc -O Native/{Animation,PetDrawing,Yarn}.swift Tests/RenderingTests.swift -o "$stage/rendering"
"$stage/rendering"

app="dist/猫猫光标.app"
codesign --verify --strict "$app"
if otool -L "$app/Contents/MacOS/CatCursor" | grep -Eq 'WebKit|JavaScriptCore' ||
    find "$app" \( -name '*.js' -o -name '*.html' \) | grep -q .; then
    echo "Unexpected web dependency in macOS app" >&2
    exit 1
fi
