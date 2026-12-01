#!/bin/bash
# Generate the feed for the app ZIP already built by package.sh.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
folder="$root/dist"
feed=stable
case "${1:-}" in
    --adhoc-stable) folder="$folder/adhoc" ;;
    --adhoc) folder="$folder/adhoc"; feed=testing ;;
    "") ;;
    *) echo "Usage: $0 [--adhoc|--adhoc-stable]" >&2; exit 1 ;;
esac
version=$(plutil -extract CFBundleShortVersionString raw "$root/Info.plist")
update="PandaKit-$version-update.zip"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/update"
cp "$folder/$update" "$stage/update/"
if [[ "$feed" == stable ]]; then
    "$root/Scripts/verify-release.sh" "$folder/PandaKit-$version-macOS-arm64.dmg" "$stage/update/$update" "${1:-}"
fi
"$root/Scripts/sparkle.sh" "$stage/sparkle"
account=local.pandakit.launcher
expected=$(plutil -extract SUPublicEDKey raw "$root/Info.plist")
test "$("$stage/sparkle/bin/generate_keys" --account "$account" -p)" = "$expected" || { echo "PandaKit's release signing key is required to publish updates." >&2; exit 1; }
if [[ "$feed" == testing ]]; then
    echo '<p>临时签名测试版。更新后 macOS 可能要求重新授权录屏和辅助功能。</p><p>Ad-hoc test build. macOS may ask for Screen Recording and Accessibility permissions again.</p>' > "$stage/update/${update%.zip}.html"
fi
"$stage/sparkle/bin/generate_appcast" --account "$account" --maximum-deltas 0 --embed-release-notes \
    --download-url-prefix "https://github.com/zouxiao7777/PandaKit/releases/download/v$version/" \
    --full-release-notes-url "https://github.com/zouxiao7777/PandaKit/releases/tag/v$version" \
    -o "$stage/$feed.xml" "$stage/update"
mv "$stage/$feed.xml" "$folder/$feed.xml"
if [[ "$feed" == stable ]]; then cp "$folder/stable.xml" "$folder/testing.xml"; fi
