// All panes and the picking pass share vertex/index buffers, camera and source IDs.
class MeshPreview {
  constructor(canvas, onPick, picker = null) {
    this.picker = picker
    this.selectionVisible = true
    this.browseFilter = -1
    this.browseOwnerOnly = false
    this.canvas = canvas
    const gl = (this.gl = canvas.getContext('webgl2', { alpha: true, antialias: true, preserveDrawingBuffer: true }))
    if (!gl) throw Error('WebGL 2 is unavailable')
    this.program = this.makeProgram(
      `#version 300 es
      layout(location=0) in vec3 position;
      layout(location=1) in float region;
      layout(location=2) in vec3 faceColor;
      flat out vec3 rawColor;
      flat out int regionID;
      flat out int triangle;
      out vec3 barycentric;
      uniform vec3 center, right, up, eye;
      uniform vec2 scale,pan;
      uniform float radius;
      out vec3 point;
      void main(){
        triangle = gl_VertexID / 3;
        int corner = gl_VertexID % 3;
        barycentric = vec3(corner == 0, corner == 1, corner == 2);
        rawColor=faceColor;regionID=int(region);point=(position-center)/radius;
        vec2 p=vec2(dot(point,right),dot(point,up))-pan;
        gl_Position=vec4(p*scale,-dot(point,eye)*.49,1.);
      }`,
      `#version 300 es
      precision highp float;
      precision highp int;
      in vec3 point;
      uniform vec3 light;
      uniform float flowPhase, paneOrigin, pixelRatio;
      uniform highp sampler2D visibleFaces;
      uniform int paneEnd;
      flat in int regionID;
      flat in int triangle;
      in vec3 barycentric;
      uniform highp usampler2D faceState, sourceOwners;
      uniform int faceWidth;
      uniform bool facePicking;
      uniform sampler2D atlas;
      uniform int atlasWidth,selectedRegion,selectedSlot;
      uniform bool picking,after,rawBefore,selectByColor,ownerOnly,preselecting,selectionVisible; flat in vec3 rawColor;
      out vec4 frag;
      bool selectedAt(ivec2 p) {
        if (p.x < int(paneOrigin) || p.x >= paneEnd || p.y < 0 || p.y >= textureSize(visibleFaces,0).y) return false;
        ivec4 bytes = ivec4(round(texelFetch(visibleFaces,p,0)*255.));
        int face = bytes.x + (bytes.y<<8) + (bytes.z<<16) + (bytes.w<<24) - 1;
        if (face < 0) return false;
        return (texelFetch(faceState,ivec2(face%faceWidth,face/faceWidth),0).r & 16u) != 0u;
      }
      void main(){
        int id=(facePicking ? triangle : regionID)+1;
        if(picking){frag=vec4(float(id&255),float((id>>8)&255),float((id>>16)&255),float((id>>24)&255))/255.;return;}
        uint state=0u;
        int owner=regionID, sourceOwner=regionID, targetID=regionID;
        if(facePicking) {
          state=texelFetch(faceState, ivec2(triangle%faceWidth, triangle/faceWidth),0).r;
          owner=int(state >> 5u);
          uvec2 ids=texelFetch(sourceOwners,ivec2(triangle%faceWidth,triangle/faceWidth),0).rg;
          sourceOwner=int(ids.r); targetID=int(ids.g);
        }
        int pos=targetID*2;ivec2 cell=ivec2(pos%atlasWidth,pos/atlasWidth);
        int materialCell=owner*2+1;
        vec4 before=texelFetch(atlas,cell,0);
        vec3 color=after?texelFetch(atlas,ivec2(materialCell%atlasWidth,materialCell/atlasWidth),0).rgb:(rawBefore?rawColor:before.rgb);
        vec3 normal=normalize(cross(dFdx(point),dFdy(point)));
        float shade=.78+.22*max(0.,dot(normal,light));
        bool matches=owner==selectedRegion || (!ownerOnly && sourceOwner==selectedRegion);
        if(selectByColor) matches=regionID==selectedRegion;
        bool muted=(selectedRegion>=0 && !matches) ||
          (selectedSlot>0 && int(round(before.a*255.))!=selectedSlot);
        vec3 base=muted?vec3(.79,.80,.79):max(color,vec3(.10));
        vec3 painted=base*shade;
        if (!selectionVisible) { frag=vec4(painted,1.); return; }
        bool marked = (state & 16u)!=0u;
        if(preselecting && matches) painted=mix(painted,vec3(.47,.88,1.),.19);
        if (marked) {
          painted=mix(painted,vec3(.15,.62,.73),.28);
          // Test the visible selection as a whole, including silhouettes and holes.
          ivec2 p=ivec2(gl_FragCoord.xy);
          int r=int(ceil(1.3*pixelRatio));
          if (!selectedAt(p+ivec2(r,0)) || !selectedAt(p-ivec2(r,0)) ||
              !selectedAt(p+ivec2(0,r)) || !selectedAt(p-ivec2(0,r))) {
            vec2 pixel=(gl_FragCoord.xy-vec2(paneOrigin,0.))/pixelRatio;
            float dash=smoothstep(-.20,.20,cos(6.283185*((pixel.x+.8*pixel.y)/10.-flowPhase)));
            painted=mix(vec3(.17,.40,.45),vec3(.86,.97,.96),dash);
          }
        }
        if ((state & 8u) != 0u && !marked) {
          vec3 edge=barycentric/max(fwidth(barycentric),vec3(.00001));
          float d=1.e5;
          if ((state & 1u)!=0u) d=min(d,edge.z);
          if ((state & 2u)!=0u) d=min(d,edge.x);
          if ((state & 4u)!=0u) d=min(d,edge.y);
          painted=vec3(.14,.75,.72)*shade;
          painted=mix(vec3(.04,.35,.32),painted,smoothstep(1.7,3.,d));
          painted=mix(vec3(.82,1.,.91),painted,smoothstep(.4,1.8,d));
        }
        frag=vec4(painted,1.);
      }`)
    gl.useProgram(this.program)
    this.u = {}
    for (const k of [
      'center',
      'right',
      'up',
      'eye',
      'scale',
      'pan',
      'radius',
      'light',
      'atlasWidth',
      'selectedRegion', 'selectByColor', 'preselecting', 'flowPhase', 'paneOrigin', 'pixelRatio', 'visibleFaces', 'paneEnd',
      'selectedSlot', 'selectionVisible', 'ownerOnly',
      'after',
      'picking',
      'rawBefore', 'faceState', 'sourceOwners', 'facePicking', 'faceWidth',
    ])
      this.u[k] = gl.getUniformLocation(this.program, k)
    this.vbo = gl.createBuffer()
    gl.bindBuffer(gl.ARRAY_BUFFER, this.vbo)
    gl.enableVertexAttribArray(0)
    gl.vertexAttribPointer(0, 3, gl.FLOAT, false, 20, 0)
    gl.enableVertexAttribArray(1)
    gl.vertexAttribPointer(1, 1, gl.FLOAT, false, 20, 12)
    gl.enableVertexAttribArray(2)
    gl.vertexAttribPointer(2, 3, gl.UNSIGNED_BYTE, true, 20, 16)
    this.faceTexture = gl.createTexture()
    this.sourceTexture = gl.createTexture()
    gl.uniform1i(this.u.sourceOwners, 3)
    gl.uniform1i(this.u.faceState, 1)
    gl.uniform1i(this.u.visibleFaces, 2)
    this.setFaceOwners(new Uint32Array(1))
    this.markedElements = gl.createBuffer()
    this.reducedMotion = matchMedia('(prefers-reduced-motion: reduce)')
    this.reducedMotion.addEventListener('change', () => this.draw())
    this.atlas = gl.createTexture()
    this.panes = ['reduced', 'after']
    this.slot = 0
    gl.enable(gl.DEPTH_TEST)
    gl.disable(gl.DITHER)
    this.pickBuffer = gl.createFramebuffer()
    this.pickColor = gl.createTexture()
    this.pickDepth = gl.createRenderbuffer()
    this.ranges = []
    this.selected = -1
    this.reset()
    window.addEventListener('focus', () => this.draw())
    document.addEventListener('visibilitychange', () => { if (!document.hidden) this.draw() })
    new ResizeObserver(() => this.draw()).observe(canvas)
    if (!onPick) return
    let drag = null
    const endBrush = cancelled => {
      const stroke = drag
      drag = null
      picker.brushEnd(cancelled)
      if (canvas.hasPointerCapture(stroke.pointer)) canvas.releasePointerCapture(stroke.pointer)
    }
    this.cancelBrushStroke = () => { if (drag?.brush) endBrush(true) }
    const moveBrush = event => {
      if (!picker.brushEnabled()) { endBrush(true); return }
      const dx = event.clientX - drag.x, dy = event.clientY - drag.y
      if (!dx && !dy) return
      const box = canvas.getBoundingClientRect()
      const pixelsPerUnit = this.zoom * Math.min(box.width / this.panes.length, box.height) / (2*this.radius)
      const spacing = Math.min(12, Math.max(.5, (this.brushCursor?.radius || 0) * pixelsPerUnit * .5))
      const steps = Math.ceil(Math.hypot(dx,dy) / spacing)
      const x = drag.x, y = drag.y
      for (let i = 1; i <= steps && drag?.brush; i++) {
        const sample = {clientX:x+dx*i/steps, clientY:y+dy*i/steps, button:drag.button,
          pointerId:event.pointerId, pointerType:event.pointerType, buttons:event.buttons,
          shiftKey:event.shiftKey, altKey:event.altKey, metaKey:event.metaKey, ctrlKey:event.ctrlKey}
        const face = this.pick(sample)
        if (face >= 0) picker.brushMove(face,sample)
      }
      if (drag) { drag.x = event.clientX; drag.y = event.clientY }
    }
    canvas.onpointerdown = (e) => {
      if (drag || e.button < 0 || e.button > 2) return
      this.scrollOrbit = null
      canvas.focus({preventScroll:true})
      this.pointer = {clientX:e.clientX, clientY:e.clientY}
      const brushInput = e.button === 0 && picker?.brushEnabled?.()
      const firstFace = brushInput ? this.pick(e) : -1
      drag = {
        pointer: e.pointerId,
        brush: firstFace >= 0,
        clickPick: e.button === 0 && !brushInput,
        x: e.clientX,
        y: e.clientY,
        x0: e.clientX,
        y0: e.clientY,
        button: e.button,
        moved: false,
        pan: e.button === 1 || (e.button === 2 && e.shiftKey),
        pivot: e.button === 2 && !e.shiftKey ? this.orbitPivotAt(e) : null,
      }
      canvas.setPointerCapture(e.pointerId)
      if (drag.brush) {
        picker.brushStart(firstFace,e)
        this.queueHover()
      }
    }
    canvas.onpointermove = (e) => {
      if (drag && drag.pointer !== e.pointerId) return
      this.pointer = {clientX:e.clientX, clientY:e.clientY}
      if (!drag) { this.queueHover(); return }
      if (drag.brush) {
        moveBrush(e)
        this.queueHover()
        return
      }
      const dx = e.clientX - drag.x,
        dy = e.clientY - drag.y
      if (Math.hypot(e.clientX - drag.x0, e.clientY - drag.y0) > 4) drag.moved = true
      if (!drag.moved) return
      this.clearHover(false)
      drag.x = e.clientX
      drag.y = e.clientY
      if (drag.pan) {
        this.panByPixels(dx, dy)
      } else {
        this.orbitByPixels(dx, dy, drag.pivot)
      }
      this.draw()
    }
    canvas.onpointerup = (e) => {
      if (!drag || drag.pointer !== e.pointerId) return
      if (drag.brush) {
        this.pointer = {clientX:e.clientX, clientY:e.clientY}
        moveBrush(e)
        if (drag) endBrush(false)
        this.queueHover()
        return
      }
      if (drag.clickPick && drag.button === e.button && !drag.moved &&
          Math.hypot(e.clientX - drag.x0, e.clientY - drag.y0) <= 4 && this.ranges.length) {
        if (picker && !picker.enabled()) {
          picker.browsePick?.(this.pick(e), e)
        } else {
          onPick(this.pick(e), e)
        }
      }
      if (drag?.moved) this.queueHover()
      drag = null
    }
    canvas.onpointercancel = canvas.onlostpointercapture = e => {
      if (!drag || drag.pointer !== e.pointerId) return
      this.cancelBrushStroke()
      drag = null
      this.clearHover()
    }
    window.addEventListener('blur', () => { this.cancelBrushStroke(); this.clearHover() })
    document.addEventListener('visibilitychange', () => { if (document.hidden) this.cancelBrushStroke() })
    canvas.onpointerleave = () => this.clearHover()
    canvas.oncontextmenu = (e) => e.preventDefault()
    let pinchScale = null
    bindPreviewScroll(canvas, (event, trackpad, dx, dy) => {
      if (pinchScale !== null) return
      this.pointer = {clientX: event.clientX, clientY: event.clientY}
      if (picker?.adjustWheel?.(event, dx, dy)) {
        this.scrollOrbit = null
        return
      }
      if (!trackpad) {
        this.changeZoom(Math.exp(-Math.max(-100, Math.min(100, dy)) * 0.008), event)
        return
      }
      if (event.shiftKey) {
        this.scrollOrbit = null
        this.panByPixels(-dx, -dy)
      } else {
        const id = event.pandaKitGestureID, last = this.scrollOrbit
        // AppKit identifies each gesture, including its momentum. DOM-only
        // wheels have no phases, so a pause starts a fresh hit test.
        if (!last || last.id !== id || (id == null && event.timeStamp - last.time > 200)) {
          this.scrollOrbit = {id, pivot:this.orbitPivotAt(event)}
        }
        this.scrollOrbit.time = event.timeStamp
        this.orbitByPixels(-dx, -dy, this.scrollOrbit.pivot)
      }
      this.queueHover()
      this.draw()
    })
    canvas.addEventListener('gesturestart', (e) => {
      e.preventDefault()
      this.cancelBrushStroke()
      this.scrollOrbit = null
      pinchScale = 1
    }, {passive:false})
    canvas.addEventListener('gesturechange', (e) => {
      e.preventDefault()
      if (pinchScale === null || !Number.isFinite(e.scale) || e.scale <= 0) return
      this.changeZoom(e.scale / pinchScale, e)
      pinchScale = e.scale
    }, {passive:false})
    canvas.addEventListener('gestureend', (e) => {
      e.preventDefault()
      pinchScale = null
    }, {passive:false})
  }
  makeProgram(vertex, fragment) {
    const gl = this.gl, program = gl.createProgram()
    for (const [type, source] of [[gl.VERTEX_SHADER,vertex],[gl.FRAGMENT_SHADER,fragment]]) {
      const shader = gl.createShader(type)
      gl.shaderSource(shader,source)
      gl.compileShader(shader)
      if (!gl.getShaderParameter(shader,gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(shader))
      gl.attachShader(program,shader)
      gl.deleteShader(shader)
    }
    gl.linkProgram(program)
    if (!gl.getProgramParameter(program,gl.LINK_STATUS)) throw Error(gl.getProgramInfoLog(program))
    return program
  }
  setSelectionVisible(visible) {
    if (this.selectionVisible === visible) return
    this.selectionVisible = visible
    if (!visible) { this.cancelBrushStroke?.(); this.setBrushCursor(null) }
    this.draw()
  }
  setBrowseFilter(row = -1, ownerOnly = false) {
    if (row === this.browseFilter && ownerOnly === this.browseOwnerOnly) return
    this.browseFilter = row
    this.browseOwnerOnly = ownerOnly
    this.draw()
  }
  orbitPivotAt(event) {
    const hit = this.surfacePoint(this.pick(event), event)
    return hit && hit.map((value, i) => (value - this.center[i]) / this.radius)
  }
  orbitByPixels(dx, dy, pivot) {
    const previous = pivot && this.cameraAxes()
    this.az -= dx * 0.009
    this.el = Math.max(-1.55, Math.min(1.55, this.el + dy * 0.009))
    if (pivot) {
      // Cancel the hit point's projected displacement as the camera turns.
      const next = this.cameraAxes()
      for (let i = 0; i < 3; i++) {
        this.pan[0] += pivot[i] * (next.right[i] - previous.right[i])
        this.pan[1] += pivot[i] * (next.up[i] - previous.up[i])
      }
    }
  }
  panByPixels(dx, dy) {
    const size = Math.min(this.canvas.clientWidth / this.panes.length, this.canvas.clientHeight)
    if (size <= 0) return
    const scale = 2 / (size * this.zoom)
    this.pan[0] -= dx * scale
    this.pan[1] += dy * scale
  }
  queueHover() {
    if (!this.pointer || !this.picker?.enabled() || !this.ranges.length || this.hoverFrame) return
    this.hoverFrame = requestAnimationFrame(() => {
      this.hoverFrame = 0
      if (this.pointer && this.picker.enabled()) this.picker.hover(this.pick(this.pointer), this.pointer)
    })
  }
  clearHover(forget = true) {
    if (forget) this.pointer = null
    this.setBrushCursor(null)
    this.picker?.hover(-1)
    if (this.hoverFrame) cancelAnimationFrame(this.hoverFrame)
    this.hoverFrame = 0
  }
  setFaceOwners(labels, base = labels, groups = [], targets = labels) {
    const gl = this.gl
    this.faceWidth = Math.min(gl.getParameter(gl.MAX_TEXTURE_SIZE), 2048, labels.length)
    this.faceHeight = Math.ceil(labels.length / this.faceWidth)
    this.facePixels = new Uint32Array(this.faceWidth * this.faceHeight)
    for (let i = 0; i < labels.length; i++) this.facePixels[i] = labels[i] * 32
    this.highlight = null
    this.markedIndexCount = 0
    gl.activeTexture(gl.TEXTURE1)
    gl.bindTexture(gl.TEXTURE_2D, this.faceTexture)
    gl.texImage2D(gl.TEXTURE_2D,0,gl.R32UI,this.faceWidth,this.faceHeight,0,gl.RED_INTEGER,gl.UNSIGNED_INT,this.facePixels)
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.NEAREST)
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.NEAREST)
    // Global picking can reach the base row underneath a whole-object assignment.
    const sources = new Uint32Array(this.facePixels.length * 2)
    for (let i = 0; i < labels.length; i++) {
      const owner = labels[i]
      const source = groups[owner]?.modelObject ? base[i] : owner
      sources[i * 2] = source
      sources[i * 2 + 1] = targets[i]
    }
    gl.activeTexture(gl.TEXTURE3)
    gl.bindTexture(gl.TEXTURE_2D,this.sourceTexture)
    gl.texImage2D(gl.TEXTURE_2D,0,gl.RG32UI,this.faceWidth,this.faceHeight,0,gl.RG_INTEGER,gl.UNSIGNED_INT,sources)
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.NEAREST)
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.NEAREST)
    gl.activeTexture(gl.TEXTURE0)
  }
  previewRegion(candidate) {
    if (candidate === this.highlight) return
    if (this.highlight) for (const face of this.highlight.faces) this.facePixels[face] &= ~15
    if (candidate) candidate.faces.forEach((face,i) => { this.facePixels[face] |= 8 | candidate.edges[i] })
    this.highlight = candidate
    this.uploadFacePixels()
  }
  markFaces(mask, count = 0) {
    // Only the selected triangles need repainting while the rest of the view is still.
    const indices = new Uint32Array(count * 3)
    let next = 0
    for (let i = 0; i < this.facePixels.length; i++) {
      const marked = mask?.[i]
      this.facePixels[i] = (this.facePixels[i] & ~16) | (marked ? 16 : 0)
      if (marked) {
        indices[next++] = i * 3
        indices[next++] = i * 3 + 1
        indices[next++] = i * 3 + 2
      }
    }
    this.markedIndexCount = next
    const gl = this.gl
    gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER,this.markedElements)
    gl.bufferData(gl.ELEMENT_ARRAY_BUFFER,indices,gl.DYNAMIC_DRAW)
    this.uploadFacePixels()
  }
  uploadFacePixels() {
    const gl = this.gl
    gl.activeTexture(gl.TEXTURE1)
    gl.bindTexture(gl.TEXTURE_2D,this.faceTexture)
    gl.texSubImage2D(gl.TEXTURE_2D,0,0,0,this.faceWidth,this.faceHeight,gl.RED_INTEGER,gl.UNSIGNED_INT,this.facePixels)
    gl.activeTexture(gl.TEXTURE0)
    this.draw()
  }
  changeZoom(by, event) {
    this.scrollOrbit = null
    const next = Math.min(32, Math.max(0.12, this.zoom * by))
    if (event && Number.isFinite(event.clientX) && Number.isFinite(event.clientY)) {
      const box = this.canvas.getBoundingClientRect(),
        paneWidth = box.width / this.panes.length
      const x = ((event.clientX - box.left) % paneWidth) - paneWidth / 2,
        y = box.height / 2 - (event.clientY - box.top)
      const delta = (2 * (1 / this.zoom - 1 / next)) / Math.min(box.height, paneWidth)
      this.pan[0] += x * delta
      this.pan[1] += y * delta
    }
    this.zoom = next
    this.queueHover()
    this.draw()
  }
  reset() {
    this.scrollOrbit = null
    this.az = this.initialAz ?? -1.4
    this.el = 0.14
    this.pan = [0, 0]
    this.zoom = 1.22
    this.draw()
  }
  clear() {
    this.scrollOrbit = null
    this.cancelBrushStroke?.()
    this.setBrushCursor(null)
    this.vertices = this.faces = null
    this.pickTile = null
    this.slot = 0
    this.ranges = []
    this.markedIndexCount = 0
    this.selected = -1
    this.browseFilter = -1
    this.browseOwnerOnly = false
    this.draw()
  }
  geometry(vertices, faces, labels, bounds, raw = null, keepCamera = false, base = labels, groups = [], targets = labels) {
    this.scrollOrbit = null
    this.cancelBrushStroke?.()
    this.setBrushCursor(null)
    this.pickKey = null
    const v = vertices instanceof Float32Array ? vertices : new Float32Array(vertices),
      f = faces instanceof Uint32Array ? faces : new Uint32Array(faces),
      ids = ArrayBuffer.isView(labels) ? labels : raw ? new Uint8Array(labels) : new Uint32Array(labels)
    if (f.length !== ids.length * 3) throw Error('Face count mismatch')
    if (this.picker) { this.vertices = v; this.faces = f }
    const data = new Float32Array(f.length * 5)
    const packed = new Uint8Array(data.buffer)
    if (raw && raw.length !== f.length) throw Error("Face color count mismatch")
    for (let i = 0; i < f.length; i++) {
      const dst = i * 5,
        src = f[i] * 3
      data[dst] = v[src]
      data[dst + 1] = v[src + 1]
      data[dst + 2] = v[src + 2]
      const face = Math.floor(i / 3)
      data[dst + 3] = targets[face]
      if (raw) {
        const src = face * 3, pos = dst * 4 + 16
        packed[pos] = raw[src]
        packed[pos+1] = raw[src+1]
        packed[pos+2] = raw[src+2]
      }
    }
    const gl = this.gl
    gl.bindBuffer(gl.ARRAY_BUFFER, this.vbo)
    gl.bufferData(gl.ARRAY_BUFFER, data, gl.STATIC_DRAW)
    if (this.picker) this.setFaceOwners(ids,base,groups,targets)
    this.ranges = [f.length]
    this.center = [0, 1, 2].map((i) => (bounds[i] + bounds[i + 3]) * 0.5)
    this.radius = Math.max(
      0.000001,
      Math.hypot(...[0, 1, 2].map((i) => bounds[i + 3] - bounds[i])) * 0.5,
    )
    this.initialAz = raw && bounds[3] - bounds[0] < bounds[4] - bounds[1] ? -0.16 : -Math.PI / 2 + 0.1
    if (!keepCamera) this.reset()
    else this.draw()
  }
  // Fit the visible silhouette of one object, independently of the main pan and zoom.
  fitFaces(vertices, indices, az, el) {
    this.az = az
    this.el = el
    const ca = Math.cos(az), sa = Math.sin(az), ce = Math.cos(el), se = Math.sin(el)
    let left = Infinity, right = -Infinity, bottom = Infinity, top = -Infinity
    for (const vertex of indices) {
      const i = vertex*3
      const x = vertices[i]-this.center[0], y = vertices[i+1]-this.center[1], z = vertices[i+2]-this.center[2]
      const u = -sa*x + ca*y
      const v = -ca*se*x - sa*se*y + ce*z
      left = Math.min(left,u)
      right = Math.max(right,u)
      bottom = Math.min(bottom,v)
      top = Math.max(top,v)
    }
    this.pan = [(left+right)/(2*this.radius),(bottom+top)/(2*this.radius)]
    this.fitAspect = this.canvas.clientWidth/this.canvas.clientHeight
    const span = Math.max((right-left)/Math.max(1,this.fitAspect),
                          (top-bottom)/Math.max(1,1/this.fitAspect),1e-8)
    this.zoom = 1.76*this.radius/span
  }
  colors(targets, assigned, palette) {
    const gl = this.gl
    this.aw = Math.min(2048, gl.getParameter(gl.MAX_TEXTURE_SIZE))
    const h = Math.ceil((Math.max(targets.length,assigned.length) * 2) / this.aw),
      data = new Uint8Array(this.aw * h * 4)
    const colors = palette.map((f) => [1, 3, 5].map((i) => parseInt(f.hex.slice(i, i + 2), 16)))
    targets.forEach(({hex},i) => {
      data.set([1,3,5].map(k => parseInt(hex.slice(k,k+2),16)),8 * i)
      data[i * 8 + 3] = i + 1
    })
    for (let i = 0; i < assigned.length; i++) {
      data.set(colors[assigned[i] - 1] || [174,178,174], 8 * i + 4)
      data[i * 8 + 7] = 255
    }
    gl.bindTexture(gl.TEXTURE_2D, this.atlas)
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, this.aw, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, data)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST)
    this.draw()
  }
  draw(animationOnly = false) {
    if (!animationOnly) this.needsFullFrame = true
    clearTimeout(this.flowTimer)
    if (this.frame) return
    this.frame = requestAnimationFrame(now => {
      this.frame = 0
      const full = this.needsFullFrame
      this.needsFullFrame = false
      const animate = this.selectionVisible && this.markedIndexCount > 0 && !this.reducedMotion.matches && !document.hidden
      this.render(false, animate ? (now % 1900)/1900 : 0, !full)
      if (animate) this.flowTimer = setTimeout(() => this.draw(true), 40)
    })
  }
  cameraAxes() {
    const ca = Math.cos(this.az), sa = Math.sin(this.az), ce = Math.cos(this.el), se = Math.sin(this.el)
    return {eye:[ca*ce,sa*ce,se],right:[-sa,ca,0],up:[-ca*se,-sa*se,ce]}
  }
  paneBounds(pane) {
    const w = this.canvas.width, count = this.panes.length
    const left = Math.floor(w*pane/count)
    return {left,width:Math.floor(w*(pane+1)/count)-left,height:this.canvas.height}
  }
  pointerPixel(event) {
    if (!event) return null
    const c = this.canvas, box = c.getBoundingClientRect()
    const x = Math.floor((event.clientX-box.left)*c.width/box.width)
    const y = c.height-1-Math.floor((event.clientY-box.top)*c.height/box.height)
    if (!(x >= 0 && x < c.width && y >= 0 && y < c.height)) return null
    const pane = Math.ceil((x+1)*this.panes.length/c.width)-1
    return {x,y,pane}
  }
  surfacePoint(face, event) {
    const pixel = this.pointerPixel(event)
    if (!pixel || !this.faces || !Number.isInteger(face) || face < 0 || face*3 >= this.faces.length) return null
    const {left,width,height} = this.paneBounds(pixel.pane)
    const {right,up} = this.cameraAxes()
    const scale = 2*this.radius/(Math.min(width,height)*this.zoom)
    // The pick buffer tests the center of this device pixel. Invert the same
    // orthographic projection and interpolate the hit on the selected triangle.
    const x = (pixel.x+.5-left-width/2)*scale + this.pan[0]*this.radius
    const y = (pixel.y+.5-height/2)*scale + this.pan[1]*this.radius
    const a = this.faces[face*3]*3, b = this.faces[face*3+1]*3, c = this.faces[face*3+2]*3
    const v = this.vertices
    let abX = 0, abY = 0, acX = 0, acY = 0, ax = 0, ay = 0
    for (let i = 0; i < 3; i++) {
      const ab = v[b+i]-v[a+i], ac = v[c+i]-v[a+i], offset = v[a+i]-this.center[i]
      abX += ab*right[i]; abY += ab*up[i]
      acX += ac*right[i]; acY += ac*up[i]
      ax += offset*right[i]; ay += offset*up[i]
    }
    const det = abX*acY-abY*acX
    if (!det) return null
    // Rasterization snaps projected edges to a subpixel grid. Keep a sample
    // on the triangle when the pixel center lies just outside its exact edge.
    let u = Math.max(0,((x-ax)*acY-(y-ay)*acX)/det)
    let w = Math.max(0,(abX*(y-ay)-abY*(x-ax))/det)
    const sum = u+w
    if (sum > 1) { u /= sum; w /= sum }
    return [0,1,2].map(i => v[a+i]+u*(v[b+i]-v[a+i])+w*(v[c+i]-v[a+i]))
  }
  setBrushCursor(point, radius, event) {
    const pixel = point && radius > 0 && this.pointerPixel(event)
    if (!pixel && !this.brushCursor) return
    this.brushCursor = pixel ? {point,radius,pane:pixel.pane} : null
    if (this.brushFrame) return
    this.brushFrame = requestAnimationFrame(() => {
      this.brushFrame = 0
      if (this.frame) return
      this.restoreBrush()
      this.paintBrush()
    })
  }
  initBrush() {
    const gl = this.gl
    this.brushProgram = this.makeProgram(`#version 300 es
      void main() {
        vec2 p = vec2(gl_VertexID == 1 ? 3. : -1., gl_VertexID == 2 ? 3. : -1.);
        gl_Position = vec4(p,0.,1.);
      }`, `#version 300 es
      precision highp float;
      uniform sampler2D background;
      uniform bool restore;
      uniform ivec2 origin;
      uniform vec3 disk;
      uniform vec2 depth;
      out vec4 frag;
      void main() {
        if (restore) {
          frag = texelFetch(background,ivec2(gl_FragCoord.xy)-origin,0);
          gl_FragDepth = 0.;
          return;
        }
        vec2 p = (gl_FragCoord.xy-disk.xy)/disk.z;
        float r2 = dot(p,p);
        if (r2 >= 1.) discard;
        float z = sqrt(1.-r2);
        // Front hemisphere in eye space, using the model's depth transform.
        gl_FragDepth = clamp(depth.x - depth.y*z,0.,1.);
        float shine = max(0.,dot(vec3(p,z),vec3(-.40,.55,.73)));
        vec3 blue = mix(vec3(.08,.39,.94),vec3(.48,.84,1.),shine);
        float coverage = clamp((1.-sqrt(r2))*disk.z+.5,0.,1.);
        frag = vec4(blue,coverage*(.28+.38*pow(1.-z,2.)));
      }`)
    this.brushUniform = {}
    for (const k of ['restore','origin','disk','depth'])
      this.brushUniform[k] = gl.getUniformLocation(this.brushProgram,k)
    this.brushVao = gl.createVertexArray()
    this.brushTexture = gl.createTexture()
    gl.activeTexture(gl.TEXTURE0)
    gl.bindTexture(gl.TEXTURE_2D,this.brushTexture)
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.NEAREST)
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.NEAREST)
  }
  restoreBrush() {
    const patch = this.brushPatch
    if (!patch) return
    this.brushPatch = null
    const gl = this.gl
    gl.bindFramebuffer(gl.FRAMEBUFFER,null)
    gl.useProgram(this.brushProgram)
    gl.bindVertexArray(this.brushVao)
    gl.activeTexture(gl.TEXTURE0)
    gl.bindTexture(gl.TEXTURE_2D,this.brushTexture)
    gl.disable(gl.DEPTH_TEST)
    gl.viewport(patch.x,patch.y,patch.width,patch.height)
    gl.uniform1i(this.brushUniform.restore,1)
    gl.uniform2i(this.brushUniform.origin,patch.x,patch.y)
    gl.drawArrays(gl.TRIANGLES,0,3)
    gl.enable(gl.DEPTH_TEST)
    gl.bindVertexArray(null)
  }
  paintBrush() {
    const cursor = this.brushCursor
    if (!cursor || !this.ranges.length || !this.selectionVisible || cursor.pane >= this.panes.length) return
    const gl = this.gl, {left,width,height} = this.paneBounds(cursor.pane)
    const {right,up,eye} = this.cameraAxes()
    const offset = cursor.point.map((v,i) => (v-this.center[i])/this.radius)
    const dot = axis => axis.reduce((n,v,i) => n+v*offset[i],0)
    const scale = Math.min(width,height)*this.zoom/2
    const x = left+width/2 + (dot(right)-this.pan[0])*scale
    const y = height/2 + (dot(up)-this.pan[1])*scale
    const radius = cursor.radius/this.radius*scale
    const x0 = Math.max(left,Math.floor(x-radius)), y0 = Math.max(0,Math.floor(y-radius))
    const w = Math.min(left+width,Math.ceil(x+radius))-x0, h = Math.min(height,Math.ceil(y+radius))-y0
    if (w <= 0 || h <= 0) return
    if (!this.brushProgram) this.initBrush()
    // Retain just the pixels under the cursor. Moving it doesn't redraw the mesh.
    gl.bindFramebuffer(gl.FRAMEBUFFER,null)
    gl.activeTexture(gl.TEXTURE0)
    gl.bindTexture(gl.TEXTURE_2D,this.brushTexture)
    if (!(w <= this.brushTextureWidth && h <= this.brushTextureHeight)) {
      this.brushTextureWidth = Math.max(w,this.brushTextureWidth || 0)
      this.brushTextureHeight = Math.max(h,this.brushTextureHeight || 0)
      gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA8,this.brushTextureWidth,this.brushTextureHeight,0,gl.RGBA,gl.UNSIGNED_BYTE,null)
    }
    gl.copyTexSubImage2D(gl.TEXTURE_2D,0,0,0,x0,y0,w,h)
    this.brushPatch = {x:x0,y:y0,width:w,height:h}
    gl.useProgram(this.brushProgram)
    gl.bindVertexArray(this.brushVao)
    gl.uniform1i(this.brushUniform.restore,0)
    gl.uniform3f(this.brushUniform.disk,x,y,radius)
    gl.uniform2f(this.brushUniform.depth,.5-.245*dot(eye),.245*cursor.radius/this.radius)
    gl.viewport(x0,y0,w,h)
    gl.depthMask(false)
    gl.depthFunc(gl.LEQUAL)
    gl.enable(gl.BLEND)
    gl.blendFuncSeparate(gl.SRC_ALPHA,gl.ONE_MINUS_SRC_ALPHA,gl.ONE,gl.ONE_MINUS_SRC_ALPHA)
    gl.drawArrays(gl.TRIANGLES,0,3)
    gl.disable(gl.BLEND)
    gl.depthMask(true)
    gl.depthFunc(gl.LESS)
    gl.bindVertexArray(null)
  }
  render(picking, flowPhase = 0, marksOnly = false) {
    const g = this.gl,
      c = this.canvas,
      ratio = Math.min(devicePixelRatio || 1, 2)
    const w = Math.max(2, Math.round(c.clientWidth * ratio)),
      h = Math.max(1, Math.round(c.clientHeight * ratio))
    if (c.width !== w || c.height !== h) {
      c.width = w
      c.height = h
      this.brushPatch = null
      marksOnly = false
    }

    if (!picking) {
      if (marksOnly) this.restoreBrush()
      else this.brushPatch = null
    }
    const showMarks = !picking && this.selectionVisible && this.markedIndexCount > 0
    if (showMarks) this.updatePickBuffer()
    g.activeTexture(g.TEXTURE2)
    g.bindTexture(g.TEXTURE_2D,showMarks ? this.pickColor : null)
    g.activeTexture(g.TEXTURE0)
    g.useProgram(this.program)
    g.bindTexture(g.TEXTURE_2D, null)
    g.bindFramebuffer(g.FRAMEBUFFER, picking ? this.pickBuffer : null)
    if (picking && (this.pw !== w || this.ph !== h)) {
      g.bindTexture(g.TEXTURE_2D, this.pickColor)
      g.texImage2D(g.TEXTURE_2D, 0, g.RGBA8, w, h, 0, g.RGBA, g.UNSIGNED_BYTE, null)
      g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MIN_FILTER, g.NEAREST)
      g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MAG_FILTER, g.NEAREST)
      g.framebufferTexture2D(g.FRAMEBUFFER, g.COLOR_ATTACHMENT0, g.TEXTURE_2D, this.pickColor, 0)
      g.bindTexture(g.TEXTURE_2D, null)
      g.bindRenderbuffer(g.RENDERBUFFER, this.pickDepth)
      g.renderbufferStorage(g.RENDERBUFFER, g.DEPTH_COMPONENT24, w, h)
      g.framebufferRenderbuffer(g.FRAMEBUFFER, g.DEPTH_ATTACHMENT, g.RENDERBUFFER, this.pickDepth)
      this.pw = w
      this.ph = h
    }
    g.clearColor(0, 0, 0, 0)
    if (!marksOnly) g.clear(g.COLOR_BUFFER_BIT | g.DEPTH_BUFFER_BIT)
    if (!this.ranges.length) return
    const {eye,right,up} = this.cameraAxes()
    g.uniform3fv(this.u.center, this.center)
    g.uniform1f(this.u.radius, this.radius)
    g.uniform2fv(this.u.pan, this.pan)
    for (const [k, v] of Object.entries({
      right,
      up,
      eye,
      light: eye.map((a, i) => 0.77 * a + 0.48 * up[i] - 0.41 * right[i]),
    }))
      g.uniform3fv(this.u[k], v)
    g.uniform1i(this.u.faceWidth, this.faceWidth)
    g.uniform1i(this.u.facePicking, !!this.picker)
    g.uniform1i(this.u.selectionVisible, this.selectionVisible)
    g.uniform1i(this.u.ownerOnly, !this.selectionVisible && this.browseOwnerOnly)
    g.uniform1i(this.u.selectByColor, this.selectionVisible && !!this.selectByColor)
    g.uniform1i(this.u.selectedRegion, this.selectionVisible ? (this.hovered ?? this.selected) : this.browseFilter)
    g.uniform1i(this.u.selectedSlot, this.selectionVisible ? this.slot : 0)
    g.uniform1i(this.u.picking, picking)
    g.uniform1f(this.u.flowPhase, flowPhase)
    g.uniform1f(this.u.pixelRatio, ratio)
    // Reuse the depth of the full scene for the indexed animation pass.
    g.depthFunc(marksOnly ? g.EQUAL : g.LESS)
    for (let pane = 0; pane < this.panes.length; pane++) {
      const {left,width} = this.paneBounds(pane)
      g.viewport(left, 0, width, h)
      g.uniform1f(this.u.paneOrigin,left)
      g.uniform1i(this.u.paneEnd,left+width)
      g.uniform1i(this.u.rawBefore, this.panes[pane] === 'raw')
      g.uniform2f(this.u.scale, this.zoom / Math.max(1, width / h), this.zoom / Math.max(1, h / width))
      g.bindTexture(g.TEXTURE_2D, this.atlas)
      g.uniform1i(this.u.atlasWidth, this.aw)
      g.uniform1i(this.u.after, this.panes[pane] === 'after')
      g.uniform1i(this.u.preselecting, this.hovered != null)
      if (marksOnly) g.drawElements(g.TRIANGLES,this.markedIndexCount,g.UNSIGNED_INT,0)
      else g.drawArrays(g.TRIANGLES, 0, this.ranges[0])
    }
    if (!picking) this.paintBrush()
  }
  updatePickBuffer() {
    const key = [this.canvas.clientWidth,this.canvas.clientHeight,devicePixelRatio,this.az,this.el,...this.pan,this.zoom,this.panes.length].join('/')
    if (this.pickKey !== key) {
      this.render(true)
      this.pickKey = key
      this.pickTile = null
    }
  }
  pick(e) {
    if (!this.ranges.length) return -1
    this.updatePickBuffer()
    const pixel = this.pointerPixel(e)
    if (!pixel) return -1
    // Nearby brush samples share one GPU readback until the view moves.
    const x = pixel.x & ~63, y = pixel.y & ~63
    let tile = this.pickTile
    if (!tile || tile.x !== x || tile.y !== y) {
      const gl = this.gl, width = Math.min(64,this.pw-x), height = Math.min(64,this.ph-y)
      this.pickBytes ??= new Uint8Array(64*64*4)
      gl.bindFramebuffer(gl.FRAMEBUFFER,this.pickBuffer)
      gl.readPixels(x,y,width,height,gl.RGBA,gl.UNSIGNED_BYTE,this.pickBytes)
      gl.bindFramebuffer(gl.FRAMEBUFFER,null)
      tile = this.pickTile = {x,y,width}
    }
    const i = ((pixel.y-y)*tile.width+pixel.x-x)*4, p = this.pickBytes
    return p[i]+(p[i+1]<<8)+(p[i+2]<<16)+p[i+3]*16777216-1
  }
}
