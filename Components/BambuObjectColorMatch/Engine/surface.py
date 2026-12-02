"""Adjust quantized paint using only triangles that share an edge."""
import heapq
import os
from studio_paths import helper
from pathlib import Path
import subprocess
import numpy as np


def neighbors(mesh, vertices, faces):
    cache = mesh / "neighbors.npz"
    if cache.exists():
        with np.load(cache) as data:
            return data["ids"], data["length"]
    count = len(faces)
    ids = np.full((count, 3), -1, np.int32)
    length = np.zeros((count, 3), np.float32)
    keys = np.empty((count, 3), np.uint64)
    for i in range(3):
        a, b = faces[:, i], faces[:, (i + 1) % 3]
        keys[:, i] = (np.minimum(a, b).astype(np.uint64) << 32) | np.maximum(a, b)
        length[:, i] = np.linalg.norm(vertices[a] - vertices[b], axis=1)
    keys = keys.ravel()
    order = np.argsort(keys, kind="stable")
    sorted_keys = keys[order]
    # A manifold edge has exactly two incident faces. Leave open edges and
    # non-manifold junctions as boundaries instead of joining unrelated shells.
    starts = np.flatnonzero(np.r_[True, sorted_keys[1:] != sorted_keys[:-1]])
    pairs = starts[np.diff(np.r_[starts, len(order)]) == 2]
    left, right = order[pairs], order[pairs + 1]
    ids.ravel()[left], ids.ravel()[right] = right // 3, left // 3
    np.savez(cache, ids=ids, length=length)
    return ids, length


def smooth_labels(labels, rgb, centers, adjacent, length, strength, color_space):
    labs = color_space(centers).astype("f4")
    # Each candidate pays a perceptual data cost and a shared-boundary cost.
    # Keep input color as an anchor on every pass so small vivid details survive.
    penalty = .038 * strength / 10
    source = color_space(rgb).astype("f4")
    updated = labels.copy()
    for _ in range(1 + strength // 3):
        for start in range(0, len(labels), 90000):
            sl = slice(start, start + 90000)
            adj = adjacent[sl]
            mask = adj >= 0
            nearby = labels[np.maximum(adj, 0)]
            weights = length[sl] * mask
            weights /= np.maximum(weights.sum(1, keepdims=True), 1.e-12)
            candidates = np.column_stack((labels[sl], nearby))
            delta = labs[candidates] - source[sl, None, :]
            cost = np.linalg.norm(delta, axis=2)
            for edge in range(3):
                cost += penalty * weights[:, edge, None] * (candidates != nearby[:, edge, None])
            cost[:, 1:] += (~mask) * 100
            updated[sl] = candidates[np.arange(len(adj)), cost.argmin(1)]
        if np.array_equal(updated, labels):
            break
        labels, updated = updated, labels
    return labels


def merge_fragments(mesh, out, labels, areas, adjacent, length, labs, percent):
    # Use the same connected-region engine as editing an imported Studio object.
    os.link(mesh / "faces.bin", out / "faces.bin")
    labels.tofile(out / "slots.bin")
    (out / "midpoints.bin").touch()
    subprocess.run([helper("regions"), out], check=True)
    regions = np.fromfile(out / "regions.bin", "<u4")
    sizes = np.bincount(regions, weights=areas)
    color = np.empty(len(sizes), np.uint8)
    color[regions] = labels
    threshold = areas.sum() * percent / 100
    if sizes.min() >= threshold:
        return labels
    graph = [{} for _ in sizes]
    # Aggregate edge lengths before building a small graph of patches.
    owner = np.arange(len(labels))
    for edge in range(3):
        other = adjacent[:, edge]
        valid = (owner < other) & (regions != regions[np.maximum(0, other)])
        a, b = regions[valid], regions[other[valid]]
        keys = (np.minimum(a, b).astype("u8") << 32) | np.maximum(a, b)
        unique, inv = np.unique(keys, return_inverse=True)
        for key, weight in zip(unique.tolist(), np.bincount(inv.ravel(), weights=length[valid, edge])):
            u, v = key >> 32, key & 0xffffffff
            graph[u][v] = graph[v][u] = graph[u].get(v, 0.) + weight
    distances = np.linalg.norm(labs[:, None, :] - labs[None, :, :], axis=2)
    affinity = 1 / (1 + (distances / .12) ** 2)
    parent = np.arange(len(sizes))

    def absorb(src, dst):
        parent[src] = dst
        sizes[dst] += sizes[src]
        for peer, weight in graph[src].items():
            graph[peer].pop(src, None)
            if peer != dst:
                graph[peer][dst] = graph[dst][peer] = graph[dst].get(peer, 0.) + weight
        graph[src].clear()

    heap = [(size, i) for i, size in enumerate(sizes) if size < threshold]
    heapq.heapify(heap)
    while heap:
        size, i = heapq.heappop(heap)
        if parent[i] != i or size != sizes[i] or not graph[i]:
            continue
        dst = max(graph[i], key=lambda j: (graph[i][j] * affinity[color[i], color[j]], sizes[j], -j))
        absorb(i, dst)
        for peer in list(graph[dst]):
            if color[peer] == color[dst]:
                absorb(peer, dst)
        if sizes[dst] < threshold:
            heapq.heappush(heap, (sizes[dst], dst))
    while not np.array_equal(parent[parent], parent):
        parent = parent[parent]
    return color[parent[regions]]
