#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc Sources/{BlenderDependencies,BlenderInstallation,BlenderRuntime,PandaKitWindow}.swift Tests/BlenderDependenciesTests.swift -o "$tmp/blender-dependencies"
"$tmp/blender-dependencies"
xcrun swiftc Sources/BlenderRuntime.swift Tests/ModelEngineTests.swift -o "$tmp/model-engine"
"$tmp/model-engine"
for testname in core localization; do
    xcrun clang -Wno-incompatible-pointer-types -fobjc-arc -framework AppKit -IComponents/AutoSave "Tests/${testname}_tests.m" Components/AutoSave/*.m -o "$tmp/$testname"
    "$tmp/$testname"
done
for unit in AutosaveCore Localization; do
    xcrun clang -fobjc-arc -c "Components/AutoSave/$unit.m" -o "$tmp/$unit.o"
done
xcrun swiftc -import-objc-header Components/AutoSave/AutosaveCore.h Sources/{AutoSave,PandaKitWindow,StudioSave}.swift Components/BambuObjectColorMatch/Sources/{StudioContext,SessionPresets}.swift Tests/AutoSaveSettingsTests.swift "$tmp"/{AutosaveCore,Localization}.o -o "$tmp/autosave-settings"
"$tmp/autosave-settings"
xcrun clang++ -std=c++17 -fobjc-arc -framework AppKit Integrations/AppKit/Tests/placement.mm -o "$tmp/menu"
"$tmp/menu"
xcrun swiftc -parse-as-library Tests/StudioServiceTests.swift -o "$tmp/studio-services"
"$tmp/studio-services"
xcrun swiftc Components/BambuObjectColorMatch/Sources/{StudioContext,SessionPresets}.swift Tests/StudioSelectionTests.swift -o "$tmp/studio-selection"
"$tmp/studio-selection"
xcrun swiftc -parse-as-library Tests/ImportHeaderTests.swift -o "$tmp/import-header"
"$tmp/import-header" "$PWD/Components/BambuObjectColorMatch/Web"
xcrun swiftc Sources/{SystemPermissions,PermissionGuide}.swift Tests/PermissionRefreshTests.swift -o "$tmp/permission-refresh"
"$tmp/permission-refresh"
xcrun swiftc Sources/RecentProjects.swift Tests/RecentProjectsTests.swift -o "$tmp/recent-projects"
"$tmp/recent-projects"
xcrun swiftc Sources/SingleInstance.swift Tests/SingleInstanceTests.swift -o "$tmp/single-instance"
"$tmp/single-instance"
xcrun swiftc Components/BambuPlatePreview/Sources/{Mapping,Language,PrintMappingEditor,PrintTaskWindow,Input}.swift Tests/PrintCardTests.swift -o "$tmp/print-cards"
"$tmp/print-cards" Tests/Fixtures/p1s-cards.png Tests/Fixtures/h3c-incomplete-cards.png
if [[ $# -gt 0 ]]; then
    xcrun swiftc Installer/Installation.swift Tests/InstallerRoundTrip.swift -o "$tmp/install-test"
    "$tmp/install-test" "$@"
    ditto -x -k "$1" "$tmp/payload"
    python3 Tests/print_sublayers.py "$tmp/payload/PandaKit.app/Contents/MacOS/plate-paths"
    "$tmp/studio-services" "$tmp/payload/PandaKit.app/Contents"
    xcrun swiftc Sources/{PandaKitWindow,PreviewScroll}.swift Tests/PreviewScrollTests.swift -o "$tmp/preview-scroll"
    "$tmp/preview-scroll" "$tmp/payload/PandaKit.app/Contents/Resources"
    xcrun swiftc -parse-as-library Tests/PrintPickerTests.swift -o "$tmp/print-picker"
    "$tmp/print-picker" "$tmp/payload/PandaKit.app/Contents/Resources/PrintCheck"
fi
