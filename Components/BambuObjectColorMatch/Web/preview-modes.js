const previewModes = document.getElementById('previewModes');
previewModes.innerHTML = `<div class="modeSegments">
                  <button id="browseMode" type="button" aria-pressed="true">
                    <svg viewBox="0 0 24 24" aria-hidden="true"><path id="modelCube" d="m12 2 9 5v10l-9 5-9-5V7Zm-9 5 9 5 9-5m-9 5v10"/></svg>
                    <span data-t="browseMode"></span>
                  </button>
                  <button id="pickMode" type="button" aria-pressed="false">
                    <svg viewBox="0 0 24 24" aria-hidden="true"><path d="m14 5 5 5m-6-3 4-4a2 2 0 0 1 3 3l-4 4m-2-3-9 9-1 4 4-1 9-9"/></svg>
                    <span id="pickLabel"></span>
                  </button>
                </div>
                <small id="pickShortcut"></small>`;

function bindPreviewModes(canvas, available, toggle, onPointer) {
  const mac = /Mac|iPhone|iPad/.test(navigator.platform);
  const native = ['match:', 'plate:'].includes(location.protocol);
  let started = null;
  function reset() { started = null; }
  function update(held, within, standalone, time) {
    if (!standalone || !within || !available() || document.querySelector('dialog[open]')) {
      reset();
    } else if (held) {
      started ??= time;
    } else {
      const tap = started !== null && time >= started && time - started < 350;
      reset();
      if (tap) toggle();
    }
  }
  function key(event) {
    if (native || event.repeat) return;
    if (event.key !== (mac ? 'Meta' : 'Control')) { reset(); return; }
    const within = canvas.matches(':hover') || previewModes.matches(':hover,:has(:focus-visible)');
    const alone = !event.altKey && !event.shiftKey && !(mac ? event.ctrlKey : event.metaKey);
    update(event.type === 'keydown', within, alone, event.timeStamp);
  }
  window.pandaKitPreviewModifier = event => {
    const hit = document.elementFromPoint(event.x, event.y);
    const overCanvas = hit === canvas;
    update(event.held, overCanvas || previewModes.contains(hit) || previewModes.matches(':has(:focus-visible)'), event.standalone, event.time);
    onPointer?.(overCanvas ? {clientX:event.x, clientY:event.y} : null);
  };
  window.addEventListener('keydown', key, true);
  window.addEventListener('keyup', key);
  window.addEventListener('blur', reset);
  document.addEventListener('visibilitychange', () => { if (document.hidden) reset(); });
  document.addEventListener('pointerdown', reset, true);
  return {reset, keyLabel: mac ? '⌘' : 'Ctrl'};
}
