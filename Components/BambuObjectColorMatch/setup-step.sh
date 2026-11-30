#!/bin/bash
set -eu
runtime_dir="$HOME/Library/Application Support/ObjectColorMatch/step"
if ! "$runtime_dir/bin/python" -c 'from OCP.STEPCAFControl import STEPCAFControl_Reader' >/dev/null 2>&1; then
  uv venv --allow-existing --python 3.12 "$runtime_dir"
  uv pip install --python "$runtime_dir/bin/python" 'cadquery-ocp==7.7.2'
fi
"$runtime_dir/bin/python" -c 'from OCP.RWGltf import RWGltf_CafWriter; print("STEP ready")'
