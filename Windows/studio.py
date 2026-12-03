"""Bind Studio commands to the specific open project window selected by the user."""
from dataclasses import dataclass
from pathlib import Path
import json
import os
import tempfile
import time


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
        return f"{self.pid}:{self.born}:{self.hwnd}:{self.session or ''}:{self.origin or self.project_name}"

    @property
    def project_name(self):
        return self.title.rsplit(" - ", 1)[0].strip().lstrip("* ")

    def item(self):
        return dict(id=self.identity, name=self.title, pid=self.pid,
                    fileName=self.origin.name if self.origin else "", path=str(self.origin or ""),
                    saved=bool(self.origin and self.origin.is_file() and not self.title.lstrip().startswith("*")))


def destination(projects, previous):
    if previous is None:
        return next(iter(projects), None)
    for current in projects:
        if current.identity == previous.identity:
            return current
        if (previous.origin is None and previous.session and current.origin
                and (current.pid, current.born, current.hwnd, current.session) ==
                    (previous.pid, previous.born, previous.hwnd, previous.session)):
            return current
    return None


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
            config = origin
            candidates = [directory / n for n in ("Metadata/project_settings.config","_temp_1.config","_temp_3.config")]
            for file in sorted((p for p in candidates if p.is_file()), key=lambda p:p.stat().st_mtime, reverse=True):
                try:
                    cfg = json.loads(file.read_bytes())
                    if isinstance(cfg.get("filament_colour"),list) and cfg.get("printable_area"):
                        config = file
                        break
                except (OSError, ValueError):
                    continue
            sessions.setdefault(pid, []).append((directory, origin, config))
        except (ValueError, OSError):
            continue
    result = []

    def collect(hwnd, _):
        pid = win32process.GetWindowThreadProcessId(hwnd)[1]
        if pid not in processes or not gui.IsWindowVisible(hwnd) or gui.GetWindow(hwnd, 4):
            return
        title = gui.GetWindowText(hwnd)
        if not title.lower().endswith((" - bambustudio"," - bambu studio")):
            return
        project_name = title.rsplit(" - ",1)[0].strip().lstrip("* ").casefold()
        candidates = sessions.get(pid, [])
        matched = [s for s in candidates if s[1] and project_name in (s[1].stem.casefold(),s[1].name.casefold())]
        if not matched and len(candidates) == 1 and candidates[0][1] is None:
            matched = candidates
        session, origin, config = matched[0] if len(matched) == 1 else (None, None, None)
        result.append(Target(hwnd, pid, processes[pid], title, origin, config, session))

    gui.EnumWindows(collect, None)
    return result


def focus(target):
    import win32con as wc
    import win32gui as gui
    current = next((s for s in targets() if s.identity == target.identity), None)
    if not current:
        return False
    try:
        if not gui.IsWindowEnabled(current.hwnd):
            return False
        if gui.IsIconic(current.hwnd):
            gui.ShowWindow(current.hwnd, wc.SW_RESTORE)
        if gui.GetForegroundWindow() != current.hwnd:
            gui.SetForegroundWindow(current.hwnd)
        return gui.GetForegroundWindow() == current.hwnd
    except gui.error:
        return False


def save(target, activate=False):
    return bool(target.origin) and project_command(target, "S", activate)


