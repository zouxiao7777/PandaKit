#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
content=${1:?Pass the PandaKit bundle Contents directory}
mkdir -p "$content/MacOS" "$content/Resources/PrintCheck"
xcrun clang++ -arch arm64 -mmacosx-version-min=14.0 -std=c++17 -O3 Sources/paths.cpp -o "$content/MacOS/plate-paths"
cp Web/* "$content/Resources/PrintCheck/"
cp ../BambuObjectColorMatch/Web/color-names.js "$content/Resources/PrintCheck/"
