import base64
from PIL import ImageGrab
import json
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from pathlib import Path
from tempfile import TemporaryDirectory
from uuid import uuid4
from zipfile import BadZipFile

from PySide6.QtCore import Qt, QUrl, Signal, Slot
from PySide6.QtWidgets import QFileDialog, QInputDialog, QMainWindow, QMessageBox
from PySide6.QtWebEngineWidgets import QWebEngineView

from browser import configure
from plate_check import MappingDialog
import studio
import printer
from device_palette import device_palette
import workspace as ws


class Editor(QMainWindow):
    done = Signal(object, object, object)

    def __init__(self, home, source, kind, destination=None, *, studio_object_picker=False):
        super().__init__()
        self.setAttribute(Qt.WA_DeleteOnClose)
        self.home, self.source, self.kind = home, source, kind
        self.engine = home.engine
        self.t = home.t
        self.bound = destination
        self.studio_object_picker = studio_object_picker
        self.pending_reload = None
        self.object_bound = destination if (kind == "object" and destination and destination.origin and
                                            destination.origin.resolve() == source.resolve()) else None
        if kind == "object" and self.object_bound is None:
            self.object_bound = studio.object_target(source, None)
        self.target = None
        self.running = {}
        self.follows_target = kind == "import"
        self.result = None
        self.dirty = self.paused_draft = self.drafting = self.busy = False
        self.ids = []
        self.snapshots = {}
        self.mix_serial = 0
        self.pending_mix = None
        self.scratch = TemporaryDirectory(prefix="PandaKit-", ignore_cleanup_errors=True)
        self.root = Path(self.scratch.name)
        studio_path = home.setting("studio")
        self.session = ws.ColorSession(self.root, source, Path(studio_path).parent if studio_path else None)
        self.executor = ThreadPoolExecutor(1)
        self.done.connect(self.finished)
        self.view = QWebEngineView()
        self.view.setContextMenuPolicy(Qt.NoContextMenu)
        self.setCentralWidget(self.view)
        self.page = configure(self.view, self.root, self.receive, home.english)
        self.page.destroyed.connect(self.scratch.cleanup)
        self.setWindowTitle(f"{source.name} · PandaKit")
        self.resize(1280, 820)
        self.setMinimumSize(820, 580)
        if kind == "plate":
            self.members = ws.plates(source)
            self.current_plate = next(iter(self.members))
            self.page.setUrl(QUrl("panda://app/plate/index.html"))
        else:
            entry = "object" if kind == "object" else "import"
            self.page.setUrl(QUrl("panda://app/color/import.html?entry="+entry))

    def call(self, fn, data):
        self.page.runJavaScript(f"void {fn}({json.dumps(data,ensure_ascii=True,allow_nan=False)})")

    def send(self, event, data=None):
        self.call("receive", dict(data or {}, type=event))

    def job(self, work, success, failure=None, *, conflict=None):
        if self.busy:
            return
        self.busy = True
        def run():
            try:
                result = work()
            except Exception as exc:
                handler = conflict if conflict and isinstance(exc, ws.project.ProjectChangedError) else failure
                self.done.emit(handler or self.error, str(exc), None)
            else:
                self.done.emit(success, result, None)
        self.executor.submit(run)

    @Slot(object, object, object)
    def finished(self, callback, result, _):
        self.busy = False
        try:
            callback(result)
        except Exception as exc:
            self.error(str(exc))

    def error(self, message):
        if self.kind == "plate":
            self.call("loaded", dict(token=self.token, error=message))
        else:
            self.send("error", dict(channel="model", message=message))
        self.statusBar().showMessage(message)

    def confirm_leave(self):
        return not (self.dirty or self.drafting or self.paused_draft) or QMessageBox.question(self, "PandaKit", self.t(
            "放弃当前未保存的配色修改？", "Discard unsaved color edits?")) == QMessageBox.Yes

    def closeEvent(self, event):
        if self.busy or not self.confirm_leave():
            if self.busy:
                self.statusBar().showMessage(self.t("请等待当前操作完成。", "Wait for the current operation to finish."))
            event.ignore()
            return
        self.executor.shutdown(wait=False)
        self.home.editors.discard(self)
        event.accept()

    def load_model(self, ids, *, applied=False, saved_name=None):
        self.ids = ids
        if ids:
            self.send("selection", dict(ids=ids))
        self.send("reading", dict(name=self.source.name, path=str(self.source)))
        self.snapshots.clear()
        blender, step = self.home.setting("blender"), self.home.setting("step")
        palette = self.target.config if self.follows_target and self.target else None
        def loaded(messages):
            self.dirty = self.paused_draft = self.drafting = False
            for event, data in messages:
                if event == "palette" and self.follows_target and self.bound:
                    if not palette:
                        self.session.palette = self.session.palette_source = None
                        self.send("paletteUnavailable")
                        continue
                    data.update(sourceID=self.bound.identity, name=self.bound.title)
                if event == "groups" and saved_name:
                    data.update(savedName=saved_name, applied=applied, pendingReload=self.pending_reload is not None)
                self.send(event, data)
        self.job(lambda:self.session.load(self.kind, ids, blender, step, palette, self.engine), loaded)

    def reload_object_project(self):
        if self.busy or not self.confirm_leave():
            return
        replacement = ws.ColorSession(self.root, self.source, self.session.studio)
        self.send("reloadingObject")
        def read():
            messages = replacement.load("object", self.ids, None, None)
            return replacement.catalog(replacement.mesh / "source.3mf"), messages
        def loaded(result):
            objects, messages = result
            self.session = replacement
            self.snapshots.clear()
            self.pending_reload = self.result = None
            self.dirty = self.drafting = self.paused_draft = False
            self.send("reading", dict(name=self.source.name, path=str(self.source)))
            self.send("objects", dict(objects=objects))
            self.send("selection", dict(ids=self.ids))
            for event, data in messages:
                self.send(event, data)
        self.job(read, loaded, lambda err: self.send("error", dict(channel="objectReload", message=err)))

    def open_objects(self, objects):
        self.send("objects", dict(objects=objects))
        if self.studio_object_picker:
            self.job(lambda:studio.selected_object_ids(self.object_bound, objects),
                     lambda ids:self.send("chooseProjectObjects", dict(ids=ids)),
                     lambda _:self.send("chooseProjectObjects", dict(ids=[])))
        elif len(objects) == 1:
            self.load_model([objects[0]["id"]])
        else:
            self.send("chooseProjectObjects")

    def list_sources(self):
        projects = studio.targets()
        self.running = {p.identity:p for p in projects}
        self.target = studio.destination(projects,self.bound)
        if self.target:
            self.bound = self.target
        self.send("projects", dict(items=[p.item() for p in projects],
                  targetID=self.target.identity if self.target else "", targetName=self.target.title if self.target else ""))

    def read_palette(self, file, ident, follow):
        self.follows_target = follow
        if not file:
            self.session.palette = self.session.palette_source = None
            self.send("paletteUnavailable")
            return
        self.send("readingPalette", dict(name=file.name, sourceID=ident))
        self.job(lambda:self.session.load_palette(file,ident), lambda msg:self.send("palette",msg),
                 lambda err:self.send("error",dict(channel="palette",message=err)))

    def change_source(self, object_mode):
        if self.busy:
            return
        path,_ = QFileDialog.getOpenFileName(self,self.t("选择项目" if object_mode else "选择模型",
            "Choose a project" if object_mode else "Choose a model"),str(self.source.parent),
            "3MF (*.3mf)" if object_mode else ws.model_filter(self.home.engine))
        if not path or not self.confirm_leave():
            return
        replacement = self.home.open_file(Path(path), "object" if object_mode else "import", destination=self.bound)
        if replacement:
            replacement.setGeometry(self.geometry())
            self.dirty = self.paused_draft = self.drafting = False
            self.close()

    @Slot(dict)
    def receive(self, msg):
        try:
            if self.kind == "plate":
                self.plate_action(msg)
            else:
                self.color_action(msg)
        except Exception as exc:
            self.error(str(exc))

    def color_action(self, m):
        a = m.get("action")
        s = self.session
        if a == "ready":
            self.send("language", dict(en=self.home.english))
            self.list_sources()
            if self.kind == "object":
                self.send("objectProject", dict(name=self.source.name,path=str(self.source)))
                self.job(s.catalog,self.open_objects)
            else:
                self.load_model([])
        elif a in ("dirty","drafting"):
            setattr(self,a,bool(m["value"]))
            if a == "drafting":
                self.paused_draft = bool(m.get("paused"))
        elif a in ("list", "listOnly"):
            self.list_sources()
            if a == "list" and self.follows_target and self.bound and not self.busy and self.confirm_leave():
                self.read_palette(self.target.config if self.target else None, self.bound.identity, True)
        elif a == "destination" and self.kind != "object" and not self.busy and not self.drafting:
            self.list_sources()
            target = self.running.get(m.get("id"))
            if target and target != self.target and (not self.follows_target or self.confirm_leave()):
                self.bound = target
                self.list_sources()
                if self.follows_target:
                    self.read_palette(self.target.config if self.target else None, self.bound.identity, True)
        elif a == "devices":
            self.send("devices", dict(items=[dict(id="lan", name=self.t("连接局域网打印机…","Connect to a LAN printer…"))]))
        elif a == "device" and m.get("id")=="lan" and not self.busy and self.confirm_leave():
            connection = printer.get_connection(self,s.studio)
            if connection:
                host,serial,model,code,ca = connection
                self.send("readingPalette",dict(name=model+" · AMS",sourceID="device-lan"))
                def read():
                    out=ws.folder(self.root)
                    ws.project.dump(out/"report.json",printer.read_report(host,serial,code,ca))
                    ws.project.dump(out/"device.json",dict(model=model,name=model))
                    device_palette(out/"report.json",out/"device.json",s.studio,out)
                    s.palette,s.palette_source=out,None
                    return dict(id=out.name,name=model+" · AMS",sourceID="device-lan",items=ws.project.load(out/"palette.json"))
                self.follows_target = False
                self.job(read,lambda data:self.send("palette",data),lambda err:self.send("error",dict(channel="palette",message=err)))
        elif a == "targetProjectColors":
            src = self.source if self.source.suffix.lower() == ".3mf" else s.palette_source
            data = []
            if self.kind != "object" and self.target:
                src = self.target.config
            if src:
                try:
                    cfg = json.loads(ws.match.config_bytes(src,s.studio))
                    names = cfg.get("filament_settings_id",[])
                    data = [dict(id=i+1,hex=v[:7],name=names[i] if i < len(names) else "")
                            for i,v in enumerate(cfg.get("filament_colour",[]))]
                except (OSError,ValueError,KeyError,BadZipFile):
                    pass
            self.send("targetProjectColors",dict(request=m["request"],items=data))
        elif a in ("model","importMode","current","open","editMode"):
            self.change_source(a in ("current","open","editMode"))
        elif a == "cancelMix":
            self.mix_serial += 1
            self.pending_mix = None
        elif a == "mix":
            if s.palette and s.groups and m["palette"] == s.palette.name and m["group"] == s.groups.name:
                self.mix_serial += 1
                self.pending_mix = m
                if not self.busy:
                    self.start_mix()
        elif self.busy:
            return
        elif a == "select" and self.kind == "object" and m.get("projectPath") == str(self.source):
            if self.confirm_leave():
                self.load_model(m["ids"])
            else:
                self.send("selection",dict(ids=self.ids))
        elif a == "rememberPalette" and s.palette and m["id"] == s.palette.name:
            self.snapshots[m["id"]] = s.palette, s.palette_source, self.follows_target
        elif a == "restoreObjectPalette" and m["id"] in self.snapshots:
            s.palette, s.palette_source, self.follows_target = self.snapshots[m["id"]]
        elif a == "regroup" and s.groups and m["group"] == s.groups.name:
            self.send("grouping",dict(count=m["count"]))
            self.job(lambda:s.regroup(m["count"],m["smooth"],m["gap"],m["regions"]),
                     lambda data:self.send("groups",data),lambda err:self.send("error",dict(channel="group",message=err)))
        elif a in ("default","objectPalette","live","project") and self.confirm_leave():
            if a == "default":
                self.read_palette(ws.ENGINE/"default.config","sample",False)
            elif a == "objectPalette":
                self.read_palette(self.source,"object",False)
            elif a == "live" and m["id"] in self.running:
                self.read_palette(self.running[m["id"]].config,m["id"],self.target == self.running[m["id"]])
            elif a == "project":
                file,_ = QFileDialog.getOpenFileName(self,"3MF",str(self.source.parent),"3MF (*.3mf)")
                if file:
                    self.read_palette(Path(file),"file",False)
        elif a in ("export","applyObject","copyObject","mixProject","add"):
            self.save(a,m)
        elif a == "reloadObjectProject" and self.kind == "object" and m.get("projectPath") == str(self.source):
            self.reload_object_project()
        elif a == "retryObjectReload" and self.pending_reload:
            target, receipt_path = self.pending_reload
            def retry():
                def verify():
                    ws.project.verify_reload(self.source,receipt_path)
                verify()
                return studio.retry_project(target,self.source,ws.project.load(receipt_path),verify)
            def reloaded(current):
                self.pending_reload = None
                self.object_bound = current
                self.send("appliedObject")
            self.send("saving")
            self.job(retry,reloaded,lambda err:self.send("error",dict(channel="export",message=err)))
        elif a in ("reopen","openResult") and self.result:
            self.home.open_studio(self.result)
        elif a == "refineResult" and self.result:
            self.home.open_file(self.result,"object")

    def start_mix(self):
        message, serial = self.pending_mix, self.mix_serial
        self.pending_mix = None
        def reply(result=None, error=None):
            if serial == self.mix_serial:
                if error:
                    self.send("mixResult",dict(token=message["token"],error=error))
                else:
                    out, data = result
                    if data.get("changed"):
                        self.session.palette = out
                        if data.get("filamentAdded") or data.get("kitAdded"):
                            self.follows_target = False
                        self.dirty = True
                    self.send("mixResult",data)
            if self.pending_mix:
                self.start_mix()
        self.job(lambda:self.session.mix(message),reply,lambda err:reply(error=err))

    def save(self, action, msg):
        edit = self.kind=="object"
        if edit and msg.get("projectPath") != str(self.source):
            self.send("error",dict(channel="export",message=self.t("项目已更换，请重试。","The project changed. Try again.")))
            return
        if action == "add" and not edit:
            self.list_sources()
            target = self.target
            if not target or target.identity != msg.get("targetID"):
                self.send("error",dict(channel="export",message=self.t("请重新选择目标项目。","Select the destination project again.")))
                return
            self.send("adding")
            def deliver():
                file, palette, request = self.session.model_for_project(msg,target.config)
                current = next((p for p in studio.targets() if p.identity == target.identity), None)
                if not current or not current.config:
                    raise ValueError(self.t("目标项目已关闭或切换。","The destination closed or changed."))
                ws.match.check_target(palette,current.config,request,self.session.studio)
                return studio.import_model(current,file)
            self.job(deliver, lambda confirmed:self.send("sent" if confirmed else "checkStudio",dict(target=target.title)),
                     lambda err:self.send("error",dict(channel="export",message=err)))
            return
        if action == "applyObject" and edit:
            dest = self.source
        else:
            path,_ = QFileDialog.getSaveFileName(self,"3MF",str(self.source.with_name(self.source.stem+"-PandaKit.3mf")),"3MF (*.3mf)")
            if not path:
                return
            dest = Path(path)
            if dest.resolve() == self.source.resolve():
                raise ValueError(self.t("请为导出副本选择新文件名。","Choose a new filename for the copy."))
        self.send("saving")
        written = []
        def write():
            if not (edit and dest == self.source):
                return self.session.save(dest,msg,edit,copy=edit)
            staged = dest.with_name(".pandakit-" + uuid4().hex + ".3mf")
            try:
                self.session.save(staged,msg,True)
                target = studio.object_target(dest,self.object_bound)
                def commit():
                    ws.project.apply(dest,self.session.mesh,None,staged=staged)
                    if target:
                        written.append((target,self.session.mesh / "reload.json"))
                if target:
                    return studio.reload_project(target,dest,ws.project.load(self.session.mesh / "reload.json"),commit)
                commit()
            finally:
                staged.unlink(missing_ok=True)

        def saved(loaded):
            self.result, self.dirty = dest, False
            if edit and dest == self.source:
                self.pending_reload = None
                self.object_bound = loaded
                self.load_model(self.ids, applied=loaded is not None, saved_name=dest.name)
            else:
                self.send("saved",dict(name=str(dest) if edit else dest.name))
            if action == "mixProject":
                self.home.open_studio(dest)
        def failed(message):
            if written:
                self.pending_reload = written[0]
                self.result = dest
                self.load_model(self.ids,saved_name=dest.name)
            else:
                self.send("error",dict(channel="export",message=message))
        self.job(write,saved,failed, conflict=lambda err: self.send("error", dict(
            channel="export", code="projectChanged", message=err)))

    def load_slice(self):
        out = ws.folder(self.root)
        self.token = out.name
        index = self.current_plate
        self.call("loading",self.token)
        def loaded(data):
            self.slice_data = data
            self.call("loaded",dict(data, token=self.token))
        self.job(lambda:ws.load_plate(self.source,self.members[index],out),loaded)

    def plate_action(self, m):
        a = m.get("name")
        if a in ("ready","refresh"):
            items = [dict(id=k,label=f"{self.source.name} · {k}") for k in self.members]
            self.call("setSources",dict(list=items,id=self.current_plate))
            if not self.busy:
                self.load_slice()
        elif a=="select" and m["id"] in self.members and not self.busy:
            self.current_plate = m["id"]
            self.call("setSources",dict(list=[dict(id=k,label=f"{self.source.name} · {k}") for k in self.members],id=self.current_plate))
            self.load_slice()
        elif a=="fullscreen":
            self.showNormal() if self.isFullScreen() else self.showFullScreen()
        elif a=="closeWithoutSaving":
            self.close()
        elif a=="ams" and m.get("token")==self.token:
            file = self.choose_print_image()
            if file:
                self.page.runJavaScript("JSON.stringify(used)",lambda ids:self.map_image(file,json.loads(ids)))
        elif a=="save" and m.get("token")==self.token:
            path,_ = QFileDialog.getSaveFileName(self,"PNG",str(self.source.with_suffix(".png")),"PNG (*.png)")
            if path:
                Path(path).write_bytes(base64.b64decode(m["png"],validate=True))

    def choose_print_image(self):
        windows = studio.print_dialogs()
        if windows:
            browse = self.t("打开截图文件…","Open screenshot file…")
            options = [name for hwnd,name in windows] + [browse]
            selected,ok = QInputDialog.getItem(self,"PandaKit",self.t("选择此打印盘的发送窗口","Select this plate’s send dialog"),options,0,False)
            if not ok:
                return None
            if selected != browse:
                hwnd = windows[options.index(selected)][0]
                if (hwnd,selected) not in studio.print_dialogs():
                    raise ValueError(self.t("发送窗口已变更，请重试。","The send dialog changed. Try again."))
                path = self.root / "send-window.png"
                ImageGrab.grab(window=hwnd).save(path)
                return str(path)
        return QFileDialog.getOpenFileName(self,self.t("选择此盘发送窗口的完整截图","Select a screenshot of this plate’s send dialog"),"","PNG / JPEG (*.png *.jpg *.jpeg)")[0]

    def map_image(self, file, used):
        try:
            colors = self.slice_data["colors"]
            slots = self.slice_data.get("slots") or [int(i) for i in used]
            if not slots or any(i<0 or i>=len(colors) for i in slots):
                raise ValueError(self.t("切片缺少可核对的耗材编号。","Missing filament IDs in the slice."))
            dialog = MappingDialog(self,file,slots,colors)
            if dialog.exec():
                self.call("mapped",dict(token=self.token,cards=dialog.cards,stamp=dict(source="import",date=datetime.now().strftime("%H:%M"))))
                self.statusBar().showMessage(self.t("已按截图确认。槽位更改请在 Studio 的发送窗口操作。","Checked against the screenshot. Change slot assignments in Studio’s send dialog."))
        except Exception as exc:
            self.call("notice",str(exc))
