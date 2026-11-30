#!/bin/bash
set -eu
cd "$(dirname "$0")"
dst=${1:?Pass the PandaKit bundle Contents directory}
mkdir -p "$dst/MacOS" "$dst/Resources/Engine" "$dst/Resources/Web"
xcrun clang++ -target arm64-apple-macos14.0 -std=c++17 -O2 Engine/color-mixer.cpp -o "$dst/Resources/Engine/color-mixer"
cp Engine/FilamentMixerModel.hpp "$dst/Resources/Engine/"
xcrun clang++ -target arm64-apple-macos14.0 -std=c++17 -O2 Engine/regions.cpp -o "$dst/Resources/Engine/regions"
xcrun clang++ -target arm64-apple-macos14.0 -std=c++17 -fobjc-arc -O2 -framework Security -framework Foundation Engine/device_reader.mm -o "$dst/Resources/Engine/device-reader"
cp Engine/*.py Engine/default.config "$dst/Resources/Engine/"
cp Web/* "$dst/Resources/Web/"
