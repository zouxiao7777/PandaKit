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

function isPreviewModeTab(event, canvas) {
  if (event.key !== 'Tab' || event.shiftKey || event.ctrlKey || event.metaKey ||
      event.altKey || event.isComposing || document.querySelector('dialog[open]')) return false;
  const focus = document.activeElement;
  return focus === canvas || previewModes.contains(focus) ||
    ((canvas.matches(':hover') || previewModes.matches(':hover')) &&
     !focus?.matches('input,select,textarea,[contenteditable],:focus-visible'));
}

// Draw the primary marker in the same coordinate space as the mirrored panes.
// WebKit and WebEngine can otherwise substitute a system cursor for SVG URLs.
function attachPreviewPointer(surface) {
  const marker = document.createElement('i')
  marker.className = 'previewPointer'
  marker.setAttribute('aria-hidden','true')
  surface.after(marker)
  const hide = () => surface.classList.remove('hasPointer')
  function move(e) {
    if (e.pointerType === 'touch') return hide()
    const rect = surface.getBoundingClientRect()
    const x = e.clientX-rect.left, y = e.clientY-rect.top
    if (x < 0 || y < 0 || x >= rect.width || y >= rect.height) return hide()
    marker.style.transform = 'translate('+x+'px,'+y+'px)'
    surface.classList.add('hasPointer')
  }
  for (const type of ['pointerenter','pointermove','pointerdown','pointerup']) surface.addEventListener(type,move)
  for (const type of ['pointerleave','pointercancel']) surface.addEventListener(type,hide)
  window.addEventListener('blur',hide)
  document.addEventListener('visibilitychange',() => { if (document.hidden) hide() })
}
attachPreviewPointer(document.querySelector('canvas[data-preview-scroll]'))
