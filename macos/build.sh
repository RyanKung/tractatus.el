#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Package the book using LispM UI's public batch API. Only the fresh
# staging directory is signed or modified. Never modify the input runtime.
set -eu
cd "$(dirname "$0")/.."
ui=${LISPM_UI:-"$HOME/Agents/lispm-ui"}
runtime=${EMACS_APP:-/Applications/Emacs.app}
out=${OUTPUT_DIR:-"$PWD/dist"}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$out" "$work/Book.iconset"
test -r "$ui/lispm-package.el" || { echo "LISPM_UI must include lispm-package.el" >&2; exit 1; }
# macOS displays separate icons at 1x and 2x scale. Keep the small glyph
# legible with the native 16-pixel design.
for points in 16 32 128 256 512; do
    for scale in 1 2; do
        pixels=$((points * scale))
        suffix=
        if [ "$scale" = 2 ]; then suffix=@2x; fi
        art=macos/book.svg
        if [ "$pixels" = 16 ]; then art=macos/book-16.svg; fi
        rsvg-convert -w "$pixels" -h "$pixels" "$art" \
            -o "$work/Book.iconset/icon_${points}x${points}$suffix.png"
    done
done
iconutil -c icns "$work/Book.iconset" -o "$work/Book.icns"
"${EMACS:-emacs}" -Q --batch -L "$ui" -l lispm-package -f lispm-package-batch-build -- \
    --manifest "$PWD/macos/Tractatus.eld" --runtime "$runtime" --sdk-dir "$ui" \
    --icon "$work/Book.icns" --resource "$ui/LICENSE=COPYING.LispM-UI" \
    --resource "$ui/macos/launcher.c=launcher.c" --output "$work/build" --no-sign

app="$work/build/Tractatus.app"
plist="$app/Contents/Info.plist"
# This reader has no file associations, services, URL scheme or need for
# the host's toolchain. Keep unrelated Emacs handlers out of LaunchServices.
for key in CFBundleDocumentTypes CFBundleURLTypes UTExportedTypeDeclarations \
           NSServices LSEnvironment CFBundleSignature NSAppTransportSecurity \
           NSAppleScriptEnabled NSAppleEventsUsageDescription NSDesktopFolderUsageDescription \
           NSDocumentsFolderUsageDescription NSDownloadsFolderUsageDescription \
           NSRemovableVolumesUsageDescription NSSpeechRecognitionUsageDescription; do
    if plutil -extract "$key" xml1 -o /dev/null "$plist" 2>/dev/null; then
        plutil -remove "$key" "$plist"
    fi
done
emacs="$app/Contents/MacOS/Emacs"
minimum=$(xcrun vtool -show-build "$emacs" | awk '$1 == "minos" { print $2; exit }')
test -n "$minimum"
plutil -replace LSMinimumSystemVersion -string "$minimum" "$plist"
bundle=$(plutil -extract CFBundleIdentifier raw "$plist")
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
# A standalone launch must never try to compile Lisp using a local GCC.
printf '\n(setq native-comp-jit-compilation nil)\n' >> "$app/Contents/Resources/app/init/early-init.el"
# Emacs+ keeps the portable dump and a shell script beside its helpers.
# Seal these as resources while retaining the paths the runtime resolves.
for file in Emacs.pdmp rcs2log; do
    helper="$app/Contents/MacOS/libexec/$file"
    if [ -f "$helper" ] && [ ! -L "$helper" ]; then
        mv "$helper" "$app/Contents/Resources/$file"
        ln -s "../../Resources/$file" "$helper"
    fi
done
codesign --force --sign - --identifier "$bundle.emacs" "$emacs"
codesign --force --sign - "$app"
codesign --verify --strict --deep "$app"
archive="Tractatus-$version-macOS-$(uname -m).zip"
ditto -c -k --keepParent "$app" "$work/$archive"
mv "$work/$archive" "$out/$archive"
(cd "$out" && shasum -a 256 "$archive" > "$archive.sha256")
printf 'Built %s/%s for macOS %s or later\n' "$out" "$archive" "$minimum"
