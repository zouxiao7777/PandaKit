// Competing strokes spread along shared mesh edges. Only a visible ray hit can
// seed a stroke, so a narrow opening can be marked without painting its far wall.
class GuideMarks {
  constructor() {
    this.faces = new Map()
    this.undoStack = []
    this.redoStack = []
    this.stroke = null
    this.preview = new Uint32Array()
    this.pending = false
  }
  begin(label) { this.stroke = {label, before:new Map()} }
  paint(face) {
    const stroke = this.stroke
    if (!stroke || stroke.before.has(face) || this.faces.get(face) === stroke.label) return false
    stroke.before.set(face,this.faces.get(face))
    this.faces.set(face,stroke.label)
    return true
  }
  restore(stroke) {
    for (const [face,label] of stroke.before) {
      if (label) this.faces.set(face,label)
      else this.faces.delete(face)
    }
  }
  end(cancelled) {
    const stroke = this.stroke
    this.stroke = null
    if (!stroke?.before.size) return
    if (cancelled) this.restore(stroke)
    else { this.undoStack.push(stroke); this.redoStack.length = 0 }
  }
  undo() {
    const stroke = this.undoStack.pop()
    if (stroke) { this.restore(stroke); this.redoStack.push(stroke) }
  }
  redo() {
    const stroke = this.redoStack.pop()
    if (!stroke) return
    for (const face of stroke.before.keys()) this.faces.set(face,stroke.label)
    this.undoStack.push(stroke)
  }
}

// Yield between batches so a new stroke, slider adjustment, or model change
// can supersede a preview without blocking the viewport.
function* guidedFaces(selection, marks, reach) {
  if (!reach || !marks.size || ![...marks.values()].includes(1)) return new Uint32Array()
  const geometry = selection.geometry
  const v = ArrayBuffer.isView(geometry.v) ? geometry.v : new Float32Array(geometry.v)
  const f = ArrayBuffer.isView(geometry.f) ? geometry.f : new Uint32Array(geometry.f)
  const patches = new Map(), rgb = selection.rgb
  const best = new Map(), heap = []
  const precedes = (a,b) => a.cost < b.cost || (a.cost === b.cost && a.label > b.label)
  function push(item) {
    let i = heap.length
    heap.push(item)
    while (i > 0) {
      const parent = (i-1) >> 1
      if (!precedes(item,heap[parent])) break
      heap[i] = heap[parent]; i = parent
    }
    heap[i] = item
  }
  function pop() {
    const root = heap[0], last = heap.pop()
    if (!heap.length) return root
    let i = 0
    while (2*i+1 < heap.length) {
      let child = 2*i+1
      if (child+1 < heap.length && precedes(heap[child+1],heap[child])) child++
      if (!precedes(heap[child],last)) break
      heap[i] = heap[child]; i = child
    }
    heap[i] = last
    return root
  }
  function offer(face,cost,label) {
    const item = {face,cost,label}, old = best.get(face)
    if (cost > reach || (old && !precedes(item,old))) return
    best.set(face,item)
    push(item)
  }
  for (const [face,label] of marks) if (selection.selectable(face)) offer(face,0,label)
  // Cache only the patch reached by these strokes, even on multi-million-face meshes.
  function patch(face) {
    let data = patches.get(face)
    if (data) return data
    const a = 3*f[face*3], b = 3*f[face*3+1], c = 3*f[face*3+2]
    const ux = v[b]-v[a], uy = v[b+1]-v[a+1], uz = v[b+2]-v[a+2]
    const vx = v[c]-v[a], vy = v[c+1]-v[a+1], vz = v[c+2]-v[a+2]
    const nx = uy*vz-uz*vy, ny = uz*vx-ux*vz, nz = ux*vy-uy*vx
    const norm = Math.hypot(nx,ny,nz)
    data = [(v[a]+v[b]+v[c])/3,(v[a+1]+v[b+1]+v[c+1])/3,(v[a+2]+v[b+2]+v[c+2])/3,
      nx/norm,ny/norm,nz/norm]
    patches.set(face,data)
    return data
  }
  let steps = 0
  while (heap.length) {
    if (++steps % 1024 === 0) yield
    const item = pop()
    if (best.get(item.face) !== item) continue
    const a = item.face*3
    const from = patch(item.face)
    function visit(face) {
      if (marks.has(face) || !selection.selectable(face)) return
      const b = face*3
      const to = patch(face)
      const length = Math.hypot(from[0]-to[0],from[1]-to[1],from[2]-to[2])
      const dot = from[3]*to[3] + from[4]*to[4] + from[5]*to[5]
      const crease = Number.isFinite(dot) ? Math.max(0,1-dot) : 0
      const contrast = Math.sqrt(colorDistanceSquared(rgb,a,b))/64
      const cost = item.cost + Math.max(length,reach*1e-8) * (1 + 12*crease + 6*contrast)
      offer(face,cost,item.label)
    }
    for (let edge = a; edge < a+3; edge++) {
      const face = selection.neighbors[edge]
      if (face >= 0) visit(face)
      else for (const peer of selection.splitNeighbors.get(edge) || []) visit(peer)
    }
  }
  const result = []
  for (const item of best.values()) if (item.label === 1) result.push(item.face)
  return Uint32Array.from(result)
}
