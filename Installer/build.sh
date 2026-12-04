#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/Scripts/signing.sh"
configure_signing
input=$1
dest=$2
mkdir -p "$dest/Contents/MacOS" "$dest/Contents/Resources"
cp "$input/Contents/Resources/PandaKit.icns" "$dest/Contents/Resources/"
python3 - "$input/Contents/Info.plist" "$dest/Contents/Info.plist" <<'PY'
import plistlib, sys
from pathlib import Path
info = plistlib.loads(Path(sys.argv[1]).read_bytes())
for field in ("SUFeedURL", "SUPublicEDKey", "SUEnableAutomaticChecks", "SUVerifyUpdateBeforeExtraction", "LSUIElement", "CFBundleURLTypes", "NSServices", "CFBundleDocumentTypes", "NSScreenCaptureUsageDescription", "NSAppleEventsUsageDescription"):
    info.pop(field, None)
info.update(CFBundleName="PandaKit Installer", CFBundleExecutable="PandaKitInstaller", CFBundleIdentifier="local.pandakit.installer")
if info.get("PandaKitPreview"):
    info.update(CFBundleName="PandaKit Preview Installer", CFBundleIdentifier="local.pandakit.installer.preview")
Path(sys.argv[2]).write_bytes(plistlib.dumps(info))
PY
ditto -c -k --sequesterRsrc --keepParent "$input" "$dest/Contents/Resources/PandaKit.zip"
xcrun swiftc -O -target arm64-apple-macos14.0 "$root"/Installer/*.swift "$root"/Sources/{BuildVariant,PandaKitWindow,BlenderRuntime,BlenderInstallation}.swift -o "$dest/Contents/MacOS/PandaKitInstaller"
codesign "${signing_options[@]}" "$dest"
codesign --verify --deep --strict "$dest"
if [[ -n "${PANDAKIT_SIGN_IDENTITY:-}" ]]; then verify_developer_id "$dest"; fi