def project_command(target, key, activate):
    import ctypes
    from ctypes import wintypes as wt
    import win32gui as gui
    import win32con as wc
    # Recheck the current process, file and menu. A modal dialog disables its owner.
    current = next((s for s in targets() if s.identity == target.identity), None)
    if not current or not gui.IsWindowEnabled(current.hwnd):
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
            save_label = key == "S" and title.strip().lower() in ("save project", "保存工程", "保存项目")
            if shortcut.replace(" ", "").upper() != "CTRL+" + key and not save_label:
                continue
            if gui.GetMenuState(menu, pos, wc.MF_BYPOSITION) & (wc.MF_DISABLED | wc.MF_GRAYED):
                return None
            return gui.GetMenuItemID(menu, pos)
        return None

    menu = gui.GetMenu(current.hwnd)
    if menu:
        item = command(menu)
        if item is None:
            return False
        gui.PostMessage(current.hwnd, wc.WM_COMMAND, item, 0)
        return True

    # Official Windows Studio draws a custom File menu. Use its native shortcut
    # only when the exact bound project has focus and no text/control is active.
    if activate and gui.GetForegroundWindow() != current.hwnd:
        gui.SetForegroundWindow(current.hwnd)
    if gui.GetForegroundWindow() != current.hwnd:
        return False
    class ThreadInfo(ctypes.Structure):
        _fields_ = [("size",wt.DWORD),("flags",wt.DWORD)] + [(key,wt.HWND) for key in
                   ("active","focus","capture","menu","move","caret")] + [("rect",wt.RECT)]
    state = ThreadInfo()
    state.size = ctypes.sizeof(state)
    if not api.GetGUIThreadInfo(0,ctypes.byref(state)) or state.flags or state.caret or state.active != current.hwnd:
        return False
    if state.focus and any(k in gui.GetClassName(state.focus).lower() for k in ("edit","combo","text")):
        return False
    if any(api.GetAsyncKeyState(k) & 0x8000 for k in (0x10,0x11,0x12,0x5b,0x5c,1,2)):
        return False
    class Keyboard(ctypes.Structure):
        _fields_ = [("vk",wt.WORD),("scan",wt.WORD),("flags",wt.DWORD),("time",wt.DWORD),
                    ("extra",ctypes.c_size_t)]
    class InputData(ctypes.Union):
        _fields_ = [("key",Keyboard),("padding",ctypes.c_byte * 32)]
    class Input(ctypes.Structure):
        _fields_ = [("kind",wt.DWORD),("data",InputData)]
    events = (Input*4)()
    for event,(vk,flags) in zip(events,((0x11,0),(ord(key),0),(ord(key),2),(0x11,2))):
        event.kind = 1
        event.data.key.vk = vk
        event.data.key.flags = flags
    return gui.GetForegroundWindow()==current.hwnd and api.SendInput(4,events,ctypes.sizeof(Input))==4


def selected_object_ids(target, objects):
    if not objects:
        return []
    if len(objects) == 1:
        return [objects[0]["id"]]
    if not target or os.name != "nt":
        return []
    # Query Windows UI Automation in a short-lived, bounded worker. A custom wx
    # control may not expose rows. Never substitute a focused or visible row.
    def bound():
        return any(s.identity == target.identity for s in targets())
    if not bound():
        return []
    import subprocess
    script = r"""
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$root = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]__HWND__)
if ($root.Current.ProcessId -ne __PID__) { exit 1 }
# Initialize the managed UIA client against the bound window before registering
# its built-in Win32 proxies. Otherwise a native tree can appear as a generic pane.
[void]$root.FindFirst([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
try {
    Add-Type -AssemblyName UIAutomationClientsideProviders
    [System.Windows.Automation.ClientSettings]::RegisterClientSideProviders(
        [UIAutomationClientsideProviders.UIAutomationClientSideProviders]::ClientSideProviderDescriptionTable)
} catch {
    # Controls with their own accessibility providers can still report a selection.
}
$controlType = [System.Windows.Automation.AutomationElement]::ControlTypeProperty
$scope = [System.Windows.Automation.TreeScope]::Descendants
$trees = [System.Windows.Automation.PropertyCondition]::new($controlType, [System.Windows.Automation.ControlType]::Tree)
$grids = [System.Windows.Automation.PropertyCondition]::new($controlType, [System.Windows.Automation.ControlType]::DataGrid)
$containers = $root.FindAll($scope, [System.Windows.Automation.OrCondition]::new($trees, $grids))
$names = @()
foreach ($container in $containers) {
    if ($container.Current.IsOffscreen) { continue }
    $pattern = $null
    if ($container.TryGetCurrentPattern([System.Windows.Automation.SelectionPattern]::Pattern, [ref]$pattern)) {
        $rows = $pattern.Current.GetSelection()
    } else {
        $selected = [System.Windows.Automation.PropertyCondition]::new(
            [System.Windows.Automation.SelectionItemPattern]::IsSelectedProperty, $true)
        $rows = $container.FindAll($scope, $selected)
    }
    if (!$rows.Count) { continue }
    if ($names.Count) { exit 1 }
    foreach ($row in $rows) {
        if ($row.Current.ControlType -notin @([System.Windows.Automation.ControlType]::TreeItem,
                                              [System.Windows.Automation.ControlType]::DataItem)) { exit 1 }
        $names += $row.Current.Name
    }
}
ConvertTo-Json -InputObject $names -Compress
"""
    script = script.replace("__HWND__", str(int(target.hwnd))).replace("__PID__", str(int(target.pid)))
    powershell = Path(os.environ["SystemRoot"]) / "System32/WindowsPowerShell/v1.0/powershell.exe"
    try:
        result = subprocess.run([str(powershell), "-NoProfile", "-NonInteractive", "-Command", script],
            capture_output=True, timeout=8, check=True, encoding="utf-8", creationflags=subprocess.CREATE_NO_WINDOW)
        names = json.loads(result.stdout)
    except (OSError, ValueError, subprocess.SubprocessError):
        return []
    return match_object_rows(objects, names) if bound() else []


