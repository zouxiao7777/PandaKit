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
    faulthandler.dump_traceback_later(75, file=log)

from PySide6.QtCore import QSettings, Qt, QTimer, QLocale
from PySide6.QtGui import QIcon, QPixmap
from PySide6.QtWidgets import (QApplication, QCheckBox, QComboBox, QDialog, QDialogButtonBox,
    QFileDialog, QFormLayout, QHBoxLayout, QLabel, QMainWindow, QMenu, QMessageBox, QPushButton,
    QSpinBox, QVBoxLayout, QWidget)

from blender_dialog import BlenderDialog
from blender_runtime import find_blender
from browser import register
from editor import Editor
import studio
import workspace as ws

VERSION = "0.8.103"


class Home(QMainWindow):
    def __init__(self):
        super().__init__()
        self.prefs = QSettings("PandaKit","PandaKit Windows")
        self.english = self.prefs.value("language", "zh" if QLocale.system().name().startswith("zh") else "en") == "en"
        self.engine = self.setting("engine")
        if self.engine not in ("builtin", "blender"):
            self.engine = "blender" if self.prefs.allKeys() and find_blender(self.setting("blender")) else "builtin"
            self.prefs.setValue("engine", self.engine)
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
        layout.addWidget(QLabel(self.t("Bambu Studio 项目","Bambu Studio project")))
        row = QHBoxLayout()
        self.projects = QComboBox()
        self.projects.currentIndexChanged.connect(self.select_target)
        row.addWidget(self.projects,1)
        row.addWidget(self.button("刷新","Refresh",self.refresh))
        layout.addLayout(row)
        self.refresh()
        for zh,en,fn in [
            ("导入模型并配色…","Import and match colors…",lambda:self.choose("import")),
            ("编辑 3MF 项目对象…","Recolor objects in a 3MF project…",lambda:self.choose("object")),
            ("打印配色核对…","Print color check…",lambda:self.choose("plate")),
            ("Studio 项目自动保存…","Studio project AutoSave…",self.autosave)]:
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
        self.engine_picker = QComboBox()
        engine_label = self.t("3D渲染引擎", "3D rendering engine")
        self.engine_picker.setAccessibleName(engine_label)
        self.engine_picker.addItem(engine_label + " · " + self.t("内置", "Built-in"), "builtin")
        self.engine_picker.addItem(engine_label + " · Blender", "blender")
        self.engine_picker.setCurrentIndex(self.engine_picker.findData(self.engine))
        self.engine_picker.activated.connect(self.switch_engine)
        footer.addWidget(self.engine_picker)
        self.dependency_button = QPushButton("…")
        self.dependency_button.setFixedWidth(32)
        self.dependency_button.setAccessibleName(self.t("Blender 设置", "Blender settings"))
        self.dependency_button.clicked.connect(lambda:self.blender_dialog())
        footer.addWidget(self.dependency_button)
        self.refresh_blender()
        footer.addWidget(self.button("设置…","Settings…",self.settings_dialog))
        layout.addLayout(footer)
        self.statusBar().showMessage(self.t("可将模型、3MF 或 G-code 拖入此窗口。","Drop a model, 3MF or G-code file here."))

    def switch_engine(self, index):
        chosen = self.engine_picker.itemData(index)
        if chosen == "blender" and not self.refresh_blender() and not self.blender_dialog():
            self.engine_picker.setCurrentIndex(self.engine_picker.findData(self.engine))
            return
        self.engine = chosen
        self.prefs.setValue("engine", chosen)
        self.refresh_blender()

    def refresh_blender(self):
        found = find_blender(self.setting("blender"))
        self.dependency_button.setVisible(self.engine == "blender")
        self.dependency_button.setStyleSheet("" if found else "color:#bf2929;font-weight:600;")
        self.dependency_button.setToolTip(str(found) if found else self.t("检查并安装 Blender", "Check and install Blender"))
        return found

    def blender_dialog(self, source=None):
        dialog = BlenderDialog(self.prefs, self.t, self, source)
        accepted = dialog.exec() == QDialog.Accepted
        found = self.refresh_blender()
        return accepted and bool(found)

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
            current = studio.destination(studio.targets(), self.target)
            if not current:
                QMessageBox.information(self, "PandaKit", self.t("所选 Studio 项目已变化，请刷新后重新选择。",
                    "The selected Studio project changed. Refresh and select it again."))
                return
            self.open_file(current.origin, "object", destination=current, studio_object_picker=True)
            return
        if kind=="plate" and self.target and self.target.session:
            codes = sorted((self.target.session/"Metadata").glob(f".{self.target.pid}.*.gcode"))
            if len(codes)==1:
                self.open_file(codes[0],"plate")
                return
        filters = {"object":"3MF (*.3mf)", "plate":ws.SLICE_FILTER,"import":ws.model_filter(self.engine)}
        path,_ = QFileDialog.getOpenFileName(self,self.t("选择文件","Choose a file"),self.setting("lastFolder"),filters[kind])
        if path:
            self.open_file(Path(path),kind)

    def open_file(self,path,mode=None,*,destination=None,studio_object_picker=False):
        try:
            path = path.resolve(strict=True)
            if mode in ("plate","object"):
                kind = mode
            else:
                kind = "plate" if path.suffix.lower()==".gcode" else ws.model_kind(path)
            if (self.engine == "builtin" and kind == "import" and
                    path.suffix.lower() in ws.BLENDER_FORMATS - ws.BUILTIN_FORMATS):
                raise ValueError(self.t("请在首页切换到 Blender 后打开此格式。",
                                        "Switch to Blender on Home to open this format."))
            if ws.requires_blender(path, kind, self.engine) and not self.refresh_blender():
                if not self.blender_dialog(path):
                    return None
            editor = Editor(self,path,kind,destination or self.target, studio_object_picker=studio_object_picker)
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
        self.refresh_blender()

    def autosave(self):
        d = QDialog(self)
        d.setWindowTitle(self.t("项目自动保存", "Project AutoSave"))
        form = QFormLayout(d)
        projects = QComboBox()
        project_row = QHBoxLayout()
        project_row.addWidget(projects, 1)
        project_row.addWidget(self.button("刷新", "Refresh", lambda:refresh()))
        form.addRow(self.t("当前项目", "Current project"), project_row)
        open_project = self.button("打开当前项目", "Open current project", lambda:focus())
        form.addRow(open_project)
        check = QCheckBox(self.t("定时保存已选项目", "Save this project on a timer"))
        minutes = QSpinBox()
        minutes.setRange(1,43200)
        form.addRow(check)
        form.addRow(self.t("分钟", "Minutes"), minutes)
        save = self.button("立即保存项目", "Save project now", lambda:save_now())
        form.addRow(save)
        hint = QLabel()
        hint.setWordWrap(True)
        form.addRow(hint)
        buttons = QDialogButtonBox(QDialogButtonBox.Ok | QDialogButtonBox.Cancel)
        form.addRow(buttons)
        chosen = None
        drafts = {}

        def remember():
            if chosen and chosen.origin:
                minutes.interpretText()
                drafts[chosen.identity] = check.isChecked(), minutes.value()

        def select(index):
            nonlocal chosen
            remember()
            chosen = projects.itemData(index) if index >= 0 else None
            interval = self.intervals.get(str(chosen.origin)) if chosen and chosen.origin else None
            settings = (interval is not None, interval or self.prefs.value("interval", 5, type=int))
            enabled, amount = drafts.get(chosen.identity, settings) if chosen else settings
            check.setChecked(enabled)
            minutes.setValue(amount)
            can_save = bool(chosen and chosen.origin)
            for widget in (check, minutes, save, buttons.button(QDialogButtonBox.Ok)):
                widget.setEnabled(can_save)
            open_project.setEnabled(chosen is not None)
            message = ""
            if not chosen:
                message = self.t("请选择正在运行的 Studio 项目。", "Select a running Studio project.")
            elif not can_save:
                message = self.t("新项目请先在 Studio 手动保存一次，然后刷新。",
                                 "Save the new project in Studio once, then refresh.")
            hint.setText(message)

        def refresh(initial=False):
            previous = self.target if initial else chosen
            live = studio.targets()
            current = studio.destination(live, previous) if previous or initial else None
            projects.blockSignals(True)
            projects.clear()
            for item in live:
                name = f"{item.title} · {item.pid}"
                if not item.origin:
                    name += self.t("（未保存）", " (unsaved)")
                projects.addItem(name, item)
                projects.setItemData(projects.count()-1, str(item.origin or item.title), Qt.ToolTipRole)
            projects.setPlaceholderText(self.t("选择项目", "Select a project") if live else
                                        self.t("没有正在运行的项目", "No running projects"))
            projects.setCurrentIndex(live.index(current) if current else -1)
            projects.blockSignals(False)
            select(projects.currentIndex())

        def current_target():
            if chosen:
                current = next((item for item in studio.targets() if item.identity == chosen.identity), None)
                if current:
                    return current
            refresh()
            hint.setText(self.t("所选项目已变化，请核对项目后再操作。", "The selected project changed. Check the project before continuing."))
            return None

        def focus():
            item = current_target()
            if item and not studio.focus(item):
                hint.setText(self.t("无法切换到所选 Studio 窗口。", "Could not activate the selected Studio window."))

        def save_now():
            item = current_target()
            if item and item.origin:
                self.request_save(item, activate=True)
                hint.setText(self.statusBar().currentMessage())

        def apply():
            item = current_target()
            if not item or not item.origin:
                return
            key = str(item.origin)
            minutes.interpretText()
            count = minutes.value()
            self.prefs.setValue("interval", count)
            if check.isChecked():
                self.intervals[key] = count
                active = self.timers.get(key)
                if not active or active[0].identity != item.identity or active[1] != count:
                    self.timers[key] = item, count, time.monotonic() + count*60
            else:
                self.intervals.pop(key, None)
                self.timers.pop(key, None)
            self.prefs.setValue("projectIntervals", json.dumps(self.intervals))
            d.accept()

        projects.currentIndexChanged.connect(select)
        buttons.accepted.connect(apply)
        buttons.rejected.connect(d.reject)
        refresh(initial=True)
        d.exec()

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
        # Keep repetitive Direct3D frame diagnostics out of the install test log.
        def log_message(mode, context, message):
            if mode or not str(context.category).startswith("qt.webengine"):
                print(f"Qt {mode}: {message}", flush=True)
        qInstallMessageHandler(log_message)
        print("Starting installed GUI test", flush=True)
    prefs = QSettings("PandaKit","PandaKit Windows")
    if sys.argv[1:] == ["--check-blender"]:
        return 0 if find_blender(prefs.value("blender", "", type=str)) else 1
    if sys.argv[1:] == ["--setup-blender"]:
        app = QApplication(sys.argv[:1])
        app.setWindowIcon(QIcon(str(ws.ICON)))
        english = prefs.value("language", "zh" if QLocale.system().name().startswith("zh") else "en") == "en"
        dialog = BlenderDialog(prefs, lambda zh, en: en if english else zh)
        if dialog.available:
            return 0
        QTimer.singleShot(0, dialog.start)
        return 0 if dialog.exec() == QDialog.Accepted else 1
    if sys.argv[1:] == ["--ensure-blender"]:
        from blender_runtime import ensure_blender
        try:
            ensure_blender(prefs.value("blender", "", type=str))
        except Exception as error:
            import logging
            import tempfile
            logging.basicConfig(filename=str(Path(tempfile.gettempdir()) / "PandaKit-Blender-install.log"), level=logging.ERROR)
            logging.error("Blender installation failed: %s", error)
            return 1
        return 0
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
