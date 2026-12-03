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


def exercise_panel():
    from PySide6.QtCore import QSettings
    from PySide6.QtWidgets import QApplication, QCheckBox, QComboBox, QDialog, QDialogButtonBox, QPushButton, QSpinBox
    import main

    app = QApplication.instance() or QApplication([])
    with tempfile.TemporaryDirectory() as directory:
        path = Path(directory)
        first, second, unsaved = [studio.Target(i, i, 1., name + " - BambuStudio",
            (path / (name + ".3mf")) if i < 3 else None, None, path / name)
            for i, name in enumerate(("A", "B", "Untitled"), start=1)]
        available = [first, second, unsaved]
        prefs = QSettings(str(path/"settings.ini"), QSettings.IniFormat)
        prefs.setValue("language", "en")
        prefs.setValue("projectIntervals", json.dumps({str(first.origin): 9}))
        with patch.object(main, "QSettings", return_value=prefs), patch.object(studio, "targets", side_effect=lambda:list(available)):
            home = main.Home()
            original = home.timers[str(first.origin)]
            def inspect(dialog):
                projects = dialog.findChild(QComboBox)
                check = dialog.findChild(QCheckBox)
                minutes = dialog.findChild(QSpinBox)
                buttons = dialog.findChild(QDialogButtonBox)
                def button(text):
                    return next(b for b in dialog.findChildren(QPushButton) if b.text()==text)
                assert projects.count()==3 and projects.currentData()==first and minutes.value()==9
                projects.setCurrentIndex(1)
                check.setChecked(True)
                minutes.setValue(13)
                available.reverse()
                button("Refresh").click()
                assert projects.currentData()==second and check.isChecked() and minutes.value()==13
                projects.setCurrentIndex(0)
                assert projects.currentData()==unsaved and not button("Save project now").isEnabled()
                assert not buttons.button(QDialogButtonBox.Ok).isEnabled()
                button("Open current project").click()
                projects.setCurrentIndex(1)
                assert minutes.value()==13 and check.isChecked()
                button("Save project now").click()
                buttons.button(QDialogButtonBox.Ok).click()
                return dialog.result()

            with patch.object(studio, "focus", return_value=True) as focus, patch.object(studio, "save", return_value=True) as save:
                with patch.object(QDialog, "exec", inspect):
                    home.autosave()
                focus.assert_called_once_with(unsaved)
                save.assert_called_once_with(second, True)
            assert home.timers[str(first.origin)] == original
            assert home.timers[str(second.origin)][:2] == (second, 13)
            assert json.loads(prefs.value("projectIntervals")) == {str(first.origin):9, str(second.origin):13}

            def stale(dialog):
                projects = dialog.findChild(QComboBox)
                projects.setCurrentIndex(1)
                available.remove(second)
                buttons = dialog.findChild(QDialogButtonBox)
                buttons.button(QDialogButtonBox.Ok).click()
                assert projects.currentIndex() == -1 and not buttons.button(QDialogButtonBox.Ok).isEnabled()
                buttons.button(QDialogButtonBox.Cancel).click()
                return dialog.result()
            with patch.object(QDialog, "exec", stale):
                home.autosave()
            assert home.timers[str(second.origin)][:2] == (second,13)
            home.close()
    print("PASS AutoSave project switching, unsaved focus, refresh drafts, scoped save, timer and stale target")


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
                assert not studio.save(target) and not studio.focus(target)
                gui.EnableWindow(hwnd,True)
                objects = [dict(id="1",name="Tower"), dict(id="2",name="Lantern")]
                assert studio.selected_object_ids(target, objects[:1]) == ["1"]
                assert studio.match_object_rows(objects, ["Lantern", "Tower"]) == ["1", "2"]
                assert not studio.match_object_rows(objects, ["Lantern", "unrecognized"])
                assert not studio.match_object_rows(objects + [dict(id="3",name="Tower")], ["Tower"])
                # Read an actual selected row from a native Win32 object tree.
                import commctrl
                import win32gui_struct
                gui.InitCommonControls()
                tree = gui.CreateWindow("SysTreeView32", "", win32con.WS_CHILD | win32con.WS_VISIBLE,
                                        4, 4, 160, 100, hwnd, 601, instance, None)
                try:
                    for obj in objects:
                        item, extra = win32gui_struct.PackTVINSERTSTRUCT(commctrl.TVI_ROOT, commctrl.TVI_LAST,
                            (None, None, None, obj["name"], None, None, None, None))
                        node = gui.SendMessage(tree, commctrl.TVM_INSERTITEMW, 0, item)
                        assert node
                    assert gui.SendMessage(tree, commctrl.TVM_SELECTITEM, commctrl.TVGN_CARET, node)
                    with ThreadPoolExecutor(1) as pool:
                        read = pool.submit(studio.selected_object_ids, target, objects)
                        while not read.done():
                            gui.PumpWaitingMessages()
                            time.sleep(.01)
                        assert read.result() == ["2"], "UI Automation did not read the selected Win32 tree item"
                finally:
                    gui.DestroyWindow(tree)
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
    exercise_panel()
