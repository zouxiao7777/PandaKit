#!/bin/bash
# Build time only. uv supplies a relocatable, standalone CPython installation.
set -euo pipefail
dst=${1:?Pass a fresh Runtime destination}
[[ ! -e "$dst" ]]
base=$(uv python find --managed-python 3.12.13)
base=$("$base" -I -c 'import sys; print(sys.base_prefix)')
stdlib="$dst/lib/python3.12"
mkdir -p "$dst/bin" "$stdlib"
cp "$base/bin/python3.12" "$dst/bin/python3"
cp "$base/lib/libpython3.12.dylib" "$dst/lib/"
rsync -a --exclude=__pycache__ --exclude=site-packages --exclude=test --exclude=ensurepip \
    --exclude=tkinter --exclude='_tkinter*.so' --exclude=idlelib --exclude=turtledemo \
    "$base/lib/python3.12/" "$stdlib/"
uv pip install --link-mode copy --only-binary :all: --no-deps --python "$dst/bin/python3" \
    --target "$stdlib/site-packages" numpy==2.2.6 pillow==12.1.1 trimesh==5.2.1
"$dst/bin/python3" -IB -c 'import numpy, PIL.Image, trimesh'
source "$(dirname "$0")/signing.sh"
configure_signing
while IFS= read -r -d '' binary; do
    codesign "${signing_options[@]}" "$binary" >/dev/null 2>&1
done < <(find "$dst" -type f \( -name '*.so' -o -name '*.dylib' -o -path "$dst/bin/python3" \) -print0)