def match_object_rows(objects, names):
    if not isinstance(names, list):
        return []
    selected = set()
    for name in names:
        if not isinstance(name, str) or not name.strip():
            return []
        matches = [obj["id"] for obj in objects if obj["name"].strip() == name.strip()]
        if len(matches) != 1 or matches[0] in selected:
            return []
        selected.add(matches[0])
    return [obj["id"] for obj in objects if obj["id"] in selected]


def object_target(source, bound):
    live = [p for p in targets() if p.origin and p.origin.resolve() == source.resolve()]
    if len(live) > 1 or (bound and (not live or live[0].identity != bound.identity)):
        raise ValueError("原项目已关闭、切换或在多个窗口打开。 / The original project changed, closed, or is open in multiple windows.")
    return live[0] if live else None


def loaded_record(target, receipt):
    if not target.session:
        return False
    try:
        record = json.loads((target.session / receipt["path"]).read_bytes())
    except (OSError, ValueError):
        return False
    return record.get("batch") == receipt["batch"]


def retry_project(target, file, receipt, verify):
    import win32gui as gui
    current = object_target(file, None)
    if not current or (current.hwnd, current.pid, current.born) != (target.hwnd, target.pid, target.born):
        raise ValueError("原 Studio 窗口已变化 / The original Studio window changed")
    if current.session != target.session:
        if gui.IsWindowEnabled(current.hwnd) and current.item()["saved"] and loaded_record(current,receipt):
            return current
        raise ValueError("原项目已切换，请重新选择项目。 / The original Studio session changed. Select the project again.")
    return reload_project(current,file,receipt,verify)


def reload_project(target, file, receipt, commit):
    if not target.item()["saved"]:
        raise ValueError("请先保存 Studio 中的修改。 / Save pending Studio edits first.")
    committed = False

    def install():
        nonlocal committed
        current = object_target(file, target)
        if not current or not current.item()["saved"]:
            raise ValueError("Studio 项目有未保存的修改。 / Studio has pending project changes.")
        commit()
        committed = True

    try:
        if not _pick_file(target, file, "O", install):
            raise ValueError("Studio 未接受项目文件 / Studio did not accept the project file")
        deadline = time.monotonic() + 90
        while time.monotonic() < deadline:
            live = [p for p in targets() if (p.hwnd, p.pid, p.born) == (target.hwnd, target.pid, target.born)]
            if len(live) == 1:
                p = live[0]
                if p.origin and p.origin.resolve() == file.resolve() and p.session and p.session != target.session:
                    import win32gui as gui
                    if loaded_record(p,receipt) and gui.IsWindowEnabled(p.hwnd):
                        return p
            time.sleep(.15)
        raise ValueError("Studio 项目载入超时 / Studio did not confirm the project load")
    except Exception as exc:
        if committed:
            raise ValueError("配色已写入 3MF，Studio 尚未确认在原窗口载入。 / Colors were saved to the 3MF. Studio has not confirmed the reload in the original window.") from exc
        raise


