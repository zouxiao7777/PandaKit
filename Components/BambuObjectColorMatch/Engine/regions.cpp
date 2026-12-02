// Connected components of a painted surface. Expand shared split edges so a
// small painted subtriangle can connect to its unsplit neighbour across a T
// joint.
#include <algorithm>
#include <array>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <numeric>
#include <stdexcept>
#include <unordered_map>
#include <vector>

using Index = uint32_t;
using Triangle = std::array<Index, 3>;
using Path = std::filesystem::path;
template <class T> std::vector<T> read(const Path &file) {
  const auto bytes = std::filesystem::file_size(file);
  if (bytes % sizeof(T))
    throw std::runtime_error("Invalid geometry buffer");
  std::vector<T> data(bytes / sizeof(T));
  std::ifstream input(file, std::ios::binary);
  if (!input.read(reinterpret_cast<char *>(data.data()), bytes))
    throw std::runtime_error("Incomplete geometry");
  return data;
}
uint64_t key(Index a, Index b) {
  return (uint64_t(std::min(a, b)) << 32) | std::max(a, b);
}
struct Edge {
  uint64_t vertices;
  Index face;
  uint8_t slot;
};
class Regions {
  std::vector<Index> parent;

public:
  explicit Regions(size_t n) : parent(n) {
    std::iota(parent.begin(), parent.end(), 0);
  }
  Index find(Index x) {
    while (x != parent[x]) {
      parent[x] = parent[parent[x]];
      x = parent[x];
    }
    return x;
  }
  void join(Index a, Index b) {
    a = find(a);
    b = find(b);
    if (a != b)
      parent[std::max(a, b)] = std::min(a, b);
  }
};
#ifdef _WIN32
int wmain(int argc, wchar_t **argv)
#else
int main(int argc, char **argv)
#endif
{
  try {
    if (argc != 2)
      return 2;
    Path dir(argv[1]);
    auto triangles = read<Triangle>(dir / "faces.bin");
    auto slots = read<uint8_t>(dir / "slots.bin");
    if (triangles.size() != slots.size() || triangles.size() > UINT32_MAX)
      throw std::runtime_error("Invalid face count");
    std::unordered_map<uint64_t, Index> mids;
    for (auto m : read<Triangle>(dir / "midpoints.bin"))
      mids.emplace(key(m[0], m[1]), m[2]);
    std::vector<Edge> edges;
    edges.reserve(triangles.size() * 3);
    auto record = [&](auto &&self, Index a, Index b, Index face) -> void {
      if (a == b)
        return;
      auto k = key(a, b);
      auto it = mids.find(k);
      if (it == mids.end()) {
        edges.push_back({k, face, slots[face]});
        return;
      }
      self(self, a, it->second, face);
      self(self, it->second, b, face);
    };
    for (Index i = 0; i < triangles.size(); ++i) {
      auto t = triangles[i];
      for (int j = 0; j < 3; ++j)
        record(record, t[j], t[(j + 1) % 3], i);
    }
    std::sort(edges.begin(), edges.end(), [](const Edge &a, const Edge &b) {
      if (a.vertices != b.vertices)
        return a.vertices < b.vertices;
      return a.slot < b.slot;
    });
    Regions groups(slots.size());
    for (size_t i = 1; i < edges.size(); ++i)
      if (edges[i].vertices == edges[i - 1].vertices &&
          edges[i].slot == edges[i - 1].slot)
        groups.join(edges[i].face, edges[i - 1].face);
    std::vector<Index> labels(slots.size()), ids(slots.size(), UINT32_MAX);
    Index n = 0;
    for (Index i = 0; i < slots.size(); ++i) {
      auto root = groups.find(i);
      if (ids[root] == UINT32_MAX)
        ids[root] = n++;
      labels[i] = ids[root];
    }
    std::ofstream out(dir / "regions.bin", std::ios::binary);
    if (!out.write(reinterpret_cast<char *>(labels.data()),
                   labels.size() * sizeof(Index)))
      throw std::runtime_error("Write failed");
    return 0;
  } catch (const std::exception &error) {
    std::cerr << error.what() << '\n';
    return 1;
  }
}
