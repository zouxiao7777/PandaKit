// Both preview canvases use the same scroll units and native device classification.
function bindPreviewScroll(element, onScroll) {
  element.addEventListener('wheel', event => {
    if (event.target.closest?.('button, input, select')) return
    event.preventDefault()
    // The app forwards the same native event with its scroll phase preserved.
    if (event.isTrusted && window.pandaKitPreviewScroll) return
    const scaleX = event.deltaMode === 2 ? element.clientWidth : event.deltaMode === 1 ? 16 : 1
    const scaleY = event.deltaMode === 2 ? element.clientHeight : event.deltaMode === 1 ? 16 : 1
    const dx = event.deltaX * scaleX, dy = event.deltaY * scaleY
    // Standalone browser previews lack AppKit phases. Line/page wheels zoom;
    // smooth pixel deltas support two-finger panning.
    const pan = event.pandaKitPan ?? (!event.ctrlKey && event.deltaMode === 0 &&
      (dx !== 0 || Math.abs(dy) < 40))
    onScroll(event, pan, dx, dy)
  }, { passive: false })
}
