"""Verify window identity and save dispatch with real, isolated Win32 windows."""
import json
import os
from pathlib import Path
import tempfile
import threading
import time
from zipfile import ZipFile
from concurrent.futures import ThreadPoolExecutor
from types import SimpleNamespace
from unittest.mock import patch

import win32api
import win32con
import win32gui as gui

import studio


def exercise():
    events = []
    imported = []
    def dispatch(hwnd,msg,wparam,lparam):
        if msg==win32con.WM_COMMAND:
            events.append((hwnd,wparam))
            if wparam in (102, 103):
                try:
                    file, _, _ = gui.GetOpenFileNameW(hwndOwner=hwnd,Filter="3MF\0*.3mf\0",
                        Flags=win32con.OFN_EXPLORER | win32con.OFN_FILEMUSTEXIST | win32con.OFN_NOCHANGEDIR)
                    imported.append(Path(file))
                    if wparam == 103:
                        # Studio gives a reloaded project a fresh session folder
                        # and extracts its JSON metadata under that folder.
                        updated = directory.with_name("reloaded")
                        directory.rename(updated)
                        with ZipFile(file) as archive:
                            archive.extract(receipt["path"], updated)
                except gui.error:
                    pass
            return 0
        return gui.DefWindowProc(hwnd,msg,wparam,lparam)

    instance = win32api.GetModuleHandle(None)
    cls = gui.WNDCLASS()
    cls.hInstance,cls.lpszClassName,cls.lpfnWndProc = instance,"PandaKitTargetTest",dispatch
    gui.RegisterClass(cls)
    menu = gui.CreateMenu()
    file_menu = gui.CreatePopupMenu()
    gui.AppendMenu(file_menu,win32con.MF_STRING,101,"Save Project\tCtrl+S")
    gui.AppendMenu(file_menu,win32con.MF_STRING,102,"Import model\tCtrl+I")
    gui.AppendMenu(file_menu,win32con.MF_STRING,103,"Open project\tCtrl+O")
    gui.AppendMenu(menu,win32con.MF_POPUP,file_menu,"File")
    hwnd = gui.CreateWindow(cls.lpszClassName,"样件 - BambuStudio",win32con.WS_OVERLAPPEDWINDOW,
                            20,20,300,180,0,menu,instance,None)
    try:
        gui.ShowWindow(hwnd,win32con.SW_SHOWNOACTIVATE)
        with tempfile.TemporaryDirectory() as temp:
            directory = Path(temp)/"bamboo_model"/"date"/"session"
            directory.mkdir(parents=True)
            source = Path(temp)/"样件.3mf"
            source.touch()
            (directory/"origin.txt").write_text(str(source),encoding="utf-8")
            (directory/"lock.txt").write_text(str(os.getpid()))
            (directory/"_temp_1.config").write_text(json.dumps({"name":"embedded preset"}))
            proc = SimpleNamespace(pid=os.getpid(),info={"name":"bambu-studio.exe","create_time":1.0})
            with patch("psutil.process_iter",return_value=[proc]), patch("studio.tempfile.gettempdir",return_value=temp):
                target, = studio.targets()
                assert target.hwnd==hwnd and target.origin==source and target.config==source
                assert target.item()["saved"] and target.item()["fileName"] == source.name
                gui.SetWindowText(hwnd,"* 样件 - BambuStudio")
                dirty, = studio.targets()
                assert not dirty.item()["saved"] and dirty.identity == target.identity
                try:
                    studio.reload_project(dirty,source,{},lambda:None)
                except ValueError:
                    pass
                else:
                    raise AssertionError("A dirty project must not be replaced")
                (directory/"origin.txt").unlink()
                gui.SetWindowText(hwnd,"Untitled - BambuStudio")
                unsaved, = studio.targets()
                assert unsaved.session == directory and not unsaved.item()["saved"]
                (directory/"origin.txt").write_text(str(source),encoding="utf-8")
                gui.SetWindowText(hwnd,"样件 - BambuStudio")
                assert studio.destination(studio.targets(),unsaved) == target
                assert studio.save(target)
                gui.PumpWaitingMessages()
                assert events==[(hwnd,101)], events
                gui.EnableWindow(hwnd,False)
                assert not studio.save(target)
                gui.EnableWindow(hwnd,True)
                # Use the OS file picker used by wxWidgets. Hosted runners may
                # not grant the test process interactive foreground permission.
                def dialog():
                    found = []
                    def collect(window, _):
                        if gui.GetClassName(window) == "#32770" and gui.GetWindow(window,win32con.GW_OWNER) == hwnd:
                            found.append(window)
                    gui.EnumWindows(collect,None)
                    return next(iter(found),0)
                def dismiss():
                    window = dialog()
                    if window:
                        gui.PostMessage(window,win32con.WM_CLOSE,0,0)
                guard = threading.Timer(10,dismiss)
                guard.start()
                try:
                    with patch.object(gui,"GetForegroundWindow",side_effect=dialog), ThreadPoolExecutor(1) as pool:
                        future = pool.submit(studio.import_model,target,source)
                        while not future.done():
                            gui.PumpWaitingMessages()
                            time.sleep(.01)
                        assert future.result(), "The file dialog did not accept the model"
                        assert len(imported) == 1 and imported[0].samefile(source), imported
                        receipt = dict(path="Metadata/PandaKit/objects/2/color_match.json",batch="new-colors")
                        committed = []
                        def commit():
                            assert dialog() and not gui.IsWindowEnabled(hwnd)
                            with ZipFile(source, "w") as archive:
                                archive.writestr(receipt["path"],json.dumps(dict(batch="new-colors",mapping=[5])))
                            committed.append(source)
                        future = pool.submit(studio.reload_project,target,source,receipt,commit)
                        while not future.done():
                            gui.PumpWaitingMessages()
                            time.sleep(.01)
                        loaded = future.result()
                        # The native picker can expand the runner's short TEMP path.
                        assert committed == [source], committed
                        assert len(imported) == 2 and all(p.samefile(source) for p in imported), imported
                        assert loaded.hwnd == hwnd and loaded.pid == target.pid and loaded.session != directory
                        assert studio.retry_project(target,source,receipt,lambda:None) == loaded
                finally:
                    guard.cancel()
                gui.SetWindowText(hwnd,"Other - BambuStudio")
                assert not studio.save(target)
                gui.PumpWaitingMessages()
                assert events == [(hwnd,101),(hwnd,102),(hwnd,103)]
    finally:
        gui.DestroyWindow(hwnd)
        gui.UnregisterClass(cls.lpszClassName,instance)
    print("PASS Win32 scoped save, modal conflicts, same-window reload and read-only retry")


if __name__=="__main__":
    exercise()
