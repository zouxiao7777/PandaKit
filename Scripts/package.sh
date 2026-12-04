#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$root/Info.plist")
release="$root/dist"
source "$root/Scripts/signing.sh"
case "${1:-}" in
    "")
        : "${PANDAKIT_SIGN_IDENTITY:?Set a Developer ID Application identity for distribution, or specify --adhoc for a test build.}"
        : "${PANDAKIT_NOTARY_PROFILE:?Set the name of the notarytool keychain profile for distribution.}"
        ;;
    --preview)
        export PANDAKIT_PREVIEW=1
        unset PANDAKIT_SIGN_IDENTITY
        release="$release/preview"
        ;;
    --adhoc|--adhoc-stable)
        if [[ "$1" == --adhoc-stable ]]; then export PANDAKIT_UPDATE_CHANNEL=stable; else export PANDAKIT_UPDATE_CHANNEL=testing; fi
        unset PANDAKIT_SIGN_IDENTITY
        release="$release/adhoc"
        ;;
    *) echo "Usage: $0 [--preview|--adhoc|--adhoc-stable]" >&2; exit 1 ;;
esac
[[ $# -le 1 ]] || { echo "Usage: $0 [--preview|--adhoc|--adhoc-stable]" >&2; exit 1; }
configure_signing
mkdir -p "$release"
# Build on local scratch storage so iCloud Finder metadata cannot invalidate signing.
stage=$(mktemp -d "${TMPDIR:-/tmp}/pandakit-pack.XXXXXX")
trap 'rm -rf "$stage"' EXIT
src="$stage/PandaKit-$version"
mkdir -p "$src"
# Package source inputs, independent of local builds, models and working copies.
cd "$root"
shopt -s nullglob
files=(README.md README.en.md LICENSE .gitignore Info.plist build.sh Assets/PandaKit.png Sources/*.swift Scripts/package.sh Scripts/builtin-runtime.sh Scripts/signing.sh Scripts/sparkle.sh Scripts/publish-update.sh Scripts/verify-release.sh Scripts/render-app-icon.swift)
files+=(Assets/{en,zh-Hans}.lproj/ServicesMenu.strings Installer/{build.sh,*.swift} Tests/{*.m,*.sh,*.swift} Tests/Fixtures/*.png Components/AutoSave/{*.h,*.m,LICENSE})
files+=(Docs/screenshots/*.png Docs/screenshots/panda/*.webp Examples/Harbor-Light/* Integrations/AppKit/{README.md,PandaKitStudioMenu.mm,studio-v02.09.01.70.patch,export-patch.py} Integrations/AppKit/Tests/placement.mm)
color=Components/BambuObjectColorMatch
check=Components/BambuPlatePreview
files+=("$color"/{build.sh,setup-step.sh} "$color"/Sources/*.swift "$color"/Engine/*.{py,cpp,hpp,mm,config} "$color"/Web/*.{js,css,html} "$color"/Tests/test_*.{py,js})
files+=("$check"/{build.sh,LICENSE} "$check"/Sources/*.{swift,cpp} "$check"/Web/*.{js,css,html})
for file in "${files[@]}"; do
    mkdir -p "$src/$(dirname "$file")"
    cp -Xp "$file" "$src/$file"
done
"$src/build.sh" "$stage/PandaKit.app"
if [[ -n "${PANDAKIT_SIGN_IDENTITY:-}" && -n "${PANDAKIT_PREVIOUS_APP:-}" ]]; then
    verify_developer_id "$PANDAKIT_PREVIOUS_APP"
    previous_requirement=$(codesign -d -r- "$PANDAKIT_PREVIOUS_APP" 2>&1 | sed -n 's/^designated => //p')
    [[ -n "$previous_requirement" ]] || { echo "Cannot read the previous release's designated requirement." >&2; exit 1; }
    codesign --verify --strict -R="$previous_requirement" "$stage/PandaKit.app"
fi
mkdir "$stage/image"
if [[ -n "${PANDAKIT_SIGN_IDENTITY:-}" ]]; then
    ditto -c -k --keepParent "$stage/PandaKit.app" "$stage/notary-app.zip"
    notarize_and_staple "$stage/notary-app.zip" "$stage/PandaKit.app"
fi
installer="$stage/image/PandaKit Installer.app"
"$src/Installer/build.sh" "$stage/PandaKit.app" "$installer"
if [[ -n "${PANDAKIT_SIGN_IDENTITY:-}" ]]; then
    ditto -c -k --keepParent "$installer" "$stage/notary-installer.zip"
    notarize_and_staple "$stage/notary-installer.zip" "$installer"
fi
# The installer and the updater ship exactly the same app bytes.
mkdir "$stage/update"
update="PandaKit-$version-update.zip"
cp "$installer/Contents/Resources/PandaKit.zip" "$stage/update/$update"
image="PandaKit-$version-macOS-arm64.dmg"
hdiutil create -quiet -format UDZO -fs HFS+ -volname "PandaKit $version" -srcfolder "$stage/image" "$stage/$image"
if [[ -n "${PANDAKIT_SIGN_IDENTITY:-}" ]]; then
    codesign --sign "$PANDAKIT_SIGN_IDENTITY" --timestamp --identifier local.pandakit.diskimage "$stage/$image"
    notarize_and_staple "$stage/$image" "$stage/$image"
    "$src/Scripts/verify-release.sh" "$stage/$image" "$stage/update/$update"
fi
hdiutil verify -quiet "$stage/$image"
archive="PandaKit-$version-source.zip"
ditto -c -k --norsrc --noextattr --keepParent "$src" "$stage/$archive"
unzip -tq "$stage/$archive"
host_patch="PandaKit-Studio-2.9.1.70-file-menu.patch"
python3 "$src/Integrations/AppKit/export-patch.py" > "$stage/$host_patch"
mv "$stage/update/$update" "$stage/$image" "$stage/$archive" "$stage/$host_patch" "$release/"
