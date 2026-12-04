// Shared by Inno Setup and the app. Inspect Windows version resources without launching Blender.
#define NOMINMAX
#include <windows.h>
#include <filesystem>
#include <cstdlib>
#include <string>
#include <vector>

namespace fs = std::filesystem;

std::wstring environment(const wchar_t *name) {
    const wchar_t *value = _wgetenv(name);
    return value ? value : L"";
}

std::wstring configuredPath() {
    const wchar_t *key = L"Software\\PandaKit\\PandaKit Windows Preview";
    DWORD size = 0;
    if (RegGetValueW(HKEY_CURRENT_USER, key, L"blender", RRF_RT_REG_SZ, nullptr, nullptr, &size) != ERROR_SUCCESS)
        return {};
    std::vector<wchar_t> path(size / sizeof(wchar_t) + 1);
    if (RegGetValueW(HKEY_CURRENT_USER, key, L"blender", RRF_RT_REG_SZ, nullptr, path.data(), &size) != ERROR_SUCCESS)
        return {};
    return path.data();
}

bool compatible(const fs::path &path) {
    if (!path.is_absolute() || _wcsicmp(path.filename().c_str(), L"blender.exe") != 0) return false;
    DWORD unused = 0;
    const DWORD size = GetFileVersionInfoSizeW(path.c_str(), &unused);
    if (!size) return false;
    std::vector<BYTE> resource(size);
    if (!GetFileVersionInfoW(path.c_str(), 0, size, resource.data())) return false;
    void *info = nullptr;
    UINT length = 0;
    if (!VerQueryValueW(resource.data(), L"\\", &info, &length) || length < sizeof(VS_FIXEDFILEINFO)) return false;
    // Blender 4.5 introduced the native FBX import operator used by read_model.py.
    const auto version = static_cast<VS_FIXEDFILEINFO *>(info);
    if (version->dwFileVersionMS < MAKELONG(5, 4)) return false;
    if (!VerQueryValueW(resource.data(), L"\\StringFileInfo\\04090000\\ProductName", &info, &length) || !length) return false;
    return _wcsicmp(static_cast<wchar_t *>(info), L"Blender") == 0;
}

bool report(const fs::path &path) {
    if (!compatible(path)) return false;
    const auto name = path.u8string();
    HANDLE output = GetStdHandle(STD_OUTPUT_HANDLE);
    if (output && output != INVALID_HANDLE_VALUE) {
        DWORD written;
        WriteFile(output, name.data(), static_cast<DWORD>(name.size()), &written, nullptr);
    }
    return true;
}

int wmain(int argc, wchar_t **argv) {
    if (argc == 3 && std::wstring(argv[1]) == L"--candidate") return report(argv[2]) ? 0 : 1;
    if (report(argc == 2 ? std::wstring(argv[1]) : configuredPath())) return 0;
    auto paths = environment(L"PATH");
    size_t begin = 0;
    while (begin < paths.size()) {
        auto end = paths.find(L';', begin);
        auto entry = paths.substr(begin, end == std::wstring::npos ? end : end - begin);
        if (entry.size() > 1 && entry.front() == L'"' && entry.back() == L'"') entry = entry.substr(1, entry.size()-2);
        if (report(fs::path(entry) / L"blender.exe")) return 0;
        if (end == std::wstring::npos) break;
        begin = end + 1;
    }
    const auto machine = fs::path(environment(L"ProgramFiles")) / L"Blender Foundation";
    const auto user = fs::path(environment(L"LOCALAPPDATA")) / L"Programs" / L"Blender Foundation";
    for (const auto &root : {machine, user}) {
        if (report(root / L"blender.exe")) return 0;
        std::error_code err;
        for (fs::directory_iterator it(root, err), last; !err && it != last; it.increment(err)) {
            if (report(it->path() / L"blender.exe")) return 0;
        }
    }
    return 1;
}
