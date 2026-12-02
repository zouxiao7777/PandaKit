"""Bind Studio commands to the specific open project window selected by the user."""
from dataclasses import dataclass
from pathlib import Path
import os
import tempfile


@dataclass(frozen=True)
class Target:
    hwnd: int
    pid: int
    born: float
    title: str
    origin: Path | None
    config: Path | None
    session: Path | None

    @property
    def identity(self):
        return f"{self.pid}:{self.born}:{self.hwnd}:{self.origin or self.title}"


def targets():
    if os.name != "nt":
        return []
    import psutil
    import win32gui as gui
    import win32process
    processes = {p.pid: p.info["create_time"] for p in psutil.process_iter(["name", "create_time"])
                 if (p.info["name"] or "").lower() == "bambu-studio.exe"}
    sessions = {}
    for lock in (Path(tempfile.gettempdir()) / "bamboo_model").glob("*/*/lock.txt"):
        try:
            pid = int(lock.read_text(encoding="utf-8-sig").strip())
            if pid not in processes:
                continue
            directory = lock.parent
            origin_file = directory / "origin.txt"
            origin = Path(origin_file.read_text(encoding="utf-8-sig").strip()) if origin_file.exists() else None
            if not origin or origin.suffix.lower() != ".3mf" or not origin.is_file():
                origin = None
            config = next((p for name in ("Metadata/project_settings.config", "_temp_1.config", "_temp_3.config")
                           if (p := directory / name).is_file()), origin)
            sessions.setdefault(pid, []).append((directory, origin, config))
        except (ValueError, OSError):
            continue
    result = []

    def collect(hwnd, _):
        pid = win32process.GetWindowThreadProcessId(hwnd)[1]
        if pid not in processes or not gui.IsWindowVisible(hwnd) or not gui.GetMenu(hwnd):
            return
        title = gui.GetWindowText(hwnd)
        candidates = sessions.get(pid, [])
        matched = [s for s in candidates if s[1] and s[1].stem.casefold() in title.casefold()]
        session, origin, config = matched[0] if len(matched) == 1 else (None, None, None)
        result.append(Target(hwnd, pid, processes[pid], title, origin, config, session))

    gui.EnumWindows(collect, None)
    return result


def save(target):
    import ctypes
    from ctypes import wintypes as wt
    import win32gui as gui
    import win32con as wc
    # Recheck the current process, file and menu. A modal dialog disables its owner.
    current = next((s for s in targets() if s.identity == target.identity), None)
    if not current or not current.origin or not gui.IsWindowEnabled(current.hwnd):
        return False
    api = ctypes.windll.user32
    signature = [wt.HMENU, wt.UINT, wt.LPWSTR, ctypes.c_int, wt.UINT]
    api.GetMenuStringW.argtypes = signature

    def command(menu):
        for pos in range(gui.GetMenuItemCount(menu)):
            child = gui.GetSubMenu(menu, pos)
            if child:
                found = command(child)
                if found is not None:
                    return found
                continue
            label = ctypes.create_unicode_buffer(512)
            api.GetMenuStringW(menu, pos, label, len(label), wc.MF_BYPOSITION)
            title, _, shortcut = label.value.replace("&", "").partition("\t")
            if shortcut.replace(" ", "").lower() != "ctrl+s" and title.strip().lower() not in (
                    "save project", "保存工程", "保存项目"):
                continue
            if gui.GetMenuState(menu, pos, wc.MF_BYPOSITION) & (wc.MF_DISABLED | wc.MF_GRAYED):
                return None
            return gui.GetMenuItemID(menu, pos)
        return None

    item = command(gui.GetMenu(current.hwnd))
    if item is None:
        return False
    gui.PostMessage(current.hwnd, wc.WM_COMMAND, item, 0)
    return True
