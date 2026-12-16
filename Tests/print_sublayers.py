"""Check the packaged Print Color Check reader against native Studio layer annotations."""
from pathlib import Path
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory


with TemporaryDirectory() as directory:
    source = Path(directory) / "plate.gcode"
    paths = Path(directory) / "paths.bin"
    source.write_text("""M83
; FEATURE: Outer wall
; LAYER_HEIGHT: 0.199645
T2
G1 X1 Y0 Z0.199645 E1
; LAYER_HEIGHT: 0.000355
T5
G1 X2 Y0 Z0.2 E0.001
""")
    subprocess.run([sys.argv[1], source, paths], check=True)
    first, second = struct.iter_unpack("<9f", paths.read_bytes())
    assert (first[8], second[8]) == (2, 5)
    assert abs(first[7] - 0.199645) < 1e-7 and abs(second[7] - 0.000355) < 1e-8
