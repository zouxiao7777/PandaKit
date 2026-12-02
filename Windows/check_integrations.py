"""Run with the official Windows Studio and Blender binaries installed."""
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile

from PIL import Image
import workspace as ws
from plate_check import card_samples

root = ws.ROOT
engine = ws.ENGINE
os.environ["PANDAKIT_ENGINE_DIR"] = str(engine)
os.environ["PYTHONUTF8"] = "1"
for suite in ("test_import_model_objects.py","test_mixing.py"):
    subprocess.run([sys.executable,"-m","unittest","discover","-s",str(engine.parent/"Tests"),"-p",suite],check=True)

samples = card_samples(Image.open(root/"Tests/Fixtures/p1s-cards.png"),["#E53935","#147BC5"])
assert [c[4] for c in samples] == [(244,238,44),(255,255,255)], samples

with TemporaryDirectory() as temp:
    root = Path(temp)
    imported = root / "导入"
    imported.mkdir()
    session = ws.ColorSession(imported,ws.ROOT/"Examples/Harbor-Light/Harbor-Light.obj")
    messages = session.load("import",[],os.environ["PANDAKIT_BLENDER"],None)
    info = dict(messages)["mesh"]["info"]
    groups = dict(messages)["groups"]
    assert info["faces"] > 0 and len(groups["items"]) > 1
    destination = root / "灯塔.3mf"
    request = dict(group=session.groups.name,palette=session.palette.name,
                   mapping=[i+1 for i in range(len(groups["items"]))],regions=[],height=100,limit=4)
    session.save(destination,request,False)
    incoming, palette, settings = session.model_for_project(request,destination)
    ws.match.check_target(palette,destination,settings,session.studio)
    with ZipFile(incoming) as archive:
        assert "3D/3dmodel.model" in archive.namelist() and "Metadata/project_settings.config" not in archive.namelist()
    edited = ws.ColorSession(imported,destination)
    ids = [edited.catalog()[0]["id"]]
    rows = dict(edited.load("object",ids,None,None))["groups"]
    before = destination.read_bytes()
    request.update(group=edited.groups.name,palette=edited.palette.name,mapping=rows["mapping"])
    edited.save(destination,request,True)
    backup = next(root.glob("*-调色前-*.3mf"))
    assert backup.read_bytes() == before
    print("PASS Windows Blender OBJ, project reload, selected-object writeback and byte-identical backup")
