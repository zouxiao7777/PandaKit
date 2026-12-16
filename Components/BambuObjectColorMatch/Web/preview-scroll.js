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
    // smooth pixel deltas support trackpad navigation.
    const trackpad = event.pandaKitPan ?? (!event.ctrlKey && event.deltaMode === 0 &&
      (dx !== 0 || Math.abs(dy) < 40))
    onScroll(event, trackpad, dx, dy)
  }, { passive: false })
}

// Both renderers use orthographic panes. panUnit is the half-span of a pane
// at zoom 1, measured in the same coordinates as pan and the orbit pivot.
class PreviewCamera {
  constructor(canvas) { this.canvas = canvas }

  cameraAxes() {
    const ca = Math.cos(this.az), sa = Math.sin(this.az), ce = Math.cos(this.el), se = Math.sin(this.el)
    return {eye:[ca*ce,sa*ce,se], right:[-sa,ca,0], up:[-ca*se,-sa*se,ce]}
  }

  startCameraDrag(event) {
    this.scrollOrbit = null
    this.canvas.focus({preventScroll:true})
    this.canvas.setPointerCapture(event.pointerId)
    return {
      pointer:event.pointerId, button:event.button, moved:false,
      x0:event.clientX, y0:event.clientY, x:event.clientX, y:event.clientY,
      pan:event.button === 1 || (event.button === 2 && event.shiftKey),
      pivot:event.button === 2 && !event.shiftKey ? this.orbitPivotAt(event) : null,
    }
  }

  moveCameraDrag(drag, event) {
    if (Math.hypot(event.clientX - drag.x0, event.clientY - drag.y0) > 4) drag.moved = true
    if (!drag.moved) return
    const dx = event.clientX - drag.x, dy = event.clientY - drag.y
    drag.x = event.clientX
    drag.y = event.clientY
    if (drag.pan) this.panByPixels(dx, dy)
    else this.orbitByPixels(dx, dy, drag.pivot)
    this.draw()
  }

  isPickClick(drag, event) {
    return drag.button === 0 && event.button === 0 && !drag.moved &&
      Math.hypot(event.clientX - drag.x0, event.clientY - drag.y0) <= 4
  }

  orbitByPixels(dx, dy, pivot) {
    const previous = pivot && this.cameraAxes()
    this.az -= dx * .009
    this.el = Math.max(-1.55, Math.min(1.55, this.el + dy * .009))
    if (pivot) {
      // Cancel the projected displacement of the original surface hit.
      const next = this.cameraAxes()
      for (let i = 0; i < 3; i++) {
        this.pan[0] += pivot[i] * (next.right[i] - previous.right[i])
        this.pan[1] += pivot[i] * (next.up[i] - previous.up[i])
      }
    }
  }

  panByPixels(dx, dy) {
    const size = Math.min(this.canvas.clientWidth / this.paneCount, this.canvas.clientHeight)
    if (size <= 0) return
    const scale = 2 * this.panUnit / (size * this.zoom)
    this.pan[0] -= dx * scale
    this.pan[1] += dy * scale
  }

  changeZoom(factor, event) {
    this.scrollOrbit = null
    const next = Math.min(32, Math.max(.12, this.zoom * factor))
    if (Number.isFinite(event?.clientX) && Number.isFinite(event.clientY)) {
      const box = this.canvas.getBoundingClientRect(), paneWidth = box.width / this.paneCount
      if (paneWidth > 0 && box.height > 0) {
        const x = ((event.clientX - box.left) % paneWidth) - paneWidth / 2
        const y = box.height / 2 - (event.clientY - box.top)
        const delta = 2 * this.panUnit * (1 / this.zoom - 1 / next) / Math.min(box.height, paneWidth)
        this.pan[0] += x * delta
        this.pan[1] += y * delta
      }
    }
    this.zoom = next
    this.draw()
  }

  bindCameraScroll({available, beforeWheel, afterMove, pinchStart} = {}) {
    let pinchScale = null
    const canvas = this.canvas
    bindPreviewScroll(canvas, (event, trackpad, dx, dy) => {
      if (pinchScale !== null || (available && !available())) return
      if (beforeWheel?.(event, dx, dy)) {
        this.scrollOrbit = null
        return
      }
      if (!trackpad) {
        this.changeZoom(Math.exp(-Math.max(-100, Math.min(100, dy)) * .008), event)
      } else if (event.shiftKey) {
        this.scrollOrbit = null
        this.panByPixels(-dx, -dy)
        this.draw()
      } else {
        const id = event.pandaKitGestureID, last = this.scrollOrbit
        // AppKit supplies a gesture ID through momentum. On DOM-only hosts
        // a pause marks the next gesture and its new hit point.
        if (!last || last.id !== id || (id == null && event.timeStamp - last.time > 200)) {
          this.scrollOrbit = {id, pivot:this.orbitPivotAt(event)}
        }
        this.scrollOrbit.time = event.timeStamp
        this.orbitByPixels(-dx, -dy, this.scrollOrbit.pivot)
        this.draw()
      }
      afterMove?.(event)
    })
    canvas.addEventListener('gesturestart', event => {
      if (available && !available()) return
      event.preventDefault()
      pinchStart?.()
      this.scrollOrbit = null
      pinchScale = 1
    }, {passive:false})
    canvas.addEventListener('gesturechange', event => {
      if (pinchScale === null) return
      event.preventDefault()
      if (!Number.isFinite(event.scale) || event.scale <= 0) return
      this.changeZoom(event.scale / pinchScale, event)
      pinchScale = event.scale
      afterMove?.(event)
    }, {passive:false})
    canvas.addEventListener('gestureend', event => {
      if (pinchScale !== null) event.preventDefault()
      pinchScale = null
    }, {passive:false})
    const reset = () => { pinchScale = null; this.scrollOrbit = null }
    window.addEventListener('blur', reset)
    document.addEventListener('visibilitychange', () => { if (document.hidden) reset() })
  }
}
