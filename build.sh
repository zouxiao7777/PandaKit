#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")" && pwd)
source "$root/Scripts/signing.sh"
configure_signing
components="$root/Components"
dest="${1:-$root/build/Development.noindex/PandaKit.app}"
mkdir -p "$(dirname "$dest")"
parent=$(cd "$(dirname "$dest")" && pwd)
dest="$parent/$(basename "$dest")"
[[ "$dest" == *.app && ! -e "$dest" ]] || { echo "Choose a new .app destination." >&2; exit 1; }
stage=$(mktemp -d "$parent/.pandakit-build.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/PandaKit.app"
content="$app/Contents"
mkdir -p "$content"/{MacOS,Resources,Frameworks}
"$root/Scripts/sparkle.sh" "$stage/sparkle"
ditto "$stage/sparkle/Sparkle.framework" "$content/Frameworks/Sparkle.framework"
cp "$stage/sparkle/LICENSE" "$content/Resources/Sparkle-LICENSE.txt"
if [[ -n "${PANDAKIT_SIGN_IDENTITY:-}" ]]; then
    framework="$content/Frameworks/Sparkle.framework/Versions/B"
    for item in "$framework"/XPCServices/*.xpc "$framework/Updater.app" "$framework/Autoupdate" "$content/Frameworks/Sparkle.framework"; do
        codesign "${signing_options[@]}" --preserve-metadata=entitlements "$item"
    done
fi
for unit in AutosaveCore Localization; do
    xcrun clang -arch arm64 -mmacosx-version-min=14.0 -fobjc-arc -c "$components/AutoSave/$unit.m" -o "$stage/$unit.o"
done
cp "$components/AutoSave/LICENSE" "$content/Resources/AutoSave-LICENSE.txt"
xcrun swiftc -F "$content/Frameworks" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks -O -target arm64-apple-macos14.0 -import-objc-header "$components/AutoSave/AutosaveCore.h" "$root"/Sources/*.swift "$components/BambuPlatePreview"/Sources/*.swift "$components/BambuObjectColorMatch"/Sources/*.swift "$stage/AutosaveCore.o" "$stage/Localization.o" -o "$content/MacOS/PandaKit"
cp "$root/Info.plist" "$content/"
for language in en zh-Hans; do
    localization="$language.lproj"
    mkdir -p "$content/Resources/$localization"
    plutil -convert binary1 -o "$content/Resources/$localization/ServicesMenu.strings" "$root/Assets/$localization/ServicesMenu.strings"
done
if [[ "${PANDAKIT_PREVIEW:-}" == 1 ]]; then
    plutil -insert PandaKitPreview -bool YES "$content/Info.plist"
    plutil -replace CFBundleIdentifier -string local.pandakit.launcher.preview "$content/Info.plist"
    plutil -replace CFBundleName -string 'PandaKit Preview' "$content/Info.plist"
    # The stable app keeps ownership of Finder document types, URL routes and Studio Services.
    for key in NSServices CFBundleURLTypes CFBundleDocumentTypes SUFeedURL; do
        plutil -remove "$key" "$content/Info.plist"
    done
elif [[ -z "${PANDAKIT_SIGN_IDENTITY:-}" && "${PANDAKIT_UPDATE_CHANNEL:-testing}" == testing ]]; then
    plutil -replace SUFeedURL -string 'https://raw.githubusercontent.com/zouxiao7777/PandaKit/main/Updates/testing.xml' "$content/Info.plist"
fi
iconset="$stage/PandaKit.iconset"
mkdir "$iconset"
artwork="$root/Assets/PandaKit.png"
app_icon="$stage/PandaKit-full-bleed.png"
xcrun swift "$root/Scripts/render-app-icon.swift" "$artwork" "$app_icon"
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        pixels=$((size * scale))
        suffix=""
        if [[ "$scale" == 2 ]]; then suffix="@2x"; fi
        sips -z "$pixels" "$pixels" "$app_icon" --out "$iconset/icon_${size}x${size}${suffix}.png" >/dev/null
    done
done
iconutil -c icns "$iconset" -o "$content/Resources/PandaKit.icns"
sips -z 64 64 "$artwork" --out "$content/Resources/PandaKitMark.png" >/dev/null
cp "$components/BambuPlatePreview/LICENSE" "$content/Resources/PrintColorCheck-LICENSE.txt"
cp "$root/LICENSE" "$content/Resources/LICENSE.txt"
"$root/Scripts/builtin-runtime.sh" "$content/Resources/Runtime"
"$components/BambuObjectColorMatch/build.sh" "$content"
"$components/BambuPlatePreview/build.sh" "$content"
for worker in color-mixer regions device-reader; do
    codesign "${signing_options[@]}" "$content/Resources/Engine/$worker"
done
codesign "${signing_options[@]}" "$content/MacOS/plate-paths"
codesign "${signing_options[@]}" "$app"
codesign --verify --deep --strict "$app"
if [[ -n "${PANDAKIT_SIGN_IDENTITY:-}" ]]; then verify_developer_id "$app"; fi
mv "$app" "$dest"
