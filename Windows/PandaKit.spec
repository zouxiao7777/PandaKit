from pathlib import Path
from PyInstaller.utils.hooks import collect_data_files, copy_metadata

root = Path(SPECPATH).parent
engine = root / "Components/BambuObjectColorMatch/Engine"
color = engine.parent / "Web"
plate = root / "Components/BambuPlatePreview/Web"
assets = [(str(color), "Web"), (str(root/"Assets/PandaKit.png"), "."),
          (str(root/"LICENSE"), "licenses/PandaKit"), (str(engine/"FilamentMixerModel.hpp"), "licenses/FilamentMixer"),
          (str(engine/"default.config"), "."), (str(engine/"step_model.py"), "."), (str(engine/"read_model.py"), ".")]
assets += [(str(file),"Plate") for file in plate.iterdir() if file.name not in
           ("preview-scroll.js","preview-modes.js","preview-modes.css")]
for name in ("PySide6","PySide6-Essentials","PySide6-Addons","shiboken6","numpy","trimesh","pillow","pywin32","psutil","paho-mqtt"):
    assets.extend(copy_metadata(name))
a = Analysis([str(root/"Windows/main.py")], pathex=[str(engine), str(root/"Windows")],
    binaries=[(str(engine/(name+".exe")),".") for name in ("regions","color-mixer","plate-paths")] +
             [(str(root/"build/windows/blender-probe.exe"), ".")],
    datas=assets + collect_data_files("trimesh"), hiddenimports=[], excludes=["tkinter","matplotlib","scipy"], noarchive=False)
pyz = PYZ(a.pure)
exe = EXE(pyz, a.scripts, [('X utf8',None,'OPTION')], exclude_binaries=True, name="PandaKit",
          icon=str(root/"build/windows/PandaKit.ico"), console=False, upx=False, disable_windowed_traceback=False)
coll = COLLECT(exe, a.binaries, a.datas, strip=False, upx=False, name="PandaKit")
