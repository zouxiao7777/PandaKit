#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$root/Info.plist")
release="$root/dist"
mkdir -p "$release"
# Build on local scratch storage so iCloud Finder metadata cannot invalidate signing.
stage=$(mktemp -d "${TMPDIR:-/tmp}/pandakit-pack.XXXXXX")
trap 'rm -rf "$stage"' EXIT
src="$stage/PandaKit-$version"
mkdir -p "$src"
# Package source inputs, independent of local builds, models and working copies.
cd "$root"
shopt -s nullglob
files=(README.md README.en.md LICENSE .gitignore Info.plist build.sh Assets/PandaKit.png Sources/*.swift Scripts/package.sh Scripts/render-app-icon.swift)
files+=(Installer/{build.sh,*.swift} Tests/{*.m,*.sh,*.swift} Tests/Fixtures/*.png Components/AutoSave/{*.h,*.m,LICENSE})
files+=(Docs/screenshots/*.png Examples/Harbor-Light/* Integrations/AppKit/{README.md,PandaKitStudioMenu.mm,studio-v02.09.01.70.patch,export-patch.py} Integrations/AppKit/Tests/placement.mm)
color=Components/BambuObjectColorMatch
check=Components/BambuPlatePreview
files+=("$color"/{build.sh,setup-step.sh} "$color"/Sources/*.swift "$color"/Engine/*.{py,cpp,hpp,mm,config} "$color"/Web/*.{js,css,html} "$color"/Tests/test_*.{py,js})
files+=("$check"/{build.sh,LICENSE} "$check"/Sources/*.{swift,cpp} "$check"/Web/*.{js,css,html})
for file in "${files[@]}"; do
    mkdir -p "$src/$(dirname "$file")"
    cp -Xp "$file" "$src/$file"
done
"$src/build.sh" "$stage/PandaKit.app"
mkdir "$stage/image"
"$src/Installer/build.sh" "$stage/PandaKit.app" "$stage/image/PandaKit Installer.app"
image="PandaKit-$version-macOS-arm64.dmg"
hdiutil create -quiet -format UDZO -fs HFS+ -volname "PandaKit $version" -srcfolder "$stage/image" "$stage/$image"
hdiutil verify -quiet "$stage/$image"
archive="PandaKit-$version-source.zip"
ditto -c -k --norsrc --noextattr --keepParent "$src" "$stage/$archive"
unzip -tq "$stage/$archive"
host_patch="PandaKit-Studio-2.9.1.70-file-menu.patch"
python3 "$src/Integrations/AppKit/export-patch.py" > "$stage/$host_patch"
mv "$stage/$image" "$stage/$archive" "$stage/$host_patch" "$release/"
