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
    source = directory / "样件.obj"
    source.write_text("o Sample\nv 0 0 0\nv 10 0 0\nv 0 10 0\nv 0 0 10\n"
                      "f 1 3 2\nf 1 2 4\nf 2 3 4\nf 3 1 4\n", encoding="utf-8")
    out = directory / "配色.3mf"
    slice_path = directory / "切片.gcode"
    slice_path.write_text("; filament_colour = #FF0000\n; filament_type = PLA\n; filament: 1\n"
                          "; FEATURE: Outer wall\nM83\nG1 X1 Y1 Z0.2\nG1 X10 E1\nG1 Y10 E1\n",encoding="ascii")
    original_save = QFileDialog.getSaveFileName
    QFileDialog.getSaveFileName = lambda *args:(str(out), "3MF")
    if home.engine != "builtin" or home.engine_picker.currentData() != "builtin":
        raise RuntimeError("The installed app must default to the built-in engine")
    # Inspect the optional dependency and exercise the cancelled Blender import.
    home.engine = "blender"
    ready = home.refresh_blender()
    dependency_checks = []
    def inspect_dialog():
        dialog = QApplication.activeModalWidget()
        if isinstance(dialog, BlenderDialog):
            if dialog.install.isVisible() == (not ready) and dialog.worker is None:
                dependency_checks.append("Blender status dialog")
            dialog.reject()
    QTimer.singleShot(0, inspect_dialog)
    home.blender_dialog()
    if not ready:
        obj = directory / "取消导入.fbx"
        obj.touch()
        QTimer.singleShot(0, inspect_dialog)
        if home.open_file(obj) is not None:
            raise RuntimeError("Cancelled Blender-dependent import opened an editor")
    if len(dependency_checks) != (1 if ready else 2):
        raise RuntimeError("Installed Blender dependency dialog check failed")
    home.engine = "builtin"
    home.refresh_blender()
    editor = home.open_file(source)
    print("Opened model editor", flush=True)
    started = time.monotonic()
    checks = []
    def finish(err=None):
        print("Finished checks", checks, "error:", err, flush=True)
        QFileDialog.getSaveFileName = original_save
        report.write_text(json.dumps(dict(checks=checks, blender=dependency_checks, engine=home.engine, error=err),ensure_ascii=False),encoding="utf-8")
        QApplication.exit(1 if err else 0)
    def timeout():
        modal = QApplication.activeModalWidget()
        print("Timeout at", checks, "modal:", type(modal).__name__,
              getattr(modal, "text", lambda: "")(), flush=True)
        finish("Installed editor did not complete all four checks")
    QTimer.singleShot(105000, timeout)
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
        print("Opening", kind, flush=True)
        editor = home.open_file(out if kind=="restore" else slice_path)
        later()
    def later():
        QTimer.singleShot(300,poll)
    def imported(ok):
        if not ok:
            later()
            return
        print("Model imported, testing local selection and orbit", flush=True)
        editor.page.runJavaScript("""(() => {
            const canvas = $('model')
            canvas.focus()
            const tab = () => canvas.dispatchEvent(new KeyboardEvent('keydown',{key:'Tab',bubbles:true,cancelable:true}))
            if (tab() || !picking || !$('pickShortcut').textContent.includes('Tab')) return false
            $('pickScope').value = 'local'
            $('pickScope').dispatchEvent(new Event('change'))
            const color = $('precision'), edge = $('boundary')
            const colorStart = color.valueAsNumber, edgeStart = edge.valueAsNumber
            const wheel = (dx, dy) => $('model').dispatchEvent(new WheelEvent('wheel', {
                deltaX: dx, deltaY: dy, ctrlKey: true, cancelable: true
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
            choose('guided')
            if ($('guidePanel').hidden || $('guideActions').hidden) return false
            choose('brush')
            const brush = $('brushDiameter'), diameter = brush.valueAsNumber
            wheel(0, -64)
            if ($('brushPanel').hidden || brush.valueAsNumber <= diameter ||
                !$('boundaryPanel').hidden || !$('sameColorControl').hidden) return false
            wheel(0, 64)
            if (brush.valueAsNumber !== diameter) return false
            function surfaceHit() {
                const box = canvas.getBoundingClientRect()
                for (let y = 1; y < 12; y++) for (let x = 1; x < 12; x++) {
                    const point = {clientX:Math.round(box.left + box.width*x/(12*stage.panes.length)),
                                   clientY:Math.round(box.top + box.height*y/12), button:0}
                    const face = stage.pick(point)
                    if (face >= 0) return {point, face}
                }
                return {}
            }
            const {point:hit, face} = surfaceHit()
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
            if (stage.brushCursor) return false
            // Switching to browse resizes the preview when the selection toolbar closes.
            const target = surfaceHit().point
            if (!target) return false
            const orbit = new WheelEvent('wheel', {...target, deltaX:12, deltaY:8, cancelable:true})
            const pivot = stage.surfacePoint(stage.pick(orbit), orbit)
            if (!pivot) return false
            function projection() {
                const {right, up} = stage.cameraAxes()
                return [right, up].map((axis,j) => axis.reduce((n,v,i) =>
                    n+v*(pivot[i]-stage.center[i])/stage.radius, 0) - stage.pan[j])
            }
            const before = projection(), az = stage.az
            canvas.dispatchEvent(orbit)
            const after = projection()
            return stage.az !== az && Math.hypot(before[0]-after[0], before[1]-after[1]) < 0.000001
        })()""", checked_ranges)
    def checked_ranges(ok):
        if not ok:
            finish("The installed editor failed the local selection, Ctrl-scroll or cursor-centered orbit check")
            return
        checks.append("load mesh and palette, render WebGL and exercise all four selection methods and verify brush undo and cursor-centered orbit")
        print("Exporting the fixture through the editor", flush=True)
        editor.page.runJavaScript("document.getElementById('step2').click();document.getElementById('save').click()")
        later()
    def restored(ok):
        if ok:
            checks.append("reopen color assignments")
            switch("plate")
        else:
            later()
    def rendered(ok):
        if not ok:
            later()
            return
        print("Testing print preview controls", flush=True)
        editor.page.runJavaScript("""(() => {
            const c = viewer.canvas, box = c.getBoundingClientRect()
            const point = {clientX:box.left+box.width/4, clientY:box.top+box.height/2}
            const mouse = (type, dx, mods={}) => c.dispatchEvent(new PointerEvent(type, {
                ...point, clientX:point.clientX+dx, button:2, pointerId:1, pointerType:'mouse', bubbles:true, ...mods
            }))
            // Scripted events have no device capture token. Real WebEngine capture is left intact after the test.
            c.setPointerCapture = () => {}
            try {
                c.focus()
                const tab = new KeyboardEvent('keydown',{key:'Tab',bubbles:true,cancelable:true})
                if (c.dispatchEvent(tab) || mode!=='inspect') return false
                const az = viewer.az
                mouse('pointerdown',0); mouse('pointermove',12); mouse('pointerup',12)
                if (Math.abs(viewer.az-az+.108)>.0001 || selection!==-1) return false
                const orbit = viewer.az, x = viewer.pan[0]
                mouse('pointerdown',0,{shiftKey:true}); mouse('pointermove',12); mouse('pointerup',12)
                if (viewer.az!==orbit || viewer.pan[0]===x) return false
                c.dispatchEvent(new WheelEvent('wheel',{...point,deltaX:8,deltaY:4,cancelable:true}))
                return viewer.az!==orbit && document.activeElement===c && by('pickShortcut').textContent.includes('Tab')
            } finally {
                delete c.setPointerCapture
            }
        })()""", checked_plate)
    def checked_plate(ok):
        if not ok:
            finish("Print check failed Tab, right-drag orbit, Shift-pan or touchpad orbit")
            return
        checks.append("render sliced G-code and navigate print check in inspect mode")
        finish()
    later()
