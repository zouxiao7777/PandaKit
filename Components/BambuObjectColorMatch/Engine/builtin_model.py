"""Bake portable mesh formats into Color Match's Z-up triangle buffers."""
import argparse
import io
import json
import re
import shutil
import struct
import tempfile
from pathlib import Path

import numpy as np
import trimesh


DENSE_OBJ_BYTES = 8 * 1024 * 1024


def gltf_scene(source):
    # Trimesh retains the texture image and UVs but drops the glTF sampler.
    # Tag materials before import so unnamed materials and shared images stay distinct.
    binary = source.suffix.lower() == ".glb"
    with source.open("rb") as stream:
        if binary:
            magic, version, _, size, kind = struct.unpack("<4sIII4s", stream.read(20))
            if (magic, version, kind) != (b"glTF", 2, b"JSON"):
                raise ValueError("Invalid glTF 2 binary header")
            header = json.loads(stream.read(size))
        else:
            header = json.load(stream)
        wraps = {}
        for index, mat in enumerate(header.get("materials", [])):
            color = mat.get("pbrMetallicRoughness", {}).get("baseColorTexture")
            if color is None:
                continue
            sampler = header["textures"][color["index"]].get("sampler")
            if sampler is not None:
                spec = header["samplers"][sampler]
                wraps[str(index)] = (spec.get("wrapS", 10497), spec.get("wrapT", 10497))
        if not any(pair != (10497, 10497) for pair in wraps.values()):
            return trimesh.load_scene(source, process=False)
        for index, mat in enumerate(header["materials"]):
            mat["name"] = str(index)
        data = json.dumps(header, separators=(",", ":")).encode()
        with tempfile.SpooledTemporaryFile(max_size=4 * 1024 * 1024) as tagged:
            if binary:
                data += b" " * (-len(data) % 4)
                remaining = source.stat().st_size - stream.tell()
                tagged.write(struct.pack("<4sIII4s", b"glTF", 2, 20 + len(data) + remaining, len(data), b"JSON"))
            tagged.write(data)
            if binary:
                shutil.copyfileobj(stream, tagged)
            tagged.seek(0)
            scene = trimesh.load_scene(tagged, file_type=source.suffix[1:].lower(),
                                       resolver=trimesh.resolvers.FilePathResolver(source), process=False)
    for mesh in scene.geometry.values():
        mat = getattr(getattr(mesh, "visual", None), "material", None)
        name = getattr(mat, "name", None)
        if name in wraps:
            mat.pandakit_wrap = wraps[name]
    return scene


def vertex_color_obj(source):
    """Read the common single-object, vertex-colored triangle export in bounded batches."""
    vertices, colors, faces = [], [], []
    name = None
    indexed_normals = None
    with source.open("rb") as stream:
        while lines := stream.readlines(2 * 1024 * 1024):
            positions, triangles = [], []
            for line in lines:
                if line.startswith(b"v "):
                    if line.count(b" ") != 6:
                        return None
                    positions.append(line[2:])
                elif line.startswith(b"f "):
                    if indexed_normals is None:
                        indexed_normals = b"//" in line
                    if line.count(b" ") != 3 or line.count(b"/") != (6 if indexed_normals else 0):
                        return None
                    triangles.append(line[2:])
                elif line.startswith(b"o "):
                    if name is not None or faces or triangles:
                        return None
                    name = line[2:].strip().decode("utf-8", "replace")
                elif not (line.startswith((b"vn ", b"s ", b"#")) or not line.strip()):
                    # Materials, UVs, groups and other OBJ variants use the general reader.
                    return None
            try:
                if positions:
                    rows = np.fromstring(b"".join(positions), dtype=np.float64, sep=" ").reshape(len(positions), 6)
                    vertices.append(rows[:, :3].copy())
                    colors.append(np.rint(np.clip(rows[:, 3:], 0, 1) * 255).astype(np.uint8))
                if triangles:
                    data = b"".join(triangles)
                    if indexed_normals:
                        data = data.replace(b"//", b" ")
                    cols = 6 if indexed_normals else 3
                    rows = np.fromstring(data, dtype=np.int64, sep=" ").reshape(len(triangles), cols)
                    indices = rows[:, ::2] if indexed_normals else rows
                    if indices.min() < 1:
                        return None
                    faces.append(indices - 1)
            except ValueError:
                return None
    if not faces or not vertices:
        return None
    v, f, rgb = np.concatenate(vertices), np.concatenate(faces), np.concatenate(colors)
    if f.max() >= len(v):
        return None
    used = np.zeros(len(v), dtype=bool)
    used[f] = True
    if not used.all():
        f = (np.cumsum(used) - 1)[f]
        v, rgb = v[used], rgb[used]
    mesh = trimesh.Trimesh(vertices=v, faces=f, vertex_colors=rgb, process=False)
    return [(name or source.stem, [(mesh, np.eye(4))])]


