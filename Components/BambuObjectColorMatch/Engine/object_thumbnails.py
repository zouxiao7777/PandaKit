"""Small orthographic previews of the individual printable meshes in a Studio catalog."""

from array import array
import base64
from collections import defaultdict
from functools import lru_cache
import struct
from xml.parsers import expat
import zlib

import numpy as np


def read_meshes(stream, wanted):
    """Read a shared resource once, skipping paint subdivisions and unrelated meshes."""
    meshes = {}
    current = None

    def start(tag, attrs):
        nonlocal current
        tag = tag.rsplit(" ", 1)[-1]
        if tag == "object":
            ident = attrs.get("id")
            current = (array("f"), array("I")) if ident in wanted else None
            if current is not None:
                meshes[ident] = current
        elif current is not None:
            if tag == "vertex":
                current[0].extend((float(attrs["x"]), float(attrs["y"]), float(attrs["z"])))
            elif tag == "triangle":
                current[1].extend((int(attrs["v1"]), int(attrs["v2"]), int(attrs["v3"])))

    def end(tag):
        nonlocal current
        if tag.rsplit(" ", 1)[-1] == "object":
            current = None

    parser = expat.ParserCreate(namespace_separator=" ")
    parser.StartElementHandler = start
    parser.EndElementHandler = end
    parser.ParseFile(stream)
    return {key: (np.frombuffer(v, np.float32).reshape(-1, 3),
                  np.frombuffer(f, np.uint32).reshape(-1, 3)) for key, (v, f) in meshes.items()}


# Camera to the front-right, with the model's Z axis up.
RIGHT = np.array([0.82, 0.57, 0.0])
RIGHT /= np.linalg.norm(RIGHT)
TOWARDS = np.array([RIGHT[1], -RIGHT[0], 0.55])
TOWARDS /= np.linalg.norm(TOWARDS)
CAMERA = np.stack([RIGHT, np.cross(RIGHT, TOWARDS), TOWARDS], axis=1)
SIZE = 112


def draw_faces(points, faces, depth, pixels):
    """Rasterize a batch of triangles at pixel centers, retaining the nearest surface."""
    tri = points[faces]
    low = np.ceil(tri[:, :, :2].min(axis=1)).astype(int).clip(0, SIZE - 1)
    high = np.floor(tri[:, :, :2].max(axis=1)).astype(int).clip(0, SIZE - 1)
    width, height = np.maximum(high - low + 1, 0).T
    normal = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    area = width * height
    area[np.abs(normal[:, 2]) < 1e-9] = 0
    offsets = np.cumsum(area)
    start = 0
    while start < len(tri):
        # Bound temporary pixel arrays even for full-frame triangles.
        before = offsets[start - 1] if start else 0
        end = np.searchsorted(offsets, before + 128_000, side="right")
        ids = np.repeat(np.arange(start, end), area[start:end])
        if ids.size:
            local = np.arange(before, offsets[end - 1]) - (offsets[ids] - area[ids])
            x = low[ids, 0] + local % width[ids]
            y = low[ids, 1] + local // width[ids]
            a, b, c = np.moveaxis(tri[ids], 1, 0)
            u = ((b[:, 0] - x) * (c[:, 1] - y) - (b[:, 1] - y) * (c[:, 0] - x)) / normal[ids, 2]
            v = ((c[:, 0] - x) * (a[:, 1] - y) - (c[:, 1] - y) * (a[:, 0] - x)) / normal[ids, 2]
            w = 1 - u - v
            inside = (u >= -1e-7) & (v >= -1e-7) & (w >= -1e-7)
            z = (u * a[:, 2] + v * b[:, 2] + w * c[:, 2])[inside]
            pos = (y * SIZE + x)[inside]
            np.maximum.at(depth, pos, z)
            visible = z >= depth[pos]
            visible_faces = ids[inside][visible]
            n = normal[visible_faces]
            # Also light meshes whose source triangle winding is reversed.
            light = (n @ [-0.43, -0.55, 0.71]) * np.sign(n[:, 2]) / np.linalg.norm(n, axis=1)
            pixels[pos[visible]] = np.clip(122 + 102 * light, 45, 225).astype(np.uint8)
        start = end


def render(parts):
    bounds = [(points.min(0), points.max(0)) for points, _ in parts]
    low, high = np.min([b[0] for b in bounds], 0), np.max([b[1] for b in bounds], 0)
    span = max((high - low)[:2])
    if not np.isfinite(span) or span <= 0:
        return None
    factor = (SIZE - 10) / span
    depth = np.full(SIZE * SIZE, -np.inf)
    pixels = np.zeros(SIZE * SIZE, np.uint8)
    for points, faces in parts:
        points = (points - (low + high) / 2) * factor
        points[:, :2] += (SIZE - 1) / 2
        for start in range(0, len(faces), 8192):
            draw_faces(points, faces[start:start + 8192], depth, pixels)
    if not pixels.any():
        return None
    # Grayscale PNG, with zero reserved for transparent background.
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))

    rows = np.pad(pixels.reshape(SIZE, SIZE), ((0, 0), (1, 0)))
    header = struct.pack(">IIBBBBB", SIZE, SIZE, 8, 0, 0, 0, 0)
    png = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"tRNS", b"\0\0")
           + chunk(b"IDAT", zlib.compress(rows.tobytes())) + chunk(b"IEND", b""))
    return "data:image/png;base64," + base64.b64encode(png).decode("ascii")


def add_thumbnails(archive, objects, affine):
    wanted = defaultdict(set)
    for obj in objects:
        for part in obj["parts"]:
            wanted[part["path"]].add(part["id"])

    @lru_cache(maxsize=1)
    def meshes(path):
        with archive.open(path) as stream:
            return read_meshes(stream, wanted[path])

    for obj in objects:
        parts = []
        try:
            for part in obj["parts"]:
                vertices, faces = meshes(part["path"])[part["id"]]
                if not len(faces) or not len(vertices):
                    continue
                projected = affine(affine(vertices, part["transform"]), obj["transform"]) @ CAMERA
                parts.append((projected, faces))
            if parts:
                thumbnail = render(parts)
                if thumbnail:
                    obj["thumbnail"] = thumbnail
        except (KeyError, ValueError, IndexError, OverflowError, expat.ExpatError):
            # One unsupported resource must not hide other editable objects.
            continue
