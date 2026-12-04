"""Blender status, explicit installation and recovery for the Windows desktop."""
from PySide6.QtCore import Qt, QThread, Signal
from PySide6.QtWidgets import (QDialog, QFileDialog, QHBoxLayout, QLabel, QProgressBar,
                               QPushButton, QVBoxLayout)

from blender_runtime import ensure_blender, find_blender, InstallCancelled, probe


class InstallThread(QThread):
    progress = Signal(str, int)

    def __init__(self, configured, parent):
        super().__init__(parent)
        self.configured = configured
        self.error = None
        self.cancelled = False

    def run(self):
        try:
            ensure_blender(self.configured, progress=self.progress.emit, cancelled=self.isInterruptionRequested)
        except InstallCancelled:
            self.cancelled = True
        except Exception as exc:
            self.error = str(exc)


class BlenderDialog(QDialog):
    def __init__(self, prefs, translate, parent=None, source=None):
        super().__init__(parent)
        self.prefs = prefs
        self.t = translate
        self.worker = None
        self.stopping = False
        self.setWindowTitle(self.t("Blender 依赖检查", "Blender dependency check"))
        self.setMinimumWidth(450)
        layout = QVBoxLayout(self)
        if source:
            pending = QLabel(self.t(f"导入「{source.name}」需要 Blender。", f"Blender is required to import {source.name}."))
            pending.setTextFormat(Qt.PlainText)
            pending.setWordWrap(True)
            layout.addWidget(pending)
        self.message = QLabel()
        self.message.setTextFormat(Qt.PlainText)
        self.message.setWordWrap(True)
        self.message.setTextInteractionFlags(Qt.TextSelectableByMouse)
        layout.addWidget(self.message)
        self.progress = QProgressBar()
        layout.addWidget(self.progress)
        row = QHBoxLayout()
        self.select = QPushButton(self.t("选择已有 Blender…", "Choose existing Blender…"))
        self.select.clicked.connect(self.select_file)
        row.addWidget(self.select)
        row.addStretch()
        self.install = QPushButton(self.t("下载并安装", "Download and install"))
        self.install.clicked.connect(self.start)
        row.addWidget(self.install)
        self.close_button = QPushButton()
        self.close_button.clicked.connect(self.dismiss)
        row.addWidget(self.close_button)
        layout.addLayout(row)
        self.available = self.detect()
        self.progress.hide()
        self.install.setVisible(not self.available)
        self.select.setVisible(not self.available)
        if self.available:
            self.message.setText(self.t("已找到可用的 Blender", "Blender is ready") + "\n" + str(self.available))
            self.close_button.setText(self.t("确定", "OK"))
        else:
            self.message.setText(self.t(
                "未找到 Blender 4.5 或更高版本。可选择已有程序，或从 blender.org 下载 Blender 5.0.1，校验后安装到当前用户目录。",
                "Blender 4.5 or later was not found. Choose an existing copy or download Blender 5.0.1 from blender.org. PandaKit verifies the download and installs it for this user."))
            self.close_button.setText(self.t("取消", "Cancel"))

    def detect(self):
        return find_blender(self.prefs.value("blender", "", type=str))

    def select_file(self):
        file, _ = QFileDialog.getOpenFileName(self, self.t("选择 Blender", "Choose Blender"),
                                              self.prefs.value("blender", "", type=str), "Blender (blender.exe)")
        if not file:
            return
        if not probe("--candidate", file):
            self.message.setText(self.t("请选择 Blender 4.5 或更高版本的 blender.exe。",
                                        "Select blender.exe from Blender 4.5 or later."))
            return
        self.prefs.setValue("blender", file)
        self.accept()

    def start(self):
        if self.worker:
            return
        if self.detect():
            self.accept()
            return
        self.install.setEnabled(False)
        self.select.setEnabled(False)
        self.update_progress("download", -1)
        self.progress.show()
        self.worker = InstallThread(self.prefs.value("blender", "", type=str), self)
        self.worker.progress.connect(self.update_progress)
        self.worker.finished.connect(self.finished_install)
        self.worker.start()

    def update_progress(self, phase, percent):
        if self.stopping:
            return
        if phase == "download":
            title = self.t("正在下载 Blender…", "Downloading Blender…")
        else:
            title = self.t("校验通过，正在安装 Blender…", "Download verified. Installing Blender…")
        self.message.setText(title)
        self.progress.setRange(0, 0 if percent < 0 else 100)
        if percent >= 0:
            self.progress.setValue(percent)

    def finished_install(self):
        worker = self.worker
        self.worker = None
        worker.deleteLater()
        if self.stopping or worker.cancelled:
            self.reject()
        elif not worker.error and self.detect():
            self.accept()
        else:
            self.progress.hide()
            self.message.setText(self.t("安装失败。", "Installation failed.") + "\n" +
                                 (worker.error or self.t("未找到 Blender。", "Blender could not be found.")))
            self.install.setText(self.t("重试", "Retry"))
            self.install.setEnabled(True)
            self.select.setEnabled(True)

    def dismiss(self):
        if self.available:
            self.accept()
        else:
            self.reject()

    def reject(self):
        if self.worker:
            self.stopping = True
            self.close_button.setEnabled(False)
            self.message.setText(self.t("正在取消并清理下载…", "Cancelling and removing temporary files…"))
            self.worker.requestInterruption()
            return
        super().reject()

    def closeEvent(self, event):
        if self.worker:
            self.reject()
            event.ignore()
        else:
            super().closeEvent(event)
