"""Private resources and message bridge for the embedded PandaKit editor."""
import json
import re

from PySide6.QtCore import QFile, QIODevice, QObject, Signal, Slot
from PySide6.QtWebChannel import QWebChannel
from PySide6.QtWebEngineCore import (QWebEnginePage, QWebEngineProfile, QWebEngineScript,
    QWebEngineSettings, QWebEngineUrlRequestJob, QWebEngineUrlScheme, QWebEngineUrlSchemeHandler)
from PySide6.QtWidgets import QApplication

from workspace import WEB, PLATE

ASSETS = {f.name for f in WEB.iterdir() if f.suffix in (".html", ".css", ".js")}
PLATE_ASSETS = {f.name for f in PLATE.iterdir() if f.suffix in (".html", ".css", ".js")}
SHARED = {"color-names.js", "preview-scroll.js", "preview-modes.js", "preview-modes.css"}
BINARY = {"vertices", "faces", "rgb", "adjacent", "area", "labels", "split-neighbors", "base", "target", "paths"}
MIME = {".html": b"text/html", ".css": b"text/css", ".js": b"text/javascript", ".bin": b"application/octet-stream"}


def register():
    scheme = QWebEngineUrlScheme(b"panda")
    scheme.setSyntax(QWebEngineUrlScheme.Syntax.Host)
    scheme.setFlags(QWebEngineUrlScheme.Flag.SecureScheme | QWebEngineUrlScheme.Flag.FetchApiAllowed)
    QWebEngineUrlScheme.registerScheme(scheme)


class Files(QWebEngineUrlSchemeHandler):
    def __init__(self, root, parent):
        super().__init__(parent)
        self.root = root

    def requestStarted(self, job):
        url = job.requestUrl()
        parts = url.path().split("/")
        path = None
        if len(parts) == 3 and parts[1] == "color" and parts[2] in ASSETS:
            path = WEB / parts[2]
        if len(parts) == 3 and parts[1] == "plate" and parts[2] in PLATE_ASSETS | SHARED:
            path = (WEB if parts[2] in SHARED else PLATE) / parts[2]
        if (len(parts) == 4 and parts[1] == "data" and re.fullmatch(r"[0-9a-f-]{36}", parts[2])
                and parts[3] in {s + ".bin" for s in BINARY}):
            path = self.root / parts[2] / parts[3]
        if url.host() != "app" or not path or job.requestMethod() != b"GET":
            job.fail(QWebEngineUrlRequestJob.Error.RequestDenied)
            return
        f = QFile(str(path), job)
        if f.open(QIODevice.OpenModeFlag.ReadOnly):
            job.reply(MIME[path.suffix], f)
        else:
            job.fail(QWebEngineUrlRequestJob.Error.UrlNotFound)


class Page(QWebEnginePage):
    def acceptNavigationRequest(self, url, kind, main):
        return main and url.scheme() == "panda" and url.host() == "app" and url.path() in (
            "/color/import.html", "/plate/index.html")

    def createWindow(self, kind):
        return None


class Bridge(QObject):
    message = Signal(dict)

    @Slot(str)
    def post(self, raw):
        data = json.loads(raw)
        if isinstance(data, dict):
            self.message.emit(data)


def configure(view, root, receive, english):
    # Each editor gets its own origin storage and its own temporary data root.
    profile = QWebEngineProfile(QApplication.instance())
    handler = Files(root, profile)
    profile.installUrlSchemeHandler(b"panda", handler)
    page = Page(profile, view)
    page.destroyed.connect(profile.deleteLater)
    view.setPage(page)
    page.settings().setAttribute(QWebEngineSettings.WebAttribute.JavascriptCanOpenWindows, False)
    page.settings().setAttribute(QWebEngineSettings.WebAttribute.NavigateOnDropEnabled, False)
    channel = QWebChannel(page)
    bridge = Bridge(channel)
    bridge.message.connect(receive)
    channel.registerObject("desktop", bridge)
    page.setWebChannel(channel)
    qjs = QFile(":/qtwebchannel/qwebchannel.js")
    if not qjs.open(QIODevice.OpenModeFlag.ReadOnly):
        raise RuntimeError("Qt WebChannel library unavailable")
    script = QWebEngineScript()
    script.setInjectionPoint(QWebEngineScript.InjectionPoint.DocumentCreation)
    script.setWorldId(QWebEngineScript.ScriptWorldId.MainWorld)
    script.setSourceCode(bytes(qjs.readAll()).decode() + """
        window.initialLanguage = LANG;
        const desktopReady = new Promise(resolve => new QWebChannel(qt.webChannelTransport,
            ch => resolve(ch.objects.desktop)));
        window.webkit = {messageHandlers:{host:{postMessage:msg => desktopReady.then(
            desktop => desktop.post(JSON.stringify(msg)))}}};
    """.replace("LANG", json.dumps("en" if english else "zh")))
    page.scripts().insert(script)
    # Keep Python overrides and the registered QObject alive until the view closes.
    view.bindings = profile, handler, page, channel, bridge
    return page
