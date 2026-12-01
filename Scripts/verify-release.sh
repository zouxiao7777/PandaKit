#!/bin/bash
# Verify the exact files that will be offered for installation and updates.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/Scripts/signing.sh"
image=${1:?Pass the release DMG}
update=${2:?Pass the matching Sparkle ZIP}
if [[ "${3:-}" == --adhoc-stable ]]; then
    hdiutil verify -quiet "$image"
else
    verify_developer_id "$image"
    xcrun stapler validate "$image"
    spctl --assess --type open --context context:primary-signature "$image"
fi

stage=$(mktemp -d)
mounted=false
cleanup() {
    if [[ "$mounted" == true ]]; then hdiutil detach "$stage/image" -quiet || return 1; fi
    rm -rf "$stage"
}
trap cleanup EXIT
mkdir "$stage/image" "$stage/update"
hdiutil attach -readonly -nobrowse -quiet -mountpoint "$stage/image" "$image"
mounted=true
installer="$stage/image/PandaKit Installer.app"
cmp "$installer/Contents/Resources/PandaKit.zip" "$update"
ditto -x -k "$update" "$stage/update"
app="$stage/update/PandaKit.app"
for bundle in "$installer" "$app"; do
    if [[ "${3:-}" != --adhoc-stable ]]; then
        verify_developer_id "$bundle"
        xcrun stapler validate "$bundle"
        spctl --assess --type execute "$bundle"
    fi
    codesign --verify --deep --strict "$bundle"
    for key in CFBundleShortVersionString CFBundleVersion; do
        [[ "$(plutil -extract "$key" raw "$bundle/Contents/Info.plist")" == "$(plutil -extract "$key" raw "$root/Info.plist")" ]] || {
            echo "$bundle does not match the release $key." >&2; exit 1
        }
    done
done
