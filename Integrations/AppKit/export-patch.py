"""Write the complete macOS menu integration for Bambu Studio v02.09.01.70 to stdout."""

from pathlib import Path
import sys


folder = Path(__file__).resolve().parent
hooks = (folder / "studio-v02.09.01.70.patch").read_text()
license_text = (folder.parent.parent / "LICENSE").read_text().rstrip()
entry = (folder / "PandaKitStudioMenu.mm").read_text()
source = f"/*\n{license_text}\n*/\n\n" + entry
lines = source.splitlines()
target = "src/slic3r/GUI/PandaKitStudioMenu.mm"
sys.stdout.write(hooks)
print(f"diff --git a/{target} b/{target}")
print("new file mode 100644")
print("--- /dev/null")
print(f"+++ b/{target}")
print(f"@@ -0,0 +1,{len(lines)} @@")
for line in lines:
    print("+" + line)
