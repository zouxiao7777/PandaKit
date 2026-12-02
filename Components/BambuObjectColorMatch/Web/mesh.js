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
    this.program = gl.createProgram()
    for (const [type, source] of [
      [
        gl.VERTEX_SHADER,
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
      ],
      [
        gl.FRAGMENT_SHADER,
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
      }`,
      ],
    ]) {
      const s = gl.createShader(type)
      gl.shaderSource(s, source)
      gl.compileShader(s)
      if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(s))
      gl.attachShader(this.program, s)
    }
    gl.linkProgram(this.program)
    if (!gl.getProgramParameter(this.program, gl.LINK_STATUS))
      throw Error(gl.getProgramInfoLog(this.program))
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
    canvas.onpointerdown = (e) => {
      drag = {
        x: e.clientX,
        y: e.clientY,
        x0: e.clientX,
        y0: e.clientY,
        button: e.button,
        moved: false,
        pan: e.shiftKey || e.button !== 0,
      }
      canvas.setPointerCapture(e.pointerId)
    }
    canvas.onpointermove = (e) => {
      this.pointer = {clientX:e.clientX, clientY:e.clientY}
      if (!drag) { this.queueHover(); return }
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
        this.az -= dx * 0.009
        this.el = Math.max(-1.55, Math.min(1.55, this.el + dy * 0.009))
      }
      this.draw()
    }
    canvas.onpointerup = (e) => {
      if (drag && drag.button === e.button && !drag.moved &&
          Math.hypot(e.clientX - drag.x0, e.clientY - drag.y0) <= 4 && this.ranges.length) {
        if (picker && !picker.enabled()) {
          if (e.button === 0) picker.browsePick?.(this.pick(e), e)
        } else if (picker ? e.button === 0 || e.button === 2 : !drag.pan) {
          onPick(this.pick(e), e)
        }
      }
      if (drag?.moved) this.queueHover()
      drag = null
    }
    canvas.onpointercancel = () => { drag = null; this.clearHover() }
    canvas.onpointerleave = () => this.clearHover()
    canvas.oncontextmenu = (e) => e.preventDefault()
    let pinchScale = null
    bindPreviewScroll(canvas, (event, pan, dx, dy) => {
      if (pinchScale !== null) return
      this.pointer = {clientX: event.clientX, clientY: event.clientY}
      if (picker?.adjustWheel?.(event, dx, dy)) return
      if (!pan) {
        this.changeZoom(Math.exp(-Math.max(-100, Math.min(100, dy)) * 0.008), event)
        return
      }
      this.panByPixels(-dx, -dy)
      this.queueHover()
      this.draw()
    })
    canvas.addEventListener('gesturestart', (e) => {
      e.preventDefault()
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
  setSelectionVisible(visible) {
    if (this.selectionVisible === visible) return
    this.selectionVisible = visible
    this.draw()
  }
  setBrowseFilter(row = -1, ownerOnly = false) {
    if (row === this.browseFilter && ownerOnly === this.browseOwnerOnly) return
    this.browseFilter = row
    this.browseOwnerOnly = ownerOnly
    this.draw()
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
    this.az = this.initialAz ?? -1.4
    this.el = 0.14
    this.pan = [0, 0]
    this.zoom = 1.22
    this.draw()
  }
  clear() {
    this.slot = 0
    this.ranges = []
    this.markedIndexCount = 0
    this.selected = -1
    this.browseFilter = -1
    this.browseOwnerOnly = false
    this.draw()
  }
  geometry(vertices, faces, labels, bounds, raw = null, keepCamera = false, base = labels, groups = [], targets = labels) {
    this.pickKey = null
    const v = new Float32Array(vertices),
      f = faces instanceof Uint32Array ? faces : new Uint32Array(faces),
      ids = ArrayBuffer.isView(labels) ? labels : raw ? new Uint8Array(labels) : new Uint32Array(labels)
    if (f.length !== ids.length * 3) throw Error('Face count mismatch')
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
  render(picking, flowPhase = 0, marksOnly = false) {
    const g = this.gl,
      c = this.canvas,
      ratio = Math.min(devicePixelRatio || 1, 2)
    const w = Math.max(2, Math.round(c.clientWidth * ratio)),
      h = Math.max(1, Math.round(c.clientHeight * ratio))
    if (c.width !== w || c.height !== h) {
      c.width = w
      c.height = h
      marksOnly = false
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
    const ca = Math.cos(this.az),
      sa = Math.sin(this.az),
      ce = Math.cos(this.el),
      se = Math.sin(this.el)
    const eye = [ca * ce, sa * ce, se],
      right = [-sa, ca, 0],
      up = [-ca * se, -sa * se, ce]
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
      const left = Math.floor(w * pane / this.panes.length)
      const width = Math.floor(w * (pane + 1) / this.panes.length) - left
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
  }
  updatePickBuffer() {
    const key = [this.canvas.clientWidth,this.canvas.clientHeight,devicePixelRatio,this.az,this.el,...this.pan,this.zoom,this.panes.length].join('/')
    if (this.pickKey !== key) {
      this.render(true)
      this.pickKey = key
    }
  }
  pick(e) {
    this.updatePickBuffer()
    this.gl.bindFramebuffer(this.gl.FRAMEBUFFER,this.pickBuffer)
    const g = this.gl,
      c = this.canvas,
      b = c.getBoundingClientRect(),
      p = new Uint8Array(4)
    g.readPixels(
      Math.max(0, Math.min(c.width - 1, Math.floor(((e.clientX - b.left) * c.width) / b.width))),
      Math.max(0, Math.min(c.height - 1, c.height - 1 - Math.floor(((e.clientY - b.top) * c.height) / b.height))),
      1,
      1,
      g.RGBA,
      g.UNSIGNED_BYTE,
      p,
    )
    g.bindFramebuffer(g.FRAMEBUFFER, null)
    return (p[0] + (p[1] << 8) + (p[2] << 16) + p[3] * 16777216) - 1
  }
}
