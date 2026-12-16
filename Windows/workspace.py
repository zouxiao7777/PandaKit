"""File-based workflows for the Windows host. Inputs stay outside the web view."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
from uuid import uuid4
from zipfile import ZipFile

FROZEN = getattr(sys, "frozen", False)
ROOT = Path(sys._MEIPASS) if FROZEN else Path(__file__).resolve().parents[1]
COLOR = ROOT if FROZEN else ROOT / "Components/BambuObjectColorMatch"
ENGINE = ROOT if FROZEN else COLOR / "Engine"
WEB = (ROOT / "Web") if FROZEN else COLOR / "Web"
PLATE = (ROOT / "Plate") if FROZEN else ROOT / "Components/BambuPlatePreview/Web"
ICON = ROOT / ("PandaKit.png" if FROZEN else "Assets/PandaKit.png")
sys.path.insert(0, str(ENGINE))

from blender_runtime import find_blender
import container_model
import match
import mixing
import object_workspace
import project
from studio_paths import default_studio, helper, studio_binary

MODEL_FILTER = "3D (*.obj *.glb *.gltf *.ply *.stl *.fbx *.svg *.3mf *.amf *.step *.stp)"
SLICE_FILTER = "G-code / 3MF (*.gcode *.3mf)"


def folder(root):
    path = root / str(uuid4())
    path.mkdir()
    return path


def find_exe(configured, name):
    if name == "blender":
        found = find_blender(configured)
        if found:
            return found
        raise ValueError("请在首页的「3D渲染引擎」中设置 Blender。 / Set up Blender under 3D rendering engine on the home screen.")
    if configured and Path(configured).is_file():
        return Path(configured)
    found = shutil.which(name)
    if found:
        return Path(found)
    if name == "bambu-studio" and studio_binary(default_studio()).is_file():
        return studio_binary(default_studio())
    raise ValueError(f"请在「设置」选择 {name} / Select {name} in Settings.")


def model_filter(engine):
    if engine == "builtin":
        return "3D (*.obj *.glb *.gltf *.ply *.stl *.3mf *.amf)"
    return MODEL_FILTER


def run_external(args):
    env = os.environ.copy()
    env.pop("PYTHONPATH", None)
    env.pop("PYTHONHOME", None)
    proc = subprocess.run(list(map(str, args)), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env,
                          creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    if proc.returncode:
        raise ValueError(proc.stdout.decode("utf-8", "replace")[-1600:] or f"Exit {proc.returncode}")


def model_kind(path):
    if path.suffix.lower() == ".3mf":
        with ZipFile(path) as archive:
            items = set(archive.namelist())
        if any(n.lower().endswith(".gcode") for n in items):
            return "plate"
        if "Metadata/color_match.json" in items:
            return "restore"
        if "Metadata/project_settings.config" in items:
            return "object"
    return "import"


BLENDER_FORMATS = {".obj", ".glb", ".gltf", ".ply", ".stl", ".fbx", ".svg", ".step", ".stp"}


BUILTIN_FORMATS = {".obj", ".glb", ".gltf", ".ply", ".stl"}


def requires_blender(path, kind, engine="blender"):
    if engine == "builtin":
        return False
    return kind == "import" and path.suffix.lower() in BLENDER_FORMATS


class ColorSession:
    def __init__(self, root, source, studio=None):
        self.root, self.source = root, source
        self.studio = studio or default_studio()
        self.mesh = self.groups = self.palette = None
        self.palette_source = None

    def load_palette(self, source, source_id):
        out = folder(self.root)
        match.palette(source, out, self.studio)
        self.palette, self.palette_source = out, source
        return dict(id=out.name, items=project.load(out / "palette.json"), sourceID=source_id,
                    name=source.stem if source_id != "sample" else "P1S · PLA")

    def groups_message(self, recovered=False):
        g = self.groups
        data = project.load(g / "restore.json") if recovered else {}
        data.update(mesh=self.mesh.name, id=g.name, items=project.load(g / "groups.json"),
                    hasBase=(g / "base.bin").exists(), hasTarget=(g / "target.bin").exists(),
                    recovered=recovered)
        if (g / "stats.json").exists():
            data["stats"] = project.load(g / "stats.json")
        if (g / "retained.json").exists():
            data["retained"] = project.load(g / "retained.json")
        return data

    def regroup(self, count, smooth, gap, edits=None):
        out = folder(self.root)
        match.group(self.mesh, out, count, smooth, gap)
        if self.groups is not None:
            match.retain_selections(self.mesh, self.groups, out, edits or [])
        self.groups = out
        return self.groups_message()

    def load(self, kind, ids, blender, step, palette_source=None, engine="blender"):
        mesh = folder(self.root)
        if kind == "object":
            grouping, palette = folder(self.root), folder(self.root)
            object_workspace.prepare(self.source, json.dumps(ids), mesh, grouping, palette)
            self.mesh, self.groups, self.palette = mesh, grouping, palette
            self.palette_source = self.source
            slots = dict(id=palette.name, items=project.load(palette / "palette.json"),
                         sourceID="object", name=self.source.stem)
        elif kind == "restore":
            grouping = folder(self.root)
            match.restore(self.source, mesh, grouping)
            self.mesh, self.groups = mesh, grouping
            slots = self.load_palette(self.source, "file")
        else:
            suffix = self.source.suffix.lower()
            if suffix in (".3mf", ".amf"):
                container_model.extract(self.source, mesh)
            elif engine == "builtin" and suffix in BUILTIN_FORMATS:
                import builtin_model
                builtin_model.extract(self.source, mesh)
            elif requires_blender(self.source, kind, engine):
                app = find_exe(blender, "blender")
                path = self.source
                flags = []
                if suffix in (".step", ".stp"):
                    if not step or not Path(step).is_file():
                        raise ValueError("请在设置中选择安装了 cadquery-ocp 的 Python / Select a Python with cadquery-ocp in Settings.")
                    path = mesh / "converted.glb"
                    run_external([step, ENGINE / "step_model.py", self.source, path])
                    flags = ["--cad-z-up"]
                run_external([app, "--background", "--factory-startup", "--disable-autoexec",
                              "--python-exit-code", "1", "--python", ENGINE / "read_model.py", "--",
                              path, mesh, *flags])
            else:
                raise ValueError(f"不支持的模型格式 / Unsupported model format: {suffix}")
            self.mesh, self.groups = mesh, None
            self.regroup(4, 5, 0)
            slots = self.load_palette(palette_source or ENGINE / "default.config",
                                      "file" if palette_source else "sample")
        return [("palette", slots), ("mesh", dict(id=mesh.name, info=project.load(mesh / "mesh.json"))),
                ("groups", self.groups_message(kind in ("object", "restore")))]

    def catalog(self, source=None):
        with ZipFile(source or self.source) as archive:
            objs, _ = project.chooser_catalog(archive)
        return [{k: o[k] for k in ("name", "id", "instances", "thumbnail") if k in o} for o in objs]

    def mix(self, msg):
        out = folder(self.root)
        request = out / "request.json"
        project.dump(request, msg)
        mixing.run(self.palette, request, out, self.studio)
        data = project.load(out / "mix.json")
        if data.get("changed"):
            data["id"] = out.name
        return out, dict(data, token=msg["token"])

    def save(self, dest, msg, edit, *, copy=False):
        if msg["palette"] != self.palette.name or msg["group"] != self.groups.name:
            raise ValueError("配色已变动，请重试 / Selection changed. Try again.")
        req = folder(self.root) / "request.json"
        project.dump(req, msg)
        if edit:
            object_workspace.save(self.source, self.mesh, self.groups, self.palette, req, dest, copy=copy)
        else:
            match.export(self.mesh, self.groups, self.palette, req, dest)

    def model_for_project(self, msg, config):
        if not config or msg["palette"] != self.palette.name or msg["group"] != self.groups.name:
            raise ValueError("目标项目或耗材已变化，请刷新。 / Refresh the destination project and filaments.")
        out = folder(self.root)
        request = out / "request.json"
        project.dump(request, msg)
        palette = self.palette
        if (palette / "printer.studio-presets").exists():
            from device_palette import remap_to_project
            palette = folder(self.root)
            match.palette(config, palette, self.studio)
            remap_to_project(self.palette, palette, request)
        match.check_target(palette, config, request, self.studio)
        file = out / (self.source.stem[:90] + ".3mf")
        match.export(self.mesh, self.groups, palette, request, file, model_only=True)
        return file, palette, request


def plates(source):
    if source.suffix.lower() == ".gcode":
        return {"1": None}
    with ZipFile(source) as z:
        items = {m[1]: f.filename for f in z.infolist()
                 if (m := re.fullmatch(r"Metadata/plate_([1-9][0-9]*)\.gcode", f.filename))
                 and 0 < f.file_size <= 1_500_000_000}
    if not items:
        raise ValueError("此项目没有切片。请在 Studio 导出已切片打印盘。 / Export a sliced plate from Studio.")
    return dict(sorted(items.items(), key=lambda row: int(row[0])))


def load_plate(source, member, out):
    code = source
    if member:
        code = out / "plate.gcode"
        with ZipFile(source) as z, z.open(member) as src, code.open("wb") as dest:
            shutil.copyfileobj(src, dest)
    with code.open("rb") as f:
        lines = f.read(1024 * 1024).decode("utf-8", "replace").splitlines()
    fields = {}
    slots = []
    for line in lines:
        if line.startswith("; filament:"):
            slots = [int(s)-1 for s in line.partition(":")[2].split(",") if s.strip().isdigit()]
        if line.startswith("; CONFIG_BLOCK_END"):
            break
        if line.startswith("; ") and " = " in line:
            key, value = line[2:].split(" = ", 1)
            fields[key] = [v.strip(' "') for v in value.split(";")]
    run_external([helper("plate-paths"), code, out / "paths.bin"])
    return dict(paths=f"panda://app/data/{out.name}/paths.bin", detail=source.name,
                colors=[s[:7].upper() for s in fields.get("filament_colour", [])],
                types=fields.get("filament_type", []), slots=slots)
