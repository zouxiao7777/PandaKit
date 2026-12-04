"""Exercise the installed desktop app with a private fixture and real web views."""
import json
import time
from pathlib import Path
from zipfile import ZipFile

from PySide6.QtCore import QTimer
from PySide6.QtWidgets import QApplication, QFileDialog

from blender_dialog import BlenderDialog


def exercise(home, report):
    print("Creating test fixtures", flush=True)
    directory = report.parent / "PandaKit 测试"
    directory.mkdir(exist_ok=True)
    source = directory / "样件.amf"
    source.write_text("""<amf unit="millimeter"><object id="1"><mesh><vertices>""" +
        "".join(f"<vertex><coordinates><x>{x}</x><y>{y}</y><z>{z}</z></coordinates></vertex>" for x,y,z
                in ((0,0,0),(10,0,0),(0,10,0),(0,0,10))) + "</vertices><volume>" +
        "".join(f"<triangle><v1>{a}</v1><v2>{b}</v2><v3>{c}</v3></triangle>" for a,b,c
                in ((0,1,2),(0,1,3),(1,2,3),(0,2,3))) + "</volume></mesh></object></amf>", encoding="utf-8")
    out = directory / "配色.3mf"
    slice_path = directory / "切片.gcode"
    slice_path.write_text("; filament_colour = #FF0000\n; filament_type = PLA\n; filament: 1\n"
                          "; FEATURE: Outer wall\nM83\nG1 X1 Y1 Z0.2\nG1 X10 E1\nG1 Y10 E1\n",encoding="ascii")
    original_save = QFileDialog.getSaveFileName
    QFileDialog.getSaveFileName = lambda *args:(str(out), "3MF")
    # Exercise the installed desktop's dependency button and a cancelled gated import.
    ready = home.refresh_blender()
    dependency_checks = []
    def inspect_dialog():
        dialog = QApplication.activeModalWidget()
        if isinstance(dialog, BlenderDialog):
            if dialog.install.isVisible() == (not ready) and dialog.worker is None:
                dependency_checks.append("Blender status dialog")
            dialog.reject()
    QTimer.singleShot(0, inspect_dialog)
    home.dependency_button.click()
    if not ready:
        obj = directory / "取消导入.obj"
        obj.touch()
        QTimer.singleShot(0, inspect_dialog)
        if home.open_file(obj) is not None:
            raise RuntimeError("Cancelled Blender-dependent import opened an editor")
    if len(dependency_checks) != (1 if ready else 2):
        raise RuntimeError("Installed Blender dependency dialog check failed")
    editor = home.open_file(source)
    print("Opened model editor", flush=True)
    started = time.monotonic()
    checks = []
    def finish(err=None):
        QFileDialog.getSaveFileName = original_save
        report.write_text(json.dumps(dict(checks=checks, blender=dependency_checks, error=err),ensure_ascii=False),encoding="utf-8")
        QApplication.exit(1 if err else 0)
    def poll():
        if time.monotonic() - started > 90:
            editor.page.runJavaScript("document.body.innerText.slice(-1400)", lambda msg:finish(f"Timeout: {msg}"))
            return
        if len(checks) == 0:
            editor.page.runJavaScript("typeof hasGeometry!=='undefined' && hasGeometry && !!paletteID && groups.length>0 && "
                "sourceFileName===" + json.dumps(source.name) + " && sourceFilePath===" + json.dumps(str(source)),
                imported)
        elif len(checks) == 1:
            if editor.result == out:
                try:
                    with ZipFile(out) as archive:
                        assert archive.testzip() is None and "Metadata/color_match.json" in archive.namelist()
                    checks.append("export 3MF through editor")
                    switch("restore")
                except Exception as exc:
                    finish(str(exc))
                    return
            else:
                later()
        elif len(checks) == 2:
            editor.page.runJavaScript("typeof restored!=='undefined' && restored && hasGeometry", restored)
        else:
            editor.page.runJavaScript("typeof pathOK!=='undefined' && pathOK && viewer.count>0", rendered)
    def switch(kind):
        nonlocal editor
        editor = home.open_file(out if kind=="restore" else slice_path)
        later()
    def later():
        QTimer.singleShot(300,poll)
    def imported(ok):
        if not ok:
            later()
            return
        editor.page.runJavaScript("""(() => {
            $('pickMode').click()
            $('pickScope').value = 'local'
            $('pickScope').dispatchEvent(new Event('change'))
            const color = $('precision'), edge = $('boundary')
            const colorStart = color.valueAsNumber, edgeStart = edge.valueAsNumber
            const wheel = (dx, dy) => $('model').dispatchEvent(new WheelEvent('wheel', {
                deltaX: dx, deltaY: dy, altKey: true, cancelable: true
            }))
            const method = $('pickRangeMode')
            const choose = mode => { method.value = mode; method.dispatchEvent(new Event('change')) }
            if (method.value !== 'color' || !$('boundaryPanel').hidden) return false
            wheel(0, -64)
            const adjusted = color.valueAsNumber
            if (adjusted <= colorStart || edge.valueAsNumber !== edgeStart) return false
            choose('boundary')
            wheel(64, 0)
            if (edge.valueAsNumber !== edgeStart || !$('precisionPanel').hidden) return false
            wheel(0, -64)
            if (color.valueAsNumber !== adjusted || edge.valueAsNumber <= edgeStart) return false
            if (!$('sameColorControl').hidden) return false
            choose('brush')
            const brush = $('brushDiameter'), diameter = brush.valueAsNumber
            wheel(0, -64)
            if ($('brushPanel').hidden || brush.valueAsNumber <= diameter ||
                !$('boundaryPanel').hidden || !$('sameColorControl').hidden) return false
            wheel(0, 64)
            if (brush.valueAsNumber !== diameter) return false
            const box = canvas.getBoundingClientRect()
            let hit, face
            for (let y = 1; y < 12 && !hit; y++) for (let x = 1; x < 12 && !hit; x++) {
                const point = {clientX:box.left + box.width*x/(12*stage.panes.length),
                               clientY:box.top + box.height*y/12, button:0}
                face = stage.pick(point)
                if (face >= 0) hit = point
            }
            if (!hit) return false
            hover(face,hit)
            if (!stage.brushCursor || !stage.highlight?.faces.includes(face)) return false
            brushStart(face,hit)
            brushEnd(false)
            if (!draft?.covered[face] || !selection.countRegions(draft)) return false
            $('undoPick').click()
            if (draft.size || !$('regionCount').value.startsWith('0 ')) return false
            $('cancelDraft').click()
            $('browseMode').click()
            return !stage.brushCursor
        })()""", checked_ranges)
    def checked_ranges(ok):
        if not ok:
            finish("The installed editor failed the local selection mode and Alt-scroll check")
            return
        checks.append("load mesh and palette, render WebGL and exercise all three selection methods and undo a brush stroke")
        editor.page.runJavaScript("document.getElementById('step2').click();document.getElementById('save').click()")
        later()
    def restored(ok):
        if ok:
            checks.append("reopen color assignments")
            switch("plate")
        else:
            later()
    def rendered(ok):
        if ok:
            checks.append("render sliced G-code toolpaths")
            finish()
        else:
            later()
    later()
