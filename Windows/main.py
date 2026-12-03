import json
import os
from pathlib import Path
import subprocess
import sys
import time

# A packaged GUI has no console. Keep the installed-app test diagnostics beside its report.
if len(sys.argv) == 3 and sys.argv[1] == "--self-test":
    import faulthandler
    log = open(sys.argv[2] + ".log", "w", encoding="utf-8", buffering=1)
    sys.stdout = sys.stderr = log
    faulthandler.enable(log)

from PySide6.QtCore import QSettings, Qt, QTimer, QLocale
from PySide6.QtGui import QIcon, QPixmap
from PySide6.QtWidgets import (QApplication, QCheckBox, QComboBox, QDialog, QDialogButtonBox,
    QFileDialog, QFormLayout, QHBoxLayout, QLabel, QMainWindow, QMenu, QMessageBox, QPushButton,
    QSpinBox, QVBoxLayout, QWidget)

from browser import register
from editor import Editor
import studio
import workspace as ws

VERSION = "0.8.59"


class Home(QMainWindow):
    def __init__(self):
        super().__init__()
        self.prefs = QSettings("PandaKit","PandaKit Windows")
        self.english = self.prefs.value("language", "zh" if QLocale.system().name().startswith("zh") else "en") == "en"
        self.editors = set()
        self.recent = self.prefs.value("recent", [], type=list)
        self.target = None
        self.timers = {}
        try:
            self.intervals = json.loads(self.setting("projectIntervals") or "{}")
        except ValueError:
            self.intervals = {}
        self.setWindowTitle(f"PandaKit {VERSION} · Windows")
        self.setAcceptDrops(True)
        self.resize(640,480)
        self.timer = QTimer(self)
        self.timer.timeout.connect(self.tick)
        self.timer.start(15_000)
        self.panel = None
        self.draw()

    def t(self, zh, en):
        return en if self.english else zh

    def setting(self,name):
        return self.prefs.value(name,"",type=str)

    def button(self,zh,en,click):
        b = QPushButton(self.t(zh,en))
        b.clicked.connect(click)
        return b

    def language(self,english):
        self.english = english
        self.prefs.setValue("language","en" if english else "zh")
        if self.panel:
            self.panel.close()
        self.draw()
        for e in self.editors:
            if e.kind == "plate":
                e.call("setLanguage","en" if english else "zh")
            else:
                e.send("language",dict(en=english))

    def draw(self):
        area = QWidget()
        self.setCentralWidget(area)
        layout = QVBoxLayout(area)
        layout.setContentsMargins(28,22,28,22)
        bar = QHBoxLayout()
        pic = QLabel()
        pic.setPixmap(QPixmap(str(ws.ICON)).scaled(54,54,Qt.KeepAspectRatio,Qt.SmoothTransformation))
        bar.addWidget(pic)
        title = QLabel("PandaKit")
        title.setStyleSheet("font-size:26px;font-weight:bold;")
        bar.addWidget(title)
        bar.addStretch()
        bar.addWidget(self.button("English","中文",lambda:self.language(not self.english)))
        layout.addLayout(bar)
        layout.addSpacing(14)
        layout.addWidget(QLabel(self.t("Bambu Studio 工程","Bambu Studio project")))
        row = QHBoxLayout()
        self.projects = QComboBox()
        self.projects.currentIndexChanged.connect(self.select_target)
        row.addWidget(self.projects,1)
        row.addWidget(self.button("刷新","Refresh",self.refresh))
        layout.addLayout(row)
        self.refresh()
        for zh,en,fn in [
            ("导入模型并配色…","Import and match colors…",lambda:self.choose("import")),
            ("编辑 3MF 工程对象…","Recolor objects in a 3MF project…",lambda:self.choose("object")),
            ("打印配色核对…","Print color check…",lambda:self.choose("plate")),
            ("Studio 工程自动保存…","Studio project AutoSave…",self.autosave)]:
            b = self.button(zh,en,fn)
            b.setMinimumHeight(37)
            layout.addWidget(b)
        layout.addWidget(QLabel(self.t("最近打开","Recent files")))
        self.history = QComboBox()
        self.history.addItem(self.t("选择文件…","Choose a file…"),None)
        for f in self.recent:
            if Path(f).exists():
                self.history.addItem(Path(f).name,f)
        self.history.activated.connect(lambda i:self.open_file(Path(self.history.itemData(i))) if i else None)
        layout.addWidget(self.history)
        footer = QHBoxLayout()
        footer.addWidget(self.button("悬浮工具栏","Floating toolbar",self.toolbar))
        footer.addStretch()
        footer.addWidget(self.button("设置…","Settings…",self.settings_dialog))
        layout.addLayout(footer)
        self.statusBar().showMessage(self.t("可将模型、3MF 或 G-code 拖入此窗口。","Drop a model, 3MF or G-code file here."))

    def refresh(self):
        previous = self.target.identity if self.target else None
        projects = studio.targets()
        self.projects.blockSignals(True)
        self.projects.clear()
        self.projects.addItem(self.t("选择磁盘文件","Choose a file on disk"),None)
        for item in projects:
            self.projects.addItem(f"{item.title} · {item.pid}",item)
        selected = next((i+1 for i,x in enumerate(projects) if x.identity==previous),0)
        self.projects.setCurrentIndex(selected)
        self.projects.blockSignals(False)
        self.select_target(selected)
        for path, minutes in self.intervals.items():
            matches = [p for p in projects if p.origin and str(p.origin)==path]
            if len(matches)==1 and (path not in self.timers or self.timers[path][0].identity != matches[0].identity):
                self.timers[path] = matches[0],minutes,time.monotonic()+minutes*60

    def select_target(self,i):
        self.target = self.projects.itemData(i)

    def toolbar(self):
        if self.panel and self.panel.isVisible():
            self.panel.raise_()
            return
        self.panel = QDialog(self,Qt.Tool | Qt.WindowStaysOnTopHint)
        self.panel.setWindowTitle("PandaKit")
        row = QHBoxLayout(self.panel)
        groups = [
            ("通用", "General", [("首页", "Home", self.show_home)]),
            ("颜色管理", "Color Management", [("导入并配色", "Import and Match Colors", lambda:self.choose("import")),
                ("调整选择对象配色", "Recolor Selected Object", lambda:self.choose("object"))]),
            ("实用工具", "Utilities", [("打印核对", "Print Check", lambda:self.choose("plate")),
                ("自动保存", "AutoSave", self.autosave)])]
        for zh, en, tools in groups:
            group = QPushButton("PandaKit-" + self.t(zh, en))
            menu = QMenu(group)
            for name, english, action in tools:
                menu.addAction(self.t(name, english), action)
            group.setMenu(menu)
            row.addWidget(group)
        self.panel.show()

    def show_home(self):
        self.showNormal()
        self.raise_()
        self.activateWindow()

    def choose(self,kind):
        if kind=="object" and self.target and self.target.origin:
            self.open_file(self.target.origin,"object")
            return
        if kind=="plate" and self.target and self.target.session:
            codes = sorted((self.target.session/"Metadata").glob(f".{self.target.pid}.*.gcode"))
            if len(codes)==1:
                self.open_file(codes[0],"plate")
                return
        filters = {"object":"3MF (*.3mf)", "plate":ws.SLICE_FILTER,"import":ws.MODEL_FILTER}
        path,_ = QFileDialog.getOpenFileName(self,self.t("选择文件","Choose a file"),self.setting("lastFolder"),filters[kind])
        if path:
            self.open_file(Path(path),kind)

    def open_file(self,path,mode=None,*,destination=None):
        try:
            path = path.resolve(strict=True)
            if mode in ("plate","object"):
                kind = mode
            else:
                kind = "plate" if path.suffix.lower()==".gcode" else ws.model_kind(path)
            editor = Editor(self,path,kind,destination or self.target)
            self.editors.add(editor)
            editor.show()
            self.recent = [str(path),*[f for f in self.recent if f!=str(path)]][:10]
            self.prefs.setValue("recent",self.recent)
            self.prefs.setValue("lastFolder",str(path.parent))
            self.history.clear()
            self.history.addItem(self.t("选择文件…","Choose a file…"),None)
            for f in self.recent:
                self.history.addItem(Path(f).name,f)
            return editor
        except Exception as e:
            QMessageBox.warning(self,"PandaKit",str(e))
            return None

    def open_studio(self,path):
        try:
            exe = ws.find_exe(self.setting("studio"),"bambu-studio")
            subprocess.Popen([exe,path],cwd=exe.parent)
        except (OSError,ValueError) as exc:
            QMessageBox.warning(self,"PandaKit",str(exc))

    def settings_dialog(self):
        d = QDialog(self)
        d.setWindowTitle(self.t("应用路径","Application paths"))
        form = QFormLayout(d)
        for name,title in (("blender","Blender"),("studio","Bambu Studio"),("step","STEP · Python (cadquery-ocp)")):
            b = QPushButton(Path(self.setting(name)).name or self.t("选择…","Choose…"))
            def browse(_,key=name,btn=b):
                file,_ = QFileDialog.getOpenFileName(d,"EXE",self.setting(key),"Applications (*.exe)")
                if file:
                    self.prefs.setValue(key,file)
                    btn.setText(Path(file).name)
            b.clicked.connect(browse)
            form.addRow(title,b)
        software = QCheckBox(self.t("软件三维渲染（虚拟机或远程桌面，重启生效）",
                                    "Software 3D rendering for virtual machines or Remote Desktop (restart required)"))
        software.setChecked(self.prefs.value("softwareRendering", False, type=bool))
        software.toggled.connect(lambda enabled:self.prefs.setValue("softwareRendering", enabled))
        form.addRow(software)
        close = QDialogButtonBox(QDialogButtonBox.Close)
        close.rejected.connect(d.reject)
        form.addRow(close)
        d.exec()

    def autosave(self):
        item = self.target
        if not item or not item.origin:
            QMessageBox.information(self,"PandaKit",self.t("请先在 Studio 保存 3MF，然后刷新并在工作台选择该工程。",
                "Save a 3MF in Studio, then refresh and select that project in the workspace."))
            return
        d = QDialog(self)
        d.setWindowTitle("AutoSave · "+item.origin.name)
        form = QFormLayout(d)
        key = str(item.origin)
        active = self.timers.get(key)
        check = QCheckBox(self.t("定时保存已选工程","Save this project on a timer"))
        check.setChecked(bool(active))
        minutes = QSpinBox()
        minutes.setRange(1,43200)
        minutes.setValue(active[1] if active else self.prefs.value("interval",5,type=int))
        form.addRow(check)
        form.addRow(self.t("分钟","Minutes"),minutes)
        form.addRow(self.button("立即保存","Save now",lambda:self.request_save(item,activate=True)))
        buttons = QDialogButtonBox(QDialogButtonBox.Ok|QDialogButtonBox.Cancel)
        buttons.accepted.connect(d.accept)
        buttons.rejected.connect(d.reject)
        form.addRow(buttons)
        if d.exec():
            self.prefs.setValue("interval",minutes.value())
            if check.isChecked():
                self.intervals[key] = minutes.value()
                self.timers[key] = item,minutes.value(),time.monotonic()+minutes.value()*60
            else:
                self.intervals.pop(key,None)
                self.timers.pop(key,None)
            self.prefs.setValue("projectIntervals",json.dumps(self.intervals))

    def request_save(self,item,activate=False):
        try:
            sent = studio.save(item,activate)
        except Exception:
            sent = False
        message = self.t("已请求 Studio 保存","Studio save requested") if sent else self.t("未能执行保存，请查看 Studio 窗口或对话框","Save deferred. Check the Studio window or dialog")
        self.statusBar().showMessage(message+" · "+item.title)
        return sent

    def tick(self):
        for key,(item,minutes,due) in list(self.timers.items()):
            if due<=time.monotonic():
                saved = self.request_save(item)
                self.timers[key] = item,minutes,time.monotonic()+(minutes*60 if saved else 30)

    def dragEnterEvent(self,event):
        if event.mimeData().hasUrls() and all(u.isLocalFile() for u in event.mimeData().urls()):
            event.acceptProposedAction()

    def dropEvent(self,event):
        for u in event.mimeData().urls():
            self.open_file(Path(u.toLocalFile()))

    def closeEvent(self,event):
        for win in list(self.editors):
            if not win.close():
                event.ignore()
                return
        super().closeEvent(event)


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "--self-test":
        from PySide6.QtCore import qInstallMessageHandler
        qInstallMessageHandler(lambda mode, context, msg: print(f"Qt {mode}: {msg}", flush=True))
        print("Starting installed GUI test", flush=True)
    prefs = QSettings("PandaKit","PandaKit Windows")
    if os.environ.get("PANDAKIT_SOFTWARE_RENDERING") == "1" or prefs.value("softwareRendering",False,type=bool):
        os.environ["QSG_RHI_PREFER_SOFTWARE_RENDERER"] = "1"
        flags = os.environ.get("QTWEBENGINE_CHROMIUM_FLAGS","")
        os.environ["QTWEBENGINE_CHROMIUM_FLAGS"] = flags + " --ignore-gpu-blocklist --enable-webgl"
    register()
    app = QApplication(sys.argv[:1])
    app.setApplicationName("PandaKit")
    app.setWindowIcon(QIcon(str(ws.ICON)))
    home = Home()
    home.show()
    if len(sys.argv)==3 and sys.argv[1]=="--self-test":
        from self_test import exercise
        QTimer.singleShot(0, lambda:exercise(home,Path(sys.argv[2])))
    elif len(sys.argv)>1:
        for arg in sys.argv[1:]:
            if Path(arg).is_file():
                home.open_file(Path(arg))
    return app.exec()


if __name__=="__main__":
    sys.exit(main())
