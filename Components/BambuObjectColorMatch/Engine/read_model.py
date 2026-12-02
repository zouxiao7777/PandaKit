"""Run inside Blender. Bake source colour on the triangles shared by preview and export."""

import json
import mmap
import re
import sys
from pathlib import Path
from tempfile import TemporaryDirectory

import bpy
import numpy as np


def array_of(collection, attr, width, dtype):
    data = np.empty(len(collection) * width, dtype=dtype)
    collection.foreach_get(attr, data)
    return data.reshape(-1, width)


def to_srgb(linear):
    linear = np.clip(linear, 0, 1)
    return np.where(
        linear <= 0.0031308, 12.92 * linear, 1.055 * linear ** (1 / 2.4) - 0.055
    )


def base_material(material):
    if not material:
        return np.ones(3), None
    base = np.asarray(material.diffuse_color[:3])
    if not material.use_nodes:
        return base, None
    shader = next(
        (n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None
    )
    if not shader:
        diffuse = next((n for n in material.node_tree.nodes if n.type == "BSDF_DIFFUSE"), None)
        if diffuse and not diffuse.inputs["Color"].is_linked:
            return np.asarray(diffuse.inputs["Color"].default_value[:3]), None
        raise ValueError("Only base-color materials are supported: " + material.name)
    socket = shader.inputs["Base Color"]
    if not socket.is_linked:
        return np.asarray(socket.default_value[:3]), None
    node = socket.links[0].from_node
    if node.type == "TEX_IMAGE":
        if not node.image or not node.image.has_data and not node.image.size[0]:
            raise ValueError("Missing texture: " + material.name)
        if node.projection != "FLAT" or (
            node.inputs["Vector"].is_linked
            and node.inputs["Vector"].links[0].from_node.type != "UVMAP"
        ):
            raise ValueError("Unsupported texture projection: " + material.name)
        return np.ones(3), node
    if node.type in ("VERTEX_COLOR", "ATTRIBUTE"):
        return np.ones(3), None
    raise ValueError("Bake the Base Color node into an image first: " + material.name)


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


def stl_parts(source):
    # Blender combines every ASCII "solid" into one mesh; import each block
    # separately so validation (e.g. removal of degenerate triangles) stays local.
    with source.open("rb") as stream:
        header = stream.read(512)
        if b"\0" in header or not header.lstrip().lower().startswith(b"solid"):
            yield source, None
            return
        with mmap.mmap(stream.fileno(), 0, access=mmap.ACCESS_READ) as data:
            solids = [(m.start(), m[1].strip().decode("utf-8", "replace"))
                      for m in re.finditer(rb"(?im)^[ \t]*solid\b([^\r\n]*)", data)]
            if len(solids) <= 1:
                yield source, solids[0][1] if solids else None
                return
            ends = [start for start, _ in solids[1:]] + [len(data)]
            with TemporaryDirectory() as directory, memoryview(data) as contents:
                part = Path(directory) / "part.stl"
                for index, ((start, name), end) in enumerate(zip(solids, ends)):
                    part.write_bytes(contents[start:end])
                    yield part, name or f"{source.stem} {index + 1}"


def extract(source, out, cad_z_up=False):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    suffix = source.suffix.lower()
    source_names = {}
    if suffix == ".obj":
        bpy.ops.wm.obj_import(filepath=str(source), use_split_objects=True, use_split_groups=False)
    elif suffix in (".glb", ".gltf"):
        bpy.ops.import_scene.gltf(filepath=str(source))
    elif suffix == ".fbx":
        bpy.ops.wm.fbx_import(filepath=str(source))
    elif suffix == ".svg":
        bpy.ops.import_curve.svg(filepath=str(source))
        curves = [o for o in bpy.context.scene.objects if o.type == "CURVE"]
        bpy.ops.object.select_all(action="DESELECT")
        for obj in curves:
            obj.data.dimensions = "2D"
            obj.data.fill_mode = "BOTH"
            obj.data.extrude = .0005
            obj.select_set(True)
        if curves:
            bpy.context.view_layer.objects.active = curves[0]
            bpy.ops.object.convert(target="MESH")
    elif suffix == ".stl":
        for path, name in stl_parts(source):
            bpy.ops.wm.stl_import(filepath=str(path))
            if name:
                source_names.update((obj, name) for obj in bpy.context.selected_objects)
    elif suffix == ".ply":
        bpy.ops.wm.ply_import(filepath=str(source))
    else:
        raise ValueError("Supported models: OBJ, GLB, glTF, PLY")
    objects = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    if not objects:
        raise ValueError("No mesh found")
    total = sum(len(o.data.polygons) for o in objects)
    vertices, triangles, colors = [], [], []
    model_objects = []
    offset = face_offset = 0
    for ordinal, obj in enumerate(objects):
        mesh = obj.data
        mesh.calc_loop_triangles()
        verts = array_of(mesh.vertices, "co", 3, np.float32)
        matrix = np.array(obj.matrix_world, dtype=np.float32)
        verts = verts @ matrix[:3, :3].T + matrix[:3, 3]
        if cad_z_up:
            # OCCT 7.7 writes STEP coordinates directly to the glTF accessors.
            # Undo the glTF importer's Y-up conversion to retain CAD Z and mm.
            verts = verts[:, [0, 2, 1]].copy()
            verts[:, 2] *= -1
        faces = array_of(mesh.loop_triangles, "vertices", 3, np.int32)
        if not len(faces):
            continue
        loops = array_of(mesh.loop_triangles, "loops", 3, np.int32)
        material = array_of(mesh.loop_triangles, "material_index", 1, np.int32).ravel()
        slots = [base_material(slot.material) for slot in obj.material_slots] or [
            (np.ones(3), None)
        ]
        uv = None
        if any(tex for base, tex in slots):
            names = {
                n.inputs["Vector"].links[0].from_node.uv_map
                for _, n in slots
                if n and n.inputs["Vector"].is_linked
            }
            if len(names) > 1:
                raise ValueError("Multiple texture coordinate sets on one mesh")
            layer = (
                mesh.uv_layers.get(next(iter(names)))
                if names
                else mesh.uv_layers.active
            )
            if layer is None:
                raise ValueError("Missing UV coordinates: " + obj.name)
            uv = array_of(layer.data, "uv", 2, np.float32)[loops]
        tint = None
        attr = mesh.color_attributes.active_color
        if attr and attr.domain in ("POINT", "CORNER"):
            tint = array_of(attr.data, "color", 4, np.float32)[:, :3][
                faces if attr.domain == "POINT" else loops
            ]
        levels = 0
        if uv is not None or tint is not None:
            budget = max(1, int(180000 * len(faces) / max(total, 1)))
            while len(faces) * 4 <= budget and levels < 8:
                verts, faces, uv, tint, material = subdivide(
                    verts, faces, uv, tint, material
                )
                levels += 1
        rgb = np.empty((len(faces), 3), dtype=np.float32)
        for index, (base, node) in enumerate(slots):
            selected = np.flatnonzero(material == index)
            if not len(selected):
                continue
            rgb[selected] = base
            if node:
                img = node.image
                width, height = img.size[:]
                if not width or not height:
                    raise ValueError("Missing texture: " + img.name)
                if node.extension not in ("REPEAT", "EXTEND", "MIRROR"):
                    raise ValueError("Unsupported texture wrapping: " + node.extension)
                # Match the base-colour texel at the triangle centre; small meshes
                # have already been subdivided to represent spatial texture detail.
                coord = uv[selected].mean(axis=1)
                if node.extension == "REPEAT":
                    coord %= 1
                elif node.extension == "MIRROR":
                    coord = 1 - np.abs(coord % 2 - 1)
                xx = np.clip((coord[:, 0] * width).astype(int), 0, width - 1)
                yy = np.clip((coord[:, 1] * height).astype(int), 0, height - 1)
                # Byte-backed sRGB image buffers expose encoded samples via
                # Blender RNA. Decode exactly once before multiplying vertex tints.
                try:
                    import OpenImageIO as oiio
                except ImportError:
                    oiio = None

                file = bpy.path.abspath(img.filepath)
                reader = (
                    oiio.ImageInput.open(file)
                    if oiio and not img.packed_file and Path(file).is_file() and not img.is_float
                    else None
                )
                if reader:
                    try:
                        pixels = reader.read_image(format=oiio.UINT8)
                        sample = (
                            pixels[height - 1 - yy, xx, :3].astype(np.float32) / 255
                        )
                    finally:
                        reader.close()
                else:
                    data = np.empty(width * height * img.channels, dtype=np.float32)
                    img.pixels.foreach_get(data)
                    sample = data.reshape(height, width, img.channels)[yy, xx, :3]
                if not img.is_float and img.colorspace_settings.name == "sRGB":
                    sample = np.where(
                        sample <= 0.04045,
                        sample / 12.92,
                        ((sample + 0.055) / 1.055) ** 2.4,
                    )
                rgb[selected] *= sample
        if tint is not None:
            rgb *= tint.mean(axis=1)
        if np.linalg.det(matrix[:3, :3]) < 0:
            faces = faces[:, [0, 2, 1]]
        # Material/normal seams may have duplicate indices. Color is baked onto
        # faces by now; weld positions within this object for edge connectivity.
        verts, index_map = np.unique(verts, axis=0, return_inverse=True)
        faces = index_map.ravel()[faces]
        vertices.append(verts)
        triangles.append(faces + offset)
        colors.append(np.rint(255 * to_srgb(rgb)).astype(np.uint8))
        model_objects.append(dict(id=f"mesh-{ordinal}", name=source_names.get(obj, obj.name),
                                  start=face_offset, count=len(faces)))
        offset += len(verts)
        face_offset += len(faces)
    vertices = np.concatenate(vertices).astype("<f4")
    faces = np.concatenate(triangles).astype("<u4")
    colors = np.concatenate(colors)
    if not np.isfinite(vertices).all() or not len(faces):
        raise ValueError("Invalid or empty mesh")
    low, high = vertices.min(axis=0), vertices.max(axis=0)
    if high[2] <= low[2]:
        raise ValueError("The model has no printable height")
    vertices.tofile(out / "vertices.bin")
    faces.tofile(out / "faces.bin")
    colors.tofile(out / "rgb.bin")
    unit = 1000 if suffix in (".glb", ".gltf", ".fbx", ".svg") else 1
    height = float(high[2] - low[2]) * unit
    meta = dict(
        name=source.stem,
        faces=len(faces),
        vertices=len(vertices),
        modelObjects=model_objects,
        bounds=[*low.tolist(), *high.tolist()],
        height=round(height, 4) if height >= 3 or suffix not in (".obj", ".ply") else 100.0,
        unitless=suffix in (".obj", ".ply"),
        rawHeight=float(high[2] - low[2]),
    )
    (out / "mesh.json").write_text(json.dumps(meta, ensure_ascii=False), encoding="utf-8")


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1 :]
    extract(Path(args[0]), Path(args[1]), "--cad-z-up" in args[2:])