def object_parts(source):
    options = {}
    names = {}
    file = source
    suffix = source.suffix.lower()
    if suffix == ".obj":
        if source.stat().st_size >= DENSE_OBJ_BYTES:
            simple = vertex_color_obj(source)
            if simple is not None:
                return simple
        # Trimesh splits by material as well as object. Give each object an
        # unambiguous prefix so we can reassemble its material chunks after baking.
        def rename(match):
            key = f"part{len(names)}"
            names[key] = match[1].strip().decode("utf-8", "replace") or source.stem
            return b"o " + key.encode()

        data = re.sub(rb"(?m)^[ \t]*o[ \t]+([^\r\n]*)", rename, source.read_bytes())
        file = io.BytesIO(b"o unnamed\n" + data)
        names["unnamed"] = source.stem
        options.update(file_type="obj", resolver=trimesh.resolvers.FilePathResolver(source),
                       split_objects=True)
    scene = (gltf_scene(source) if suffix in (".glb", ".gltf")
             else trimesh.load_scene(file, process=False, **options))
    objects = {}
    for node in scene.graph.nodes_geometry:
        matrix, geometry = scene.graph[node]
        mesh = scene.geometry[geometry]
        if not isinstance(mesh, trimesh.Trimesh) or not len(mesh.faces):
            continue
        key = node
        if suffix == ".obj":
            key = node.split("_", 1)[0]
        elif mesh.metadata.get("from_gltf_primitive"):
            key = scene.graph.transforms.parents[node]
        name = names.get(key, source.stem if key == source.name else key)
        objects.setdefault(key, (name, []))[1].append((mesh, matrix))
    return objects.values()


def to_srgb(linear):
    linear = np.clip(linear, 0, 1)
    return np.where(
        linear <= 0.0031308, 12.92 * linear, 1.055 * linear ** (1 / 2.4) - 0.055
    )


def subdivide(verts, faces, uv, tint, material):
    # Share edge midpoints across faces. UVs and corner colours keep their seams.
    edges = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])
    edges.sort(axis=1)
    unique, inverse = np.unique(edges, axis=0, return_inverse=True)
    e01, e12, e20 = (inverse.ravel() + len(verts)).reshape(3, -1)
    v0, v1, v2 = faces.T
    faces = np.concatenate(
        [
            np.column_stack(t)
            for t in ((v0, e01, e20), (e01, v1, e12), (e20, e12, v2), (e01, e12, e20))
        ]
    ).astype("int32")
    verts = np.concatenate([verts, (verts[unique[:, 0]] + verts[unique[:, 1]]) * 0.5])

    def corners(a):
        if a is None:
            return None
        p, q, r = a[:, 0], a[:, 1], a[:, 2]
        u, v, w = (p + q) * 0.5, (q + r) * 0.5, (r + p) * 0.5
        return np.concatenate(
            [np.stack(t, axis=1) for t in ((p, u, w), (u, q, v), (w, v, r), (u, v, w))]
        )

    return verts, faces, corners(uv), corners(tint), np.tile(material, 4)


def linear(rgb):
    return np.where(rgb <= .04045, rgb / 12.92, ((rgb + .055) / 1.055) ** 2.4)


