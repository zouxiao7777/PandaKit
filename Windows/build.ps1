param([switch]$EnginesOnly)
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')
$engine = 'Components/BambuObjectColorMatch/Engine'
New-Item -ItemType Directory -Force build/windows | Out-Null
foreach ($name in @('regions','color-mixer','plate-paths')) {
    $source = if ($name -eq 'plate-paths') { 'Components/BambuPlatePreview/Sources/paths.cpp' } else { "$engine/$name.cpp" }
    & cl /nologo /std:c++17 /EHsc /MT /O2 /utf-8 $source "/Fe:$engine/$name.exe" "/Fo:build/windows/$name.obj"
    if ($LASTEXITCODE -ne 0) { throw "C++ build failed: $name" }
}
& cl /nologo /std:c++17 /EHsc /MT /O2 /utf-8 Windows/blender_probe.cpp /Fe:build/windows/blender-probe.exe /Fo:build/windows/blender-probe.obj /link Version.lib Advapi32.lib
if ($LASTEXITCODE -ne 0) { throw 'Blender probe build failed' }
if ($EnginesOnly) { return }
python -c "from PIL import Image; Image.open('Assets/PandaKit.png').resize((256,256),Image.Resampling.LANCZOS).save('build/windows/PandaKit.ico')"
if ($LASTEXITCODE -ne 0) { throw 'Icon generation failed' }
python -m PyInstaller --noconfirm --clean Windows/PandaKit.spec
if ($LASTEXITCODE -ne 0) { throw 'PyInstaller build failed' }
$iscc = (Get-Command ISCC.exe -ErrorAction SilentlyContinue).Source
if (!$iscc) { $iscc = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe" }
& $iscc Windows/installer.iss
if ($LASTEXITCODE -ne 0) { throw 'Installer build failed' }
