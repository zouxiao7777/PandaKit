"""Read a Studio send-dialog screenshot and let the operator confirm each slot."""
import numpy as np
from io import BytesIO
from PIL import Image, ImageCms
from PySide6.QtCore import Qt
from PySide6.QtGui import QColor, QImage, QPixmap
from PySide6.QtWidgets import (QColorDialog, QDialog, QDialogButtonBox, QFormLayout,
    QHBoxLayout, QLabel, QLineEdit, QMessageBox, QPushButton, QScrollArea, QVBoxLayout, QWidget)


def card_samples(image, colors):
    """Locate a unique complete sequence of project-color cards at the same scale."""
    profile = image.info.get("icc_profile")
    image = image.convert("RGB")
    if profile:
        image = ImageCms.profileToProfile(image, ImageCms.ImageCmsProfile(BytesIO(profile)),
                                          ImageCms.createProfile("sRGB"))
    rgb = np.asarray(image, dtype="int16")
    h, w = rgb.shape[:2]
    neutral = (rgb[:, :, 0] >= 158) & (rgb[:, :, 0] <= 229) & (rgb.max(2) - rgb.min(2) < 12)
    expected = np.array([[int(v[i:i+2], 16) for i in (1, 3, 5)] for v in colors])
    cards = []
    for y, row in enumerate(neutral):
        edges = np.flatnonzero(np.diff(row, prepend=False, append=False))
        for start, end in zip(edges[::2], edges[1::2]):
            width = end - start
            if not 52 <= width <= 410:
                continue
            scale = width / 92
            def xy(dx, dy):
                return start + round(dx * scale), y + round(dy * scale)
            if xy(91, 50)[0] >= w or xy(91, 50)[1] >= h or xy(0, -18)[1] < 0:
                continue
            def pixel(dx, dy):
                x, yy = xy(dx, dy)
                return rgb[yy, x]
            def median(dx,dy):
                x,yy=xy(dx,dy)
                return np.median(rgb[yy-1:yy+2,x-1:x+2],axis=(0,1)).astype(int)
            source = median(7, -6)
            if np.min(np.max(np.abs(expected-source), axis=1)) >= 15 or max(abs(pixel(85,-6)-source)) >= 14:
                continue
            color = median(19,15)
            if any(max(abs(pixel(19,dy)-color)) > 14 for dy in (13,17)):
                continue
            if sum(max(abs(pixel(dx,15)-pixel(3,15))) > 48 for dx in range(5,27)) < 2:
                continue
            if any(abs(start-c[0]) < 5*scale+2 and abs(y-c[1]) < 4*scale+1 for c in cards):
                continue
            cards.append((start, y, width, source, tuple(map(int, color))))
    rows = []
    for card in sorted(cards, key=lambda c:c[1]):
        if not rows or card[1]-rows[-1][0][1] >= max(3,card[2]/15):
            rows.append([])
        rows[-1].append(card)
    ordered = [c for row in rows for c in sorted(row,key=lambda c:c[0])]
    matches = []
    for i in range(len(ordered)-len(expected)+1):
        group = ordered[i:i+len(expected)]
        if all(max(abs(c[3]-e)) < 15 and abs(c[2]-group[0][2]) < max(9,group[0][2]/13)
               for c,e in zip(group,expected)):
            matches.append(group)
    return matches[0] if len(matches)==1 else []


class MappingDialog(QDialog):
    def __init__(self, parent, file, slots, colors):
        super().__init__(parent)
        self.t = parent.t
        self.setWindowTitle(self.t("核对发送窗口耗材卡", "Check send-dialog filament cards"))
        with Image.open(file) as img:
            if img.width * img.height > 40_000_000:
                raise ValueError("截图过大 / Screenshot too large")
            samples = card_samples(img, [colors[i] for i in slots])
        self.rows = []
        layout = QVBoxLayout(self)
        layout.addWidget(QLabel(self.t("请对照本盘发送窗口，确认每卷耗材的槽号和颜色。",
                                      "Check the slot label and spool color against this plate’s send dialog.")))
        screen = QPixmap(str(file))
        view = QLabel()
        view.setPixmap(screen.scaled(800, 380, Qt.KeepAspectRatio, Qt.SmoothTransformation))
        layout.addWidget(view)
        area = QScrollArea()
        area.setWidgetResizable(True)
        pane = QWidget()
        form = QFormLayout(pane)
        for n, i in enumerate(slots):
            row = QHBoxLayout()
            tray = QLineEdit()
            tray.setMaxLength(16)
            tray.setPlaceholderText(self.t("槽号，如 A1", "Slot, e.g. A1"))
            row.addWidget(tray)
            pick = QPushButton()
            pick.clicked.connect(lambda _, b=pick:self.choose(b))
            self.set_color(pick, QColor(*samples[n][4]) if samples else QColor())
            row.addWidget(pick)
            if samples:
                x,y,w,_,_ = samples[n]
                crop = QLabel()
                crop.setPixmap(screen.copy(int(x),int(y-18*w/92),int(w),round(48*w/92)).scaledToWidth(100))
                row.addWidget(crop)
            form.addRow(f"F{i+1}  {colors[i]}", row)
            self.rows.append((i, tray, pick))
        area.setWidget(pane)
        layout.addWidget(area)
        buttons = QDialogButtonBox(QDialogButtonBox.Ok | QDialogButtonBox.Cancel)
        buttons.accepted.connect(self.accept)
        buttons.rejected.connect(self.reject)
        layout.addWidget(buttons)
        self.resize(740, 650)

    def set_color(self, b, color):
        b.setProperty("hex", color.name().upper() if color.isValid() else "")
        b.setText(b.property("hex") or self.t("选择线盘颜色…", "Choose spool color…"))
        if color.isValid():
            b.setStyleSheet(f"border-left: 18px solid {color.name()}; padding:4px")

    def choose(self, b):
        c = QColorDialog.getColor(QColor(b.property("hex") or "#ffffff"), self)
        if c.isValid():
            self.set_color(b,c)

    def accept(self):
        seen = {}
        self.cards = []
        for i,tray,button in self.rows:
            label, color = tray.text().strip().upper(), button.property("hex")
            if not label or not color or (label in seen and seen[label] != color):
                QMessageBox.information(self, "PandaKit", self.t("请核对每个槽号和颜色。", "Verify every slot and color."))
                return
            seen[label] = color
            self.cards.append(dict(slot=i, tray=label, color=color))
        super().accept()