def bake(mesh, matrix, suffix, total):
    if np.array_equal(matrix, np.eye(4)):
        verts = np.asarray(mesh.vertices, dtype=np.float32)
    else:
        verts = (mesh.vertices @ matrix[:3, :3].T + matrix[:3, 3]).astype(np.float32)
    if suffix in (".obj", ".glb", ".gltf"):
        verts = verts[:, [0, 2, 1]].copy()
        verts[:, 1] *= -1
    faces = np.asarray(mesh.faces)
    visual = mesh.visual
    image = uv = tint = None
    base = np.ones((1, 3))
    if visual.kind == "texture":
        mat = visual.material
        image = getattr(mat, "baseColorTexture", None) or getattr(mat, "image", None)
        factor = getattr(mat, "baseColorFactor", None)
        if factor is not None:
            base = factor[:3] / 255.
        elif image is None and hasattr(mat, "diffuse"):
            base = mat.diffuse[:3] / 255.
        if image is not None:
            if visual.uv is None:
                raise ValueError("Texture requires UV coordinates")
            uv = np.asarray(visual.uv)[faces]
        if "color" in visual.vertex_attributes:
            tint = np.asarray(visual.vertex_attributes["color"])
    elif visual.kind == "vertex":
        tint = np.asarray(visual.vertex_colors)
    elif visual.kind == "face":
        base = linear(visual.face_colors[:, :3] / 255.)
    if tint is not None:
        values = tint[:, :3].astype(np.float32)
        if np.issubdtype(tint.dtype, np.integer):
            values /= np.iinfo(tint.dtype).max
        if suffix not in (".glb", ".gltf"):
            values = linear(values)
        tint = values[faces]
    base = base.reshape(-1, 3)
    indices = np.arange(len(faces)) if len(base) > 1 else np.zeros(len(faces), int)
    if uv is not None or tint is not None:
        budget = 180000 * len(faces) // total
        for _ in range(8):
            if len(faces) * 4 > budget:
                break
            verts, faces, uv, tint, indices = subdivide(verts, faces, uv, tint, indices)
    rgb = base[indices]
    if uv is not None:
        pixels = np.asarray(image.convert("RGB"))
        h, w = pixels.shape[:2]
        coord = uv.mean(axis=1)
        for axis, mode in enumerate(getattr(mat, "pandakit_wrap", (10497, 10497))):
            value = coord[:, axis]
            if mode == 33071:  # CLAMP_TO_EDGE
                value[:] = np.clip(value, 0, 1)
            elif mode == 33648:  # MIRRORED_REPEAT
                value[:] = 1 - np.abs(value % 2 - 1)
            elif mode == 10497:  # REPEAT
                value %= 1
            else:
                raise ValueError(f"Unsupported glTF texture wrap mode: {mode}")
        x, y = np.minimum((coord * [w, h]).astype(int), [w - 1, h - 1]).T
        rgb *= linear(pixels[h - 1 - y, x] / 255.)
    if tint is not None:
        rgb *= tint.mean(axis=1)
    if np.linalg.det(matrix[:3, :3]) < 0:
        faces = faces[:, [0, 2, 1]]
    return verts, faces, np.rint(255 * to_srgb(rgb)).astype(np.uint8)


def extract(source, out):
    source, out = Path(source), Path(out)
    suffix = source.suffix.lower()
    if suffix not in (".obj", ".glb", ".gltf", ".stl", ".ply"):
        raise ValueError(f"Unsupported model format: {suffix}")
    objects = object_parts(source)
    total = sum(len(mesh.faces) for _, parts in objects for mesh, _ in parts)
    if not total:
        raise ValueError("No mesh found")
    vertices, triangles, colors, rows = [], [], [], []
    offset = start = 0
    for name, parts in objects:
        points, faces = [], []
        local_offset = 0
        for mesh, matrix in parts:
            v, f, rgb = bake(mesh, matrix, suffix, total)
            points.append(v)
            faces.append(f + local_offset)
            colors.append(rgb)
            local_offset += len(v)
        verts, index = np.unique(np.concatenate(points), axis=0, return_inverse=True)
        f = index.ravel()[np.concatenate(faces)] + offset
        vertices.append(verts)
        triangles.append(f)
        rows.append(dict(id=f"mesh-{len(rows)}", name=name, start=start, count=len(f)))
        start += len(f)
        offset += len(verts)
    vertices = np.concatenate(vertices).astype("<f4")
    low, high = vertices.min(axis=0), vertices.max(axis=0)
    if not np.isfinite(vertices).all() or high[2] <= low[2]:
        raise ValueError("Invalid mesh or no printable height")
    raw = float(high[2] - low[2])
    unitless = suffix in (".obj", ".ply")
    height = raw * (1000 if suffix in (".glb", ".gltf") else 1)
    meta = dict(name=source.stem, vertices=len(vertices), faces=start, modelObjects=rows,
                bounds=[*low.tolist(), *high.tolist()], rawHeight=raw, unitless=unitless,
                height=100.0 if unitless and height < 3 else round(height, 4))
    out.mkdir(parents=True, exist_ok=True)
    vertices.tofile(out / "vertices.bin")
    np.concatenate(triangles).astype("<u4").tofile(out / "faces.bin")
    np.concatenate(colors).tofile(out / "rgb.bin")
    (out / "mesh.json").write_text(json.dumps(meta, ensure_ascii=False), encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", metavar="SOURCE")
    parser.add_argument("out", metavar="OUT")
    args = parser.parse_args()
    extract(args.source, args.out)
