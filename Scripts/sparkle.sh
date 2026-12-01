#!/bin/bash
set -euo pipefail
version=2.10.1
digest=1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27
cache="${XDG_CACHE_HOME:-$HOME/Library/Caches}/PandaKit/Sparkle.noindex"
mkdir -p "$cache"
archive="$cache/Sparkle-$version.tar.xz"
verify() { [[ -f "$1" ]] && [[ "$(shasum -a 256 "$1" | cut -d' ' -f1)" == "$digest" ]]; }
if ! verify "$archive"; then
    download=$(mktemp "$cache/.download.XXXXXX")
    trap 'rm -f "$download"' EXIT
    curl --fail --location --silent --show-error --retry 2 --proto '=https' "https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz" -o "$download"
    verify "$download"
    mv "$download" "$archive"
fi
# Extract the verified archive directly into this build's private staging directory.
mkdir -p "${1:?Pass a staging directory}"
tar -xf "$archive" -C "$1"