def import_model(target, file):
    return _pick_file(target, file, "I")


def _pick_file(target, file, key, commit=None):
    import win32gui as gui
    import win32con as wc
    import win32process

    def file_name_edit(dialog):
        # Both the classic filename combo (cmb13) and the modern common file
        # dialog expose the filename control with ID 1148 or 1152 (edt1).
        fields = []
        def child(hwnd, _):
            if gui.GetClassName(hwnd) != "Edit" or not gui.IsWindowVisible(hwnd):
                return
            parent = hwnd
            while parent and parent != dialog:
                if gui.GetDlgCtrlID(parent) in (1148, 1152):
                    fields.append(hwnd)
                    return
                parent = gui.GetParent(parent)
        gui.EnumChildWindows(dialog, child, None)
        return fields[0] if len(fields) == 1 else None

    def field_value(field):
        # GetWindowText cannot read an edit control owned by another process.
        import ctypes
        buffer = ctypes.create_unicode_buffer(32768)
        gui.SendMessageTimeout(field, wc.WM_GETTEXT, len(buffer), ctypes.addressof(buffer), wc.SMTO_ABORTIFHUNG, 1000)
        return buffer.value

    if not project_command(target, key, True):
        raise ValueError("目标项目窗口未就绪。 / The destination project window is not ready.")
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        dialog = gui.GetForegroundWindow()
        if (dialog and gui.GetClassName(dialog) == "#32770" and gui.GetWindow(dialog, wc.GW_OWNER) == target.hwnd
                and win32process.GetWindowThreadProcessId(dialog)[1] == target.pid):
            field = file_name_edit(dialog)
            if field and gui.IsWindowEnabled(field) and gui.GetDlgItem(dialog, 1):
                if not any(project.identity == target.identity for project in targets()):
                    break
                _, accepted = gui.SendMessageTimeout(field, wc.WM_SETTEXT, 0, str(file), wc.SMTO_ABORTIFHUNG, 1000)
                if accepted and gui.GetForegroundWindow() == dialog and field_value(field) == str(file):
                    if commit:
                        try:
                            commit()
                        except Exception:
                            if gui.IsWindow(dialog):
                                gui.PostMessage(dialog, wc.WM_COMMAND, 2, 0)
                            raise
                        if not gui.IsWindow(dialog) or gui.GetWindow(dialog, wc.GW_OWNER) != target.hwnd or field_value(field) != str(file):
                            raise ValueError("项目对话框发生变化 / The project dialog changed")
                    gui.PostMessage(dialog, wc.WM_COMMAND, 1, gui.GetDlgItem(dialog, 1))
                    for _ in range(30):
                        if not gui.IsWindow(dialog) or not gui.IsWindowVisible(dialog):
                            return True
                        time.sleep(.08)
                    return False
        time.sleep(.08)
    raise ValueError("项目文件对话框不可用，请检查 Studio 中待处理的修改或提示。 / The file picker is unavailable. Check Studio for pending edits or dialogs.")


def print_dialogs():
    if os.name != "nt":
        return []
    import psutil
    import win32gui as gui
    import win32process
    pids = {p.pid for p in psutil.process_iter(["name"])
            if (p.info["name"] or "").lower()=="bambu-studio.exe"}
    result = []
    titles = {"发送打印任务","發送列印任務","發送打印任務","send print job","send print task"}
    def collect(hwnd, _):
        pid = win32process.GetWindowThreadProcessId(hwnd)[1]
        if pid in pids and gui.IsWindowVisible(hwnd) and gui.GetWindowText(hwnd).strip().casefold() in titles:
            owner = gui.GetWindow(hwnd,4)
            title = gui.GetWindowText(owner) if owner else gui.GetWindowText(hwnd)
            result.append((hwnd,f"{title} · {pid}"))
    gui.EnumWindows(collect,None)
    return result
