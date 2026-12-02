"""Verify window identity and save dispatch with real, isolated Win32 windows."""
import json
import os
from pathlib import Path
import tempfile
from types import SimpleNamespace
from unittest.mock import patch

import win32api
import win32con
import win32gui as gui

import studio


def exercise():
    events = []
    def dispatch(hwnd,msg,wparam,lparam):
        if msg==win32con.WM_COMMAND:
            events.append((hwnd,wparam))
            return 0
        return gui.DefWindowProc(hwnd,msg,wparam,lparam)

    instance = win32api.GetModuleHandle(None)
    cls = gui.WNDCLASS()
    cls.hInstance,cls.lpszClassName,cls.lpfnWndProc = instance,"PandaKitTargetTest",dispatch
    gui.RegisterClass(cls)
    menu = gui.CreateMenu()
    file_menu = gui.CreatePopupMenu()
    gui.AppendMenu(file_menu,win32con.MF_STRING,101,"Save Project\tCtrl+S")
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
                assert studio.save(target)
                gui.PumpWaitingMessages()
                assert events==[(hwnd,101)], events
                gui.EnableWindow(hwnd,False)
                assert not studio.save(target)
                gui.EnableWindow(hwnd,True)
                gui.SetWindowText(hwnd,"Other - BambuStudio")
                assert not studio.save(target)
                gui.PumpWaitingMessages()
                assert len(events)==1
    finally:
        gui.DestroyWindow(hwnd)
        gui.UnregisterClass(cls.lpszClassName,instance)
    print("PASS Win32 project discovery, scoped save, modal and changed-project checks")


if __name__=="__main__":
    exercise()
