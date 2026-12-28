#!/bin/bash
# Makes the download for other people: build/Afterglow.dmg, for Apple silicon and Intel.
# Signed without a certificate, because a personal one would put its owner's email address inside the app.
set -euo pipefail
cd "$(dirname "$0")"
out=build/release; app="$out/Afterglow.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build
cp Info.plist "$app/Contents/"; cp Assets/AppIcon.icns "$app/Contents/Resources/"
jobs=()
for a in arm64 x86_64; do swiftc -O -swift-version 5 -target $a-apple-macos15 -parse-as-library -file-prefix-map "$PWD=." Sources/*.swift -o "build/Afterglow-$a" & jobs+=($!); done
for j in "${jobs[@]}"; do wait "$j"; done
lipo -create build/Afterglow-arm64 build/Afterglow-x86_64 -output "$app/Contents/MacOS/Afterglow"
strip -Sx "$app/Contents/MacOS/Afterglow"
codesign --force --sign - "$app"; codesign --verify --strict "$app"
if grep -raqE "$HOME|$(id -un)@|@gmail|@outlook" "$app"; then echo "Personal details found in the app, stopping"; exit 1; fi
[[ -e "$out/Applications" ]] || ln -s /Applications "$out/Applications"
hdiutil create -quiet -ov -volname Afterglow -srcfolder "$out" -format UDZO build/Afterglow.dmg
echo "Made build/Afterglow.dmg ($(du -h build/Afterglow.dmg | cut -f1), $(lipo -archs "$app/Contents/MacOS/Afterglow"))"
# The same app as a zip with instructions, for sending directly to someone.
folder=build/zip/Afterglow; mkdir -p "$folder"
ditto "$app" "$folder/Afterglow.app"
textutil -convert rtf -output "$folder/READ ME FIRST.rtf" Assets/instructions.html
ditto -c -k --norsrc --keepParent "$folder" build/Afterglow.zip
echo "Made build/Afterglow.zip ($(du -h build/Afterglow.zip | cut -f1))"
