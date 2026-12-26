#!/bin/zsh
set -eu
cd "${0:A:h}"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
app="$stage/猫猫光标.app"
icons="$stage/AppIcon.iconset"
mkdir -p "$app/Contents/"{MacOS,Resources} "$icons" dist
cp -R Assets/Poses LICENSE "$app/Contents/Resources/"
cp Info.plist "$app/Contents/"

# Use Xcode for the layered icon even if xcode-select points to Command Line Tools.
# Keep the rest of the build on the selected SDK.
developer=${DEVELOPER_DIR:-$(xcode-select -p)}
if [[ "$developer" == *.app ]]; then developer="$developer/Contents/Developer"; fi
if [[ -z ${DEVELOPER_DIR:-} && ! -x "$developer/usr/bin/actool" && -d /Applications/Xcode.app ]]; then
    developer=/Applications/Xcode.app/Contents/Developer
fi
if [[ -x "$developer/usr/bin/actool" ]] && \
    DEVELOPER_DIR="$developer" xcrun xcodebuild -version | awk '/^Xcode / {ok = $2+0 >= 26} END {exit !ok}'; then
    mkdir -p "$stage/AppIcon.icon/Assets"
    cp Assets/icon.json "$stage/AppIcon.icon/"
    cp Assets/AppIcon.png "$stage/AppIcon.icon/Assets/"
    DEVELOPER_DIR="$developer" xcrun actool "$stage/AppIcon.icon" \
        --app-icon AppIcon --compile "$app/Contents/Resources" --platform macosx \
        --minimum-deployment-target 14.0 --target-device mac \
        --output-partial-info-plist "$stage/icon.plist" --output-format human-readable-text
    plutil -insert CFBundleIconName -string AppIcon "$app/Contents/Info.plist"
else
    xcrun swift Assets/iconset.swift Assets/AppIcon.png "$icons"
    iconutil -c icns "$icons" -o "$app/Contents/Resources/AppIcon.icns"
fi
arch=$(uname -m)
xcrun swiftc -O -target "$arch-apple-macosx14.0" main.swift Settings.swift Native/*.swift -o "$app/Contents/MacOS/CatCursor"
strip -x "$app/Contents/MacOS/CatCursor"
xattr -cr "$app"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto -c -k --norsrc --noextattr --keepParent "$app" "$stage/CatCursor.zip"
mv "$stage/CatCursor.zip" "dist/CatCursor-macOS-$arch.zip"
# ditto merges directories. Remove resources left by older web builds and other SDKs.
rm -f "dist/猫猫光标.app/Contents/Resources/"{Assets.car,index.html,cat.js,yarn.js,desktop.js}
ditto --norsrc --noextattr "$app" "dist/猫猫光标.app"
codesign --verify "dist/猫猫光标.app"
