"""Import ordinary 3MF meshes/components and AMF material-colored solids."""
import json
from pathlib import Path
import sys
from xml.etree import ElementTree as X
from zipfile import ZipFile, is_zipfile
import numpy as np

UNITS = {"micron": .001, "millimeter": 1, "centimeter": 10, "inch": 25.4, "foot": 304.8, "feet": 304.8, "meter": 1000}


def hexcolor(value):
    return [int(value[i:i+2], 16) for i in (1, 3, 5)]


def transform(item):
    matrix = np.eye(4)
    if item.get("transform"):
        matrix[:, :3] = np.array(list(map(float, item.get("transform").split()))).reshape(4, 3)
    return matrix


def standard_3mf(src):
    with ZipFile(src) as archive:
        rel = X.fromstring(archive.read("_rels/.rels"))
        main = next(n.get("Target").lstrip("/") for n in rel if n.get("Type", "").endswith("/3dmodel"))
        # XML prefixes are optional and do not contribute to model semantics.
        root = X.fromstring(archive.read(main))
        resources = {n.get("id"): n for n in root.find("{*}resources")}
        unit = UNITS[root.get("unit", "millimeter")]
        palette = {}
        for key, node in resources.items():
            if node.tag.split("}")[-1] in ("basematerials", "colorgroup"):
                palette[key] = [hexcolor(c.get("displaycolor") or c.get("color")) for c in node]
        def read(obj_id, matrix, parents, occurrence):
            if obj_id in parents:
                raise ValueError("Cyclic 3MF components")
            node = resources[obj_id]
            if node.find("{*}components") is not None:
                for index, item in enumerate(node.find("{*}components")):
                    if any(k.endswith("}path") for k in item.attrib):
                        raise ValueError("External 3MF component: open as a saved Studio project")
                    yield from read(item.get("objectid"), transform(item) @ matrix, parents | {obj_id},
                                    f"{occurrence}/{index}")
                return
            m = node.find("{*}mesh")
            verts = np.array([[float(v.get(k)) for k in "xyz"] for v in m.find("{*}vertices")])
            faces, colors = [], []
            for tri in m.find("{*}triangles"):
                faces.append([int(tri.get(k)) for k in ("v1","v2","v3")])
                key = tri.get("pid", node.get("pid"))
                if key is None:
                    colors.append([255,255,255])
                elif key in palette:
                    p = int(tri.get("p1", node.get("pindex", "0")))
                    colors.append(np.mean([palette[key][int(tri.get(k, p))] for k in ("p1","p2","p3")], axis=0))
                else:
                    raise ValueError("此 3MF 的纹理或复合材质需先在 Studio 导入并保存项目 / Import textured or composite 3MF in Studio and save the project")
            if not faces:
                return
            if np.linalg.det(matrix[:3,:3]) < 0:
                faces = np.asarray(faces)[:, [0,2,1]]
            name = node.get("name") or f"Object {obj_id}"
            yield occurrence, name, (verts @ matrix[:3,:3] + matrix[3,:3]) * unit, faces, colors
        for index, item in enumerate(root.find("{*}build")):
            yield from read(item.get("objectid"), transform(item), set(), f"build-{index}")


def amf(src):
    if is_zipfile(src):
        with ZipFile(src) as archive:
            member = next(n for n in archive.namelist() if n.lower().endswith((".amf", ".xml")))
            root = X.fromstring(archive.read(member))
    else:
        root = X.parse(src).getroot()
    for elem in root.iter():
        elem.tag = elem.tag.split("}")[-1]
    if root.find("constellation") is not None or root.find(".//texmap") is not None:
        raise ValueError("AMF texture or constellation requires conversion to a Studio project")
    def color(node, default):
        c = node.find("color")
        return [255*float(c.findtext(k)) for k in "rgb"] if c is not None else default
    materials = {m.get("id"):color(m, [255]*3) for m in root.findall("material")}
    for index, obj in enumerate(root.findall("object")):
        base = color(obj, [255]*3)
        m = obj.find("mesh")
        vertices = m.findall("vertices/vertex")
        verts = np.array([[float(v.findtext("coordinates/"+k)) for k in "xyz"] for v in vertices])
        corners = [color(v, None) for v in vertices]
        faces, colors = [], []
        for volume in m.findall("volume"):
            fill = color(volume, materials.get(volume.get("materialid"), base))
            for tri in volume.findall("triangle"):
                indices = [int(tri.findtext(k)) for k in ("v1","v2","v3")]
                faces.append(indices)
                colors.append(color(tri, np.mean([corners[i] or fill for i in indices], axis=0)))
        obj_id = obj.get("id", str(index))
        name = (obj.findtext("metadata[@type='name']") or "").strip() or f"Object {obj_id}"
        yield f"amf-{index}", name, verts * UNITS[root.get("unit", "millimeter")], faces, colors


def extract(src, out):
    geometries = standard_3mf(src) if src.suffix.lower() == ".3mf" else amf(src)
    vertices, faces, colors, model_objects = [], [], [], []
    offset = face_offset = 0
    for obj_id, name, v, f, c in geometries:
        f = np.asarray(f, dtype=np.int64)
        if not len(f):
            continue
        if f.min() < 0 or f.max() >= len(v) or not np.isfinite(v).all():
            raise ValueError("Invalid mesh")
        vertices.append(v)
        faces.append(f + offset)
        offset += len(v)
        colors.append(c)
        model_objects.append(dict(id=obj_id, name=name, start=face_offset, count=len(f)))
        face_offset += len(f)
    if not faces:
        raise ValueError("No mesh triangles found")
    v = np.concatenate(vertices).astype("<f4")
    f = np.concatenate(faces).astype("<u4")
    rgb = np.clip(np.rint(np.concatenate(colors)), 0, 255).astype("u1")
    low, high = v.min(0).tolist(), v.max(0).tolist()
    h = high[2] - low[2]
    if h <= 0:
        raise ValueError("The model has no printable height")
    v.tofile(out / "vertices.bin")
    f.tofile(out / "faces.bin")
    rgb.tofile(out / "rgb.bin")
    meta = dict(name=src.stem, faces=len(f), vertices=len(v), bounds=low+high, height=h,
                rawHeight=h, unitless=False, modelObjects=model_objects)
    (out / "mesh.json").write_text(json.dumps(meta, ensure_ascii=False), encoding="utf-8")

if __name__ == "__main__":
    extract(*map(Path, sys.argv[1:]))
