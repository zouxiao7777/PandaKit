// A stroke records only the faces it changed. Undoing a subtraction restores
// the exact overlap, including faces selected before an edit started.
class RegionDraft {
  constructor(count, initial, target = -1) {
    this.initial = initial
    this.covered = initial ? initial.slice() : new Uint8Array(count)
    this.changedFaces = 0
    this.target = target
    this.parts = []
    this.redoParts = []
    this.size = this.covered.reduce((sum, value) => sum + value, 0)
    this.anchor = -1
    this.revision = 0
    this.stroke = null
  }
  add(seed, candidate, mode = 'add', sampledHex = null) {
    this.endStroke()
    if (!candidate?.faces.length) return
    const picked = candidate.faces
    const added = mode === 'subtract' ? new Uint32Array() : picked.filter(face => !this.covered[face])
    const removed = mode === 'subtract' || mode === 'toggle' ? picked.filter(face => this.covered[face]) : new Uint32Array()
    if (!added.length && !removed.length) return
    const part = {added, removed, sampledHex, before:this.anchor, after:this.anchor}
    if (this.anchor < 0) part.after = seed
    this.apply(part, true)
    if (this.anchor >= 0 && !this.covered[this.anchor]) {
      this.anchor = this.covered.indexOf(1)
      part.after = this.anchor
    }
    this.parts.push(part)
    this.redoParts.length = 0
  }
  beginStroke(operation = 'add') {
    this.endStroke()
    this.stroke = {operation, seen:new Set(), added:[], removed:[], before:this.anchor}
  }
  extendStroke(faces, seed = faces[0]) {
    const stroke = this.stroke
    if (!stroke) return false
    const previous = stroke.added.length + stroke.removed.length
    for (const face of faces) {
      if (!Number.isInteger(face) || face < 0 || face >= this.covered.length || stroke.seen.has(face)) continue
      stroke.seen.add(face)
      const selected = this.covered[face] === 1
      const select = stroke.operation === 'toggle' ? !selected : stroke.operation !== 'subtract'
      if (select === selected) continue
      this.setFace(face,select)
      const changes = select ? stroke.added : stroke.removed
      changes.push(face)
    }
    if (stroke.added.length + stroke.removed.length === previous) return false
    if (this.anchor < 0 && this.covered[seed]) this.anchor = seed
    if (!this.covered[this.anchor]) this.anchor = this.size ? this.covered.indexOf(1) : -1
    this.revision++
    return true
  }
  endStroke() {
    const stroke = this.stroke
    this.stroke = null
    if (!stroke || (!stroke.added.length && !stroke.removed.length)) return false
    this.parts.push({added:Uint32Array.from(stroke.added), removed:Uint32Array.from(stroke.removed),
      before:stroke.before, after:this.anchor})
    this.redoParts.length = 0
    return true
  }
  cancelStroke() {
    const stroke = this.stroke
    this.stroke = null
    if (!stroke || (!stroke.added.length && !stroke.removed.length)) return false
    this.apply(stroke,false)
    return true
  }
  setFace(face,selected) {
    this.covered[face] = Number(selected)
    this.changedFaces += Boolean(this.initial?.[face]) === selected ? -1 : 1
    this.size += selected ? 1 : -1
  }
  apply(part, forward) {
    const added = forward ? part.added : part.removed
    const removed = forward ? part.removed : part.added
    for (const face of removed) this.setFace(face,false)
    for (const face of added) this.setFace(face,true)
    this.anchor = forward ? part.after : part.before
    this.revision++
  }
  reset() {
    this.endStroke()
    if (!this.changedFaces) return
    const added = [], removed = []
    for (let i = 0; i < this.covered.length; i++) {
      if (this.covered[i] && !this.initial?.[i]) removed.push(i)
      else if (!this.covered[i] && this.initial?.[i]) added.push(i)
    }
    const part = {added:Uint32Array.from(added), removed:Uint32Array.from(removed), before:this.anchor, after:-1}
    this.apply(part,true)
    this.parts.push(part)
    this.redoParts.length = 0
  }
  undo() {
    this.endStroke()
    const part = this.parts.pop()
    if (part) { this.apply(part,false); this.redoParts.push(part) }
  }
  redo() {
    this.endStroke()
    const part = this.redoParts.pop()
    if (part) { this.apply(part,true); this.parts.push(part) }
  }
  faces() {
    const faces = new Uint32Array(this.size)
    let n = 0
    for (let i = 0; i < this.covered.length; i++) if (this.covered[i]) faces[n++] = i
    return faces
  }
}
// Target colors belong to the simplification result. Matching rows may be
// added, deleted or merged without changing this per-face index.
function targetColors(base, groups, savedRGB) {
  if (savedRGB && savedRGB.length !== base.length * 3) throw Error('Invalid target face colors')
  const ids = new Uint32Array(base.length), colors = [], byRGB = new Map()
  const values = groups.map(row => parseInt(row.hex.slice(1),16))
  const index = rgb => {
    if (!byRGB.has(rgb)) {
      byRGB.set(rgb,colors.length)
      colors.push({hex:'#' + rgb.toString(16).padStart(6,'0').toUpperCase(), faces:0})
    }
    return byRGB.get(rgb)
  }
  // Keep the source list's display order where those colors still exist.
  const present = new Set()
  for (let face = 0; face < base.length; face++) {
    const k = face * 3
    ids[face] = savedRGB ? savedRGB[k] << 16 | savedRGB[k+1] << 8 | savedRGB[k+2] : values[base[face]]
    present.add(ids[face])
  }
  for (const rgb of values) if (present.has(rgb)) index(rgb)
  for (let face = 0; face < ids.length; face++) {
    ids[face] = index(ids[face])
    colors[ids[face]].faces++
  }
  return {ids, colors}
}
function faceNormals(geometry) {
  if (geometry.faceNormals) return geometry.faceNormals
  const vertices = ArrayBuffer.isView(geometry.v) ? geometry.v : new Float32Array(geometry.v)
  const faces = ArrayBuffer.isView(geometry.f) ? geometry.f : new Uint32Array(geometry.f)
  const normals = new Float32Array(faces.length)
  for (let i = 0; i < faces.length; i += 3) {
    const a = faces[i] * 3, b = faces[i+1] * 3, c = faces[i+2] * 3
    const ux = vertices[b] - vertices[a], uy = vertices[b+1] - vertices[a+1], uz = vertices[b+2] - vertices[a+2]
    const vx = vertices[c] - vertices[a], vy = vertices[c+1] - vertices[a+1], vz = vertices[c+2] - vertices[a+2]
    const x = uy*vz - uz*vy, y = uz*vx - ux*vz, z = ux*vy - uy*vx
    const length = Math.sqrt(x*x + y*y + z*z)
    // NaN marks a zero-area face, which has no measurable fold angle.
    normals[i] = x / length
    normals[i+1] = y / length
    normals[i+2] = z / length
  }
  geometry.faceNormals = normals
  return normals
}
function colorDistanceSquared(rgb, a, b) {
  return weightedDistanceSquared(rgb[a]-rgb[b],rgb[a+1]-rgb[b+1],rgb[a+2]-rgb[b+2])
}
function weightedDistanceSquared(r,g,b) {
  return .30*r*r + .59*g*g + .11*b*b
}
function segmentDistanceSquared(px, py, pz, ux, uy, uz) {
  // The segment starts at the origin and ends at u. Repeated vertices are valid.
  const length = ux*ux + uy*uy + uz*uz
  const t = length ? Math.max(0,Math.min(1,(px*ux + py*uy + pz*uz) / length)) : 0
  return (px-t*ux)**2 + (py-t*uy)**2 + (pz-t*uz)**2
}
function sphereTouchesTriangle(v, a, b, c, x, y, z, radiusSquared) {
  const px = x-v[a], py = y-v[a+1], pz = z-v[a+2]
  const ux = v[b]-v[a], uy = v[b+1]-v[a+1], uz = v[b+2]-v[a+2]
  const vx = v[c]-v[a], vy = v[c+1]-v[a+1], vz = v[c+2]-v[a+2]
  const nx = uy*vz-uz*vy, ny = uz*vx-ux*vz, nz = ux*vy-uy*vx
  const normalSquared = nx*nx + ny*ny + nz*nz
  if (normalSquared) {
    const plane = px*nx + py*ny + pz*nz
    if (plane*plane > radiusSquared*normalSquared) return false
    // Projected barycentric numerators. The normal component of p drops out.
    const s = (py*vz-pz*vy)*nx + (pz*vx-px*vz)*ny + (px*vy-py*vx)*nz
    const t = (uy*pz-uz*py)*nx + (uz*px-ux*pz)*ny + (ux*py-uy*px)*nz
    if (s >= 0 && t >= 0 && s+t <= normalSquared) return true
  }
  return segmentDistanceSquared(px,py,pz,ux,uy,uz) <= radiusSquared ||
    segmentDistanceSquared(px,py,pz,vx,vy,vz) <= radiusSquared ||
    segmentDistanceSquared(px-ux,py-uy,pz-uz,vx-ux,vy-uy,vz-uz) <= radiusSquared
}
// Signed area swept by a triangle edge inside a disk. Inside the circle an
// interval contributes a triangle; outside it contributes a circular sector.
function diskEdgeArea(ax, ay, bx, by, r2) {
  const dx = bx-ax, dy = by-ay, length2 = dx*dx + dy*dy
  if (!length2) return 0
  const dot = ax*dx + ay*dy, cross = ax*by - ay*bx
  const discriminant = r2*length2 - cross*cross
  const angle = (x,y,u,v) => Math.atan2(x*v-y*u,x*u+y*v)
  if (discriminant <= 0) return r2*angle(ax,ay,bx,by)/2
  const root = Math.sqrt(discriminant)
  const t0 = Math.max(0,Math.min(1,(-dot-root)/length2))
  const t1 = Math.max(0,Math.min(1,(-dot+root)/length2))
  const x0 = ax+t0*dx, y0 = ay+t0*dy, x1 = ax+t1*dx, y1 = ay+t1*dy
  return (r2*(angle(ax,ay,x0,y0) + angle(x1,y1,bx,by)) + (t1-t0)*cross)/2
}
// Raw model geometry is shared between simplifications. Build the hierarchy once,
// on the first brush query, and look up each face's current lock at query time.
const brushLeafSize = 16
class BrushGeometry {
  constructor(geometry) {
    this.v = ArrayBuffer.isView(geometry.v) ? geometry.v : new Float32Array(geometry.v)
    this.f = ArrayBuffer.isView(geometry.f) ? geometry.f : new Uint32Array(geometry.f)
    const low = [Infinity,Infinity,Infinity], high = [-Infinity,-Infinity,-Infinity]
    const v = this.v
    for (let i = 0; i < v.length; i += 3) {
      for (let axis = 0; axis < 3; axis++) {
        low[axis] = Math.min(low[axis],v[i+axis])
        high[axis] = Math.max(high[axis],v[i+axis])
      }
    }
    const center = low.map((min,axis) => (min+high[axis])/2)
    let maxSquared = 0
    for (let i = 0; i < v.length; i += 3)
      maxSquared = Math.max(maxSquared,(v[i]-center[0])**2 + (v[i+1]-center[1])**2 + (v[i+2]-center[2])**2)
    this.radius = Math.sqrt(maxSquared)
    this.low = low
    this.high = high
  }
  buildIndex() {
    const {v,f,low,high} = this
    const count = f.length/3
    const order = new Uint32Array(count)
    for (let i = 0; i < count; i++) order[i] = i
    if (count > brushLeafSize) {
      // Morton order groups nearby triangle centers without duplicating large
      // triangles across cells. The bounds below include the entire triangle.
      const spread = new Uint32Array(1024), keys = new Uint32Array(count)
      for (let i = 1; i < spread.length; i++) spread[i] = (spread[i >> 1] << 3) | (i & 1)
      const scale = low.map((min,axis) => high[axis] > min ? 1023/(high[axis]-min) : 0)
      for (let face = 0; face < count; face++) {
        const a = f[face*3]*3, b = f[face*3+1]*3, c = f[face*3+2]*3
        for (let axis = 0; axis < 3; axis++) {
          const center = (v[a+axis]+v[b+axis]+v[c+axis])/3
          keys[face] |= spread[Math.min(1023,Math.max(0,Math.floor((center-low[axis])*scale[axis])))] << axis
        }
      }
      order.sort((a,b) => keys[a]-keys[b])
    }
    const leaves = Math.ceil(count/brushLeafSize)
    const boxes = new Float64Array(leaves*2*6)
    for (let leaf = 0; leaf < leaves; leaf++) {
      const box = (leaves+leaf)*6
      boxes.fill(Infinity,box,box+3)
      boxes.fill(-Infinity,box+3,box+6)
      const end = Math.min(count,(leaf+1)*brushLeafSize)
      for (let i = leaf*brushLeafSize; i < end; i++) {
        const face = order[i]*3
        for (let corner = face; corner < face+3; corner++) {
          const vertex = f[corner]*3
          for (let axis = 0; axis < 3; axis++) {
            const value = v[vertex+axis]
            boxes[box+axis] = Math.min(boxes[box+axis],value)
            boxes[box+axis+3] = Math.max(boxes[box+axis+3],value)
          }
        }
      }
    }
    for (let node = leaves-1; node > 0; node--) {
      const box = node*6, left = 2*box, right = left+6
      for (let axis = 0; axis < 3; axis++) {
        boxes[box+axis] = Math.min(boxes[left+axis],boxes[right+axis])
        boxes[box+axis+3] = Math.max(boxes[left+axis+3],boxes[right+axis+3])
      }
    }
    this.index = {order,leaves,boxes}
  }
  // Intersect the sphere with this face's plane, then clip its triangle to the
  // resulting disk. A large face grazing the brush must not count at full area.
  coveredArea(face, center, radius) {
    const {v,f} = this
    const a = 3*f[face*3], b = 3*f[face*3+1], c = 3*f[face*3+2]
    const ux = v[b]-v[a], uy = v[b+1]-v[a+1], uz = v[b+2]-v[a+2]
    const vx = v[c]-v[a], vy = v[c+1]-v[a+1], vz = v[c+2]-v[a+2]
    const nx = uy*vz-uz*vy, ny = uz*vx-ux*vz, nz = ux*vy-uy*vx
    const twiceArea = Math.sqrt(nx*nx+ny*ny+nz*nz)
    if (!twiceArea) return 0
    const px = v[a]-center[0], py = v[a+1]-center[1], pz = v[a+2]-center[2], r2 = radius*radius
    if (px*px+py*py+pz*pz <= r2 && (px+ux)**2+(py+uy)**2+(pz+uz)**2 <= r2 &&
        (px+vx)**2+(py+vy)**2+(pz+vz)**2 <= r2) return twiceArea/2
    const depth = (px*nx+py*ny+pz*nz)/twiceArea, disk2 = r2-depth*depth
    if (disk2 <= 0) return 0
    // Local coordinates with AB horizontal and the disk center at the origin.
    const ab = Math.sqrt(ux*ux+uy*uy+uz*uz)
    const ax = (px*ux+py*uy+pz*uz)/ab
    const ay = (px*(ny*uz-nz*uy) + py*(nz*ux-nx*uz) + pz*(nx*uy-ny*ux))/(ab*twiceArea)
    const bx = ax+ab, cx = ax+(vx*ux+vy*uy+vz*uz)/ab, cy = ay+twiceArea/ab
    const area = diskEdgeArea(ax,ay,bx,ay,disk2) + diskEdgeArea(bx,ay,cx,cy,disk2) + diskEdgeArea(cx,cy,ax,ay,disk2)
    return Math.max(0,Math.min(area,twiceArea/2))
  }
  containsFace(face, center, r2) {
    for (let i = face*3; i < face*3+3; i++) {
      const k = this.f[i]*3, v = this.v
      if ((v[k]-center[0])**2+(v[k+1]-center[1])**2+(v[k+2]-center[2])**2 > r2) return false
    }
    return true
  }
  touches(face, center, r2) {
    const k = face*3, f = this.f
    return sphereTouchesTriangle(this.v,3*f[k],3*f[k+1],3*f[k+2],center[0],center[1],center[2],r2)
  }
  faces(center, radius, selectable) {
    if (!this.f.length || !center || !Number.isFinite(radius) || radius < 0) return []
    const [x,y,z] = center
    if (!Number.isFinite(x) || !Number.isFinite(y) || !Number.isFinite(z)) return []
    if (!this.index) this.buildIndex()
    const {order,leaves,boxes} = this.index
    const hits = [], r2 = radius*radius
    const visit = node => {
      const box = node*6
      const dx = Math.max(0,boxes[box]-x,x-boxes[box+3])
      const dy = Math.max(0,boxes[box+1]-y,y-boxes[box+4])
      const dz = Math.max(0,boxes[box+2]-z,z-boxes[box+5])
      if (dx*dx + dy*dy + dz*dz > r2) return
      if (node < leaves) {
        visit(node*2)
        visit(node*2+1)
        return
      }
      const start = (node-leaves)*brushLeafSize, end = Math.min(order.length,start+brushLeafSize)
      for (let i = start; i < end; i++) {
        const face = order[i]
        if ((!selectable || selectable(face)) && this.touches(face,center,r2))
          hits.push(face)
      }
    }
    visit(1)
    return hits
  }
}
// Keep face order identical to Blender and the 3MF triangle stream.
class LocalSelection {
  constructor(labels, neighbors, areas, groups, base, rgb, splitNeighbors = [], modelObjects = [], savedTarget = null, geometry = null) {
    this.owner = Uint32Array.from(labels)
    // Older projects retained only the parent of each local object.
    this.base = base || Uint32Array.from(labels, id => groups[id].parent ?? id)
    this.neighbors = neighbors
    this.splitNeighbors = new Map()
    for (let i = 0; i < splitNeighbors.length; i += 2) {
      const edge = splitNeighbors[i]
      if (!this.splitNeighbors.has(edge)) this.splitNeighbors.set(edge, [])
      this.splitNeighbors.get(edge).push(splitNeighbors[i + 1])
    }
    this.areas = areas
    if (neighbors.length !== labels.length * 3 || rgb.length !== neighbors.length || areas.length !== labels.length)
      throw Error('Incomplete face selection data')
    this.initialOwner = this.owner.slice()
    this.initialBase = this.base.slice()
    this.originalTarget = targetColors(this.base,groups,savedTarget)
    this.groups = groups
    this.refreshTarget()
    this.rgb = rgb
    this.geometry = geometry
    this.modelObjects = modelObjects
    this.modelsById = new Map(modelObjects.map(obj => [obj.id, obj]))
    // A local color can cover a model assignment. Its removal must uncover
    // that assignment, while base always retains the original global color.
    this.underlay = this.base.slice()
    this.initialModels = []
    groups.forEach((g, row) => {
      if (!g.modelObject) return
      const obj = this.modelsById.get(g.modelObject)
      if (!obj) throw Error('Unknown saved model object')
      const hidden = g.underLocal ? atob(g.underLocal) : ''
      this.initialModels.push({obj, row, hidden})
    })
    this.restoreUnderlay()
    this.initialCount = groups.length
    this.edits = []
    this.queue = new Uint32Array(labels.length)
    this.visited = new Uint32Array(labels.length)
    this.generation = 0
    this.regionCounts = new WeakMap()
  }
  brushRadius(permille) {
    if (!this.geometry || !Number.isFinite(permille) || permille <= 0) return 0
    const brush = this.geometry.brush ??= new BrushGeometry(this.geometry)
    return brush.radius*permille/1000
  }
  brushFaces(center, radius) {
    if (!this.geometry) return []
    const brush = this.geometry.brush ??= new BrushGeometry(this.geometry)
    return brush.faces(center,radius,face => this.selectable(face))
  }
  probeGaps(center, radius, percent, pane, materialColors) {
    if (!this.geometry || !(radius > 0 && percent > 0)) return []
    const brush = this.geometry.brush ??= new BrushGeometry(this.geometry)
    const hits = brush.faces(center,radius)
    if (hits.length < 2) return []
    // Include protected faces in the footprint and in color connectivity. A lock
    // must neither inflate a seam's percentage nor split the surrounding color.
    this.last = null
    const pending = ++this.generation, seen = ++this.generation
    const {visited,queue} = this
    for (const face of hits) visited[face] = pending
    // In the raw view, allow small texture steps but bound the total drift
    // from the seed so a smooth ramp cannot join a pale cheek to a red lip.
    const colorKey = pane === 'after' ? face => materialColors[this.owner[face]] ?? '#AEB2AE' :
      pane === 'reduced' ? face => this.target.ids[face] : () => 0
    const raw = pane === 'raw'
    const pieces = []
    let end = 0, total = 0, largest = null
    for (const seed of hits) {
      if (visited[seed] !== pending) continue
      const start = end
      let area = 0, red = 0, green = 0, blue = 0
      const key = colorKey(seed)
      visited[seed] = seen
      queue[end++] = seed
      const visit = (next,from) => {
        if (visited[next] !== pending || colorKey(next) !== key) return
        if (raw && (colorDistanceSquared(this.rgb,from*3,next*3) > 16**2 ||
            colorDistanceSquared(this.rgb,seed*3,next*3) > 40**2)) return
        visited[next] = seen
        queue[end++] = next
      }
      let kept = start
      for (let i = start; i < end; i++) {
        const face = queue[i]
        const weight = brush.coveredArea(face,center,radius)
        if (weight <= 0) continue
        queue[kept++] = face
        area += weight
        if (raw) {
          red += this.rgb[face*3]*weight
          green += this.rgb[face*3+1]*weight
          blue += this.rgb[face*3+2]*weight
        }
        for (let edge = face*3; edge < face*3+3; edge++) {
          const next = this.neighbors[edge]
          if (next >= 0) visit(next,face)
          else {
            const peers = this.splitNeighbors.get(edge)
            if (peers) for (const peer of peers) visit(peer,face)
          }
        }
      }
      end = kept
      if (!area) continue
      total += area
      const piece = {start,end,area,key,red:red/area,green:green/area,blue:blue/area}
      pieces.push(piece)
      if (!largest || area > largest.area) largest = piece
    }
    if (pieces.length < 2) return []
    const backgroundDistance = piece => .30*(piece.red-largest.red)**2 +
      .59*(piece.green-largest.green)**2 + .11*(piece.blue-largest.blue)**2
    if (pieces.every(piece => piece.key === largest.key && (!raw || backgroundDistance(piece) <= 16**2))) return []
    const limit = total*percent/100, result = []
    for (const piece of pieces) {
      if (!(piece.area > 0 && piece.area < limit)) continue
      const faces = queue.subarray(piece.start,piece.end)
      // Ignore a larger patch when only its outer lip grazes the brush. Small
      // enclosed islands remain selectable anywhere in the footprint.
      const background = piece.key === largest.key &&
        (!raw || backgroundDistance(piece) <= 30**2)
      if ((background || !faces.some(face => brush.touches(face,center,(radius*.65)**2))) &&
          !faces.every(face => brush.containsFace(face,center,radius*radius))) continue
      for (const face of faces) if (this.selectable(face)) result.push(face)
    }
    return result
  }
  setExclusions(rows, colors, targets, materials) {
    this.excludedRows = rows.size ? rows : null
    this.excludedRGB = colors.size ? colors : null
    this.excludedTargets = targets?.size ? targets : null
    this.excludedMaterialOwners = materials?.size ? materials : null
    this.last = null
  }
  selectable(face) {
    const owner = this.owner[face]
    if (this.groups[owner].locked || this.excludedRows?.has(owner) || this.excludedRows?.has(this.base[face])) return false
    if (this.excludedTargets?.has(this.target.ids[face]) || this.excludedMaterialOwners?.has(owner)) return false
    if (!this.excludedRGB) return true
    const k = face * 3
    return !this.excludedRGB.has((this.rgb[k] << 16) | (this.rgb[k+1] << 8) | this.rgb[k+2])
  }
  countRegions(draft) {
    if (!draft || draft.size < 2) return draft?.size || 0
    const cached = this.regionCounts.get(draft)
    if (cached?.revision === draft.revision) return cached.count
    // Reuse the flood-fill scratch space. A previous candidate's visited marks
    // cannot be used to look it up after this traversal.
    this.last = null
    const mark = ++this.generation, covered = draft.covered
    let count = 0, read = 0, size = 0
    const enqueue = face => {
      if (covered[face] && this.visited[face] !== mark) {
        this.visited[face] = mark
        this.queue[size++] = face
      }
    }
    for (let seed = 0; seed < covered.length && size < draft.size; seed++) {
      if (!covered[seed] || this.visited[seed] === mark) continue
      count++
      enqueue(seed)
      while (read < size) {
        const start = this.queue[read++]*3
        for (let edge = start; edge < start+3; edge++) {
          const neighbor = this.neighbors[edge]
          if (neighbor >= 0) enqueue(neighbor)
          else {
            const peers = this.splitNeighbors.get(edge)
            if (peers) for (const peer of peers) enqueue(peer)
          }
        }
      }
    }
    this.regionCounts.set(draft,{revision:draft.revision,count})
    return count
  }
  refreshTarget() {
    this.last = null
    this.regionColors = null
    if (!this.groups.some(group => group.sourceColor)) {
      this.target = this.originalTarget
      return
    }
    const original = this.originalTarget
    const colors = [], byHex = new Map()
    const index = hex => {
      if (!byHex.has(hex)) {
        byHex.set(hex,colors.length)
        colors.push({hex,faces:0})
      }
      return byHex.get(hex)
    }
    const overrides = this.groups.map(group => group.sourceColor ? index(group.hex) : -1)
    const fallback = original.colors.map(color => index(color.hex))
    const ids = new Uint32Array(this.owner.length)
    for (let face = 0; face < ids.length; face++) {
      const owner = overrides[this.owner[face]], base = overrides[this.base[face]]
      const id = owner >= 0 ? owner : base >= 0 ? base : fallback[original.ids[face]]
      ids[face] = id
      colors[id].faces++
    }
    this.target = {ids,colors}
  }
  restoreUnderlay() {
    this.underlay.set(this.initialBase)
    for (const {obj, row, hidden} of this.initialModels) {
      for (let i = 0; i < obj.count; i++) {
        const face = obj.start + i
        if (this.initialOwner[face] === row || (hidden.charCodeAt(i >> 3) & (1 << (i & 7))))
          this.underlay[face] = row
      }
    }
  }
  objectAt(face) {
    if (!Number.isInteger(face) || face < 0 || face >= this.owner.length) return null
    let lo = 0, hi = this.modelObjects.length
    while (lo < hi) {
      const mid = Math.floor((lo + hi) / 2), obj = this.modelObjects[mid]
      if (face < obj.start) hi = mid
      else if (face >= obj.start + obj.count) lo = mid + 1
      else return obj
    }
    return null
  }
  facesForObject(id) {
    const obj = this.modelsById.get(id)
    return obj ? Uint32Array.from({length:obj.count}, (_, i) => obj.start + i) : new Uint32Array()
  }
  saveModelObjects(ids) {
    const result = []
    for (const id of new Set(ids)) {
      const obj = this.modelsById.get(id)
      if (!obj) throw Error('Unknown model object')
      let row = this.groups.findIndex(g => g.modelObject === id)
      if (row < 0) {
        const weights = new Map()
        for (let face = obj.start; face < obj.start + obj.count; face++) {
          const global = this.base[face]
          weights.set(global, (weights.get(global) || 0) + this.areas[face])
        }
        const parent = [...weights.keys()].sort((a,b) => weights.get(b)-weights.get(a) || a-b)[0]
        row = this.groups.length
        this.groups.push({modelObject:id, objectName:obj.name, parent, hex:this.groups[parent].hex, faces:0, ratio:0})
        this.editModel(row, true)
      }
      result.push(row)
    }
    return result
  }
  objectConflict(row) {
    const obj = this.modelsById.get(this.groups[row]?.modelObject)
    if (!obj) return false
    for (let face = obj.start; face < obj.start + obj.count; face++) {
      const owner = this.owner[face], group = this.groups[owner]
      if (owner !== row && (group.region || group.explicitGlobal || group.locked)) return true
    }
    return false
  }
  editModel(row, create) {
    const group = this.groups[row], obj = this.modelsById.get(group?.modelObject)
    if (!obj || group.locked) throw Error('Invalid model assignment')
    const blocked = new Set()
    this.groups.forEach((g,i) => {
      if (g.locked || (create && (g.explicitGlobal || g.region))) blocked.add(i)
    })
    const edit = {modelObject:obj.id, row, parent:group.parent, create, blocked}
    this.replayMaterial(edit)
    this.edits.push(edit)
    this.last = null
  }
  applyModelMaterial(row) {
    this.editModel(row, false)
  }
  applyGlobalMaterial(row) {
    const group = this.groups[row]
    if (!group || group.modelObject || group.region || group.locked) throw Error('Invalid global assignment')
    group.explicitGlobal = true
    const models = new Set(), blocked = new Set()
    this.groups.forEach((g,i) => {
      if (g.modelObject) models.add(i)
      if (g.locked) blocked.add(i)
    })
    const edit = {globalMaterial:row, models, blocked}
    this.replayMaterial(edit)
    this.edits.push(edit)
    this.last = null
  }
  replayMaterial(edit, countFaces = true) {
    const move = (face, row) => {
      const old = this.owner[face]
      if (old === row) return
      if (countFaces) {
        this.groups[old].faces--
        this.groups[old].ratio -= this.areas[face]
        this.groups[row].faces++
        this.groups[row].ratio += this.areas[face]
      }
      this.owner[face] = row
    }
    if (edit.modelObject !== undefined) {
      const obj = this.modelsById.get(edit.modelObject)
      for (let face = obj.start; face < obj.start + obj.count; face++) {
        if (edit.blocked.has(this.owner[face])) continue
        move(face, edit.row)
        this.underlay[face] = edit.row
      }
    } else if (edit.models.size) {
      for (let face = 0; face < this.base.length; face++) {
        const under = this.underlay[face], owner = this.owner[face]
        if (this.base[face] !== edit.globalMaterial || !edit.models.has(under) ||
            edit.blocked.has(under) || edit.blocked.has(owner)) continue
        if (owner === under) move(face, edit.globalMaterial)
        this.underlay[face] = edit.globalMaterial
      }
    }
  }
  candidate(seed, precision, draft = null, operation = 'add', sameColor = true, pane = 'raw', materials = null) {
    if (this.owner[seed] === undefined) return null
    const threshold = ((1 - precision / 100) * 140) ** 2
    if (pane !== 'raw') {
      const target = pane === 'reduced'
      const palette = target ? this.target.colors : pane === 'after' ? materials : null
      const ids = target ? this.target.ids : this.owner
      const hexOf = entry => target ? entry?.hex : entry
      const hex = hexOf(palette?.[ids[seed]])
      if (!hex) return null
      const seedKey = precision === 100 ? seed : hex
      const key = [pane,seedKey,precision,sameColor,operation].join(':')
      // Compare palette entries once, even when the region spans millions of faces.
      const source = parseInt(hex.slice(1),16)
      const allowed = palette.map(entry => {
        const other = hexOf(entry)
        if (!other) return false
        const value = parseInt(other.slice(1),16)
        if (sameColor) return source === value
        return !precision || weightedDistanceSquared((source>>16)-(value>>16),
          ((source>>8)&255)-((value>>8)&255),(source&255)-(value&255)) <= threshold
      })
      return this.connectedCandidate(seed,draft,operation,key,precision === 100 ? null : n => allowed[ids[n]],palette)
    }
    const rgb = this.rgb, k = seed*3
    const source = sameColor ? this.groups[this.base[seed]].hex : '*'
    const seedKey = precision === 100 ? seed : precision === 0 ? '*' : (rgb[k]<<16) | (rgb[k+1]<<8) | rgb[k+2]
    const key = ['color',source,seedKey,precision,operation].join(':')
    // Compare to the seed so a gradual texture ramp cannot extend the tolerance.
    const accepts = n => (!sameColor || this.groups[this.base[n]].hex === source) &&
      (!precision || colorDistanceSquared(rgb,n*3,k) <= threshold)
    return this.connectedCandidate(seed,draft,operation,key,precision === 100 ? null : accepts)
  }
  surfaceCandidate(seed, maxAngle, draft = null, operation = 'add') {
    if (!this.geometry || !Number.isFinite(maxAngle) || this.owner[seed] === undefined) return null
    const normals = faceNormals(this.geometry)
    if (!Number.isFinite(normals[seed*3])) return null
    const angle = Math.max(0,Math.min(180,maxAngle))
    const key = ['surface',angle,operation].join(':')
    // The tolerance includes equal angles despite Float32 normal rounding.
    const minDot = Math.cos(angle * Math.PI / 180) - 1e-7
    const crosses = (next,from) => {
      const j = next*3
      return normals[j]*normals[from] + normals[j+1]*normals[from+1] + normals[j+2]*normals[from+2] >= minDot
    }
    return this.connectedCandidate(seed,draft,operation,key,crosses)
  }
  connectedCandidate(seed,draft,operation,key,crosses,palette = null) {
    if (!this.selectable(seed)) return null
    const mask = operation === 'subtract' ? draft : null
    if (operation === 'subtract' && !mask?.covered[seed]) return null
    if (this.last?.key === key && this.last.palette === palette && this.last.mask === mask &&
        this.last.revision === mask?.revision && this.visited[seed] === this.generation)
      return this.last
    const mark = ++this.generation
    this.queue[0] = seed
    this.visited[seed] = mark
    let count = 1
    const visit = (n, from) => {
      if (n < 0 || this.visited[n] === mark || !this.selectable(n)) return
      if ((mask && !mask.covered[n]) || !crosses(n,from)) return
      // A rejected edge can still lead to this face through a gentler neighbor.
      this.visited[n] = mark
      this.queue[count++] = n
    }
    for (let read = 0; crosses && read < count; read++) {
      const start = this.queue[read] * 3
      for (let edge = start; edge < start + 3; edge++) {
        const n = this.neighbors[edge]
        if (n >= 0) visit(n,start)
        else {
          const peers = this.splitNeighbors.get(edge)
          if (peers) for (const peer of peers) visit(peer,start)
        }
      }
    }
    const faces = this.queue.slice(0, count)
    const edges = new Uint8Array(count)
    faces.forEach((face, i) => {
      for (let e = 0; e < 3; e++) {
        const other = this.neighbors[face * 3 + e]
        const interior = other >= 0 ? this.visited[other] === mark :
          this.splitNeighbors.get(face * 3 + e)?.every(n => this.visited[n] === mark)
        if (!interior) edges[i] |= 1 << e
      }
    })
    this.last = {key, palette, mask, revision:mask?.revision, faces, edges}
    return this.last
  }
  originalColorSummaries() {
    if (this.rawRows && this.rawRevision === this.edits.length) return this.rawRows
    // Global rows describe their original cluster, even where a local selection covers it.
    // Local and whole-object rows describe the raw triangles currently assigned to them.
    const clusters = this.groups.map(() => ({r:0, g:0, b:0, area:0, first:-1, multiple:false}))
    const palettes = this.groups.map(row => row.region || row.modelObject ? new Map() : null)
    const hex = value => '#' + value.toString(16).padStart(6,'0').toUpperCase()
    for (let face = 0; face < this.owner.length; face++) {
      const k = face * 3, r = this.rgb[k], g = this.rgb[k+1], b = this.rgb[k+2]
      const color = (r << 16) | (g << 8) | b, area = this.areas[face]
      const cluster = clusters[this.base[face]]
      if (cluster.first < 0) cluster.first = color
      else if (color !== cluster.first) cluster.multiple = true
      cluster.r += r * area
      cluster.g += g * area
      cluster.b += b * area
      cluster.area += area
      const palette = palettes[this.owner[face]]
      if (palette) palette.set(color,(palette.get(color) || 0) + area)
    }
    this.rawRows = clusters.map((cluster,i) => {
      const palette = palettes[i]
      if (palette) {
        // Textured models can contain tens of thousands of RGB values in one selection.
        const ranked = Array.from(palette).sort((a,b) => b[1]-a[1] || a[0]-b[0])
        return {colors:ranked.slice(0,12).map(([color]) => hex(color)), count:palette.size}
      }
      if (cluster.first < 0) return {colors:[], count:0}
      let color = cluster.first
      if (cluster.multiple && cluster.area > 0) {
        const channel = sum => Math.round(sum / cluster.area)
        color = (channel(cluster.r) << 16) | (channel(cluster.g) << 8) | channel(cluster.b)
      }
      return {colors:[hex(color)], approximate:cluster.multiple}
    })
    this.rawRevision = this.edits.length
    return this.rawRows
  }
  colorsForRegion(group) {
    if (!group?.region) return []
    if (group.sourceColor) return [group.hex]
    if (!this.regionColors || this.regionColorsRevision !== this.edits.length) {
      const byRow = this.groups.map(g => g.region ? new Set() : null)
      for (let face = 0; face < this.owner.length; face++) {
        byRow[this.owner[face]]?.add(this.target.ids[face])
      }
      this.regionColors = new Map()
      byRow.forEach((ids,row) => {
        if (ids) this.regionColors.set(this.groups[row],
          Array.from(ids).sort((a,b) => a-b).map(id => this.target.colors[id].hex))
      })
      this.regionColorsRevision = this.edits.length
    }
    return this.regionColors.get(group)
  }
  overlappingRegions(draft) {
    const rows = new Set()
    for (let face = 0; face < draft.covered.length; face++) {
      const row = this.owner[face]
      if (draft.covered[face] && row !== draft.target && this.groups[row].region) rows.add(row)
    }
    return rows
  }
  saveDraft(draft, preservedRows, sampleColor = false) {
    if (draft.target >= 0) {
      if (!this.updateRegion(draft.target,draft,preservedRows)) return null
      return {id:draft.target}
    }
    let faces = draft.faces()
    if (preservedRows) faces = faces.filter(face => !preservedRows.has(this.owner[face]))
    if (!faces.length) return null
    const seed = draft.anchor >= 0 && !preservedRows?.has(this.owner[draft.anchor]) ? draft.anchor : faces[0]
    const parent = this.owner[seed]
    // Keep the color sampled when the face was picked, even after a palette change or undo.
    const picked = sampleColor && draft.parts.findLast(part => part.added.includes(seed))?.sampledHex
    const id = this.commit(seed,{faces},sampleColor && !picked)
    if (picked) this.redefineColor(id,picked)
    return {id, parent}
  }
  commit(seed, candidate, sampleOriginal = false) {
    const parent = this.owner[seed], faces = candidate.faces
    if (!faces.length || faces.some(face => this.groups[this.owner[face]].locked)) throw Error('Locked selection')
    let ratio = 0
    const id = this.groups.length
    faces.forEach(face => {
      const owner = this.owner[face]
      this.groups[owner].faces--
      this.groups[owner].ratio -= this.areas[face]
      ratio += this.areas[face]
      this.owner[face] = id
    })
    const region = 1 + this.groups.reduce((max, g) => Math.max(max, g.region || 0), 0)
    const picked = sampleOriginal ? {sourceColor:true, hex:this.faceHex(seed)} : {}
    this.groups.push({parent:this.groups[parent].parent ?? parent, region, hex:this.groups[parent].hex, ratio, faces:faces.length, ...picked})
    this.edits.push({parent, faces, ...(sampleOriginal ? {sampleFace:seed} : {})})
    this.last = null
    return id
  }
  faceHex(face) {
    const k = face * 3
    return '#' + [this.rgb[k],this.rgb[k+1],this.rgb[k+2]].map(n => n.toString(16).padStart(2,'0')).join('').toUpperCase()
  }
  renameRegion(row, value) {
    const name = value.trim()
    const group = this.groups[row]
    if (!group?.region || name === (group.regionName || '')) return false
    if (name) group.regionName = name
    else delete group.regionName
    this.edits.push({renameRegion:row, name})
    return true
  }
  redefineColor(row, hex) {
    if (!this.groups[row] || this.groups[row].locked || !/^#[0-9A-F]{6}$/.test(hex))
      throw Error('Invalid target color')
    Object.assign(this.groups[row], {hex,sourceColor:true})
    this.edits.push({colorRow:row,hex})
    this.last = null
  }
  setLocked(id, locked, material) {
    const group = this.groups[id]
    group.locked = locked
    if (locked) group.lockedMaterial = material
    else delete group.lockedMaterial
    this.edits.push({lock:id, locked, material:group.lockedMaterial})
    this.last = null
  }
  updateRegion(id, draft, preservedRows) {
    if (!this.groups[id]?.region || this.groups[id].locked) throw Error('Invalid region edit')
    const changes = new Map()
    for (let face = 0; face < this.owner.length; face++) {
      const old = this.owner[face]
      if (preservedRows?.has(old)) continue
      const next = draft.covered[face] ? id : old === id ? this.underlay[face] : old
      if (old === next) continue
      if (this.groups[old].locked) throw Error('Locked selection')
      if (!changes.has(next)) changes.set(next, [])
      changes.get(next).push(face)
    }
    for (const [assign, faces] of changes) {
      for (const face of faces) {
        const old = this.owner[face]
        this.groups[old].faces--
        this.groups[old].ratio -= this.areas[face]
        this.groups[assign].faces++
        this.groups[assign].ratio += this.areas[face]
        this.owner[face] = assign
      }
      this.edits.push({assign, surface:!this.groups[assign].region, faces:Uint32Array.from(faces)})
    }
    this.last = null
    return changes.size > 0
  }
  merge(ids, target) {
    const selected = new Set(ids)
    if (selected.size < 2 || !selected.has(target) || ids.some(i => this.groups[i].locked || this.groups[i].modelObject)) throw Error('Invalid merge')
    const keep = this.groups.map((_,i) => i).filter(i => i === target || !selected.has(i))
    const remap = new Uint32Array(this.groups.length)
    keep.forEach((old,i) => { remap[old] = i })
    for (const old of ids) remap[old] = remap[target]
    const dst = this.groups[target]
    if (ids.some(i => !this.groups[i].region)) {
      delete dst.region
      delete dst.regionName
      delete dst.parent
      dst.explicitGlobal = true
    }
    for (const i of ids) if (i !== target) {
      dst.faces += this.groups[i].faces
      dst.ratio += this.groups[i].ratio
    }
    const retained = keep.map(i => this.groups[i])
    for (const g of retained) if (g.parent != null) g.parent = remap[g.parent]
    for (let i = 0; i < this.owner.length; i++) {
      this.owner[i] = remap[this.owner[i]]
      this.base[i] = remap[this.base[i]]
      this.underlay[i] = remap[this.underlay[i]]
      if (!dst.region && this.owner[i] === remap[target]) this.base[i] = this.underlay[i] = this.owner[i]
    }
    this.groups.splice(0,this.groups.length,...retained)
    this.edits.push({merge:ids.slice(), target, remap, global:!dst.region})
    this.last = null
    return {keep, target:remap[target]}
  }
  replacement(id) {
    const source = this.groups[id]
    if (source.region || source.modelObject) return source.parent
    const labs = hexLab(source.hex)
    let best = -1, distance = Infinity
    const eligible = this.groups.map((g,i) => i).filter(i => i !== id && !this.groups[i].locked && !this.groups[i].modelObject)
    const globals = eligible.filter(i => !this.groups[i].region)
    for (const i of globals.length ? globals : eligible) {
      const value = hexLab(this.groups[i].hex).reduce((sum,n,k) => sum + (n-labs[k])**2,0)
      if (value < distance) { distance = value; best = i }
    }
    return best
  }
  remove(id, target) {
    const source = this.groups[id]
    if (source.locked || !this.groups[target] || this.groups[target].modelObject || target === id) throw Error('Invalid deletion')
    const local = !!source.region
    const model = !!source.modelObject
    if (!local && !model && this.groups[target].locked) throw Error('Locked replacement')
    const remap = Uint32Array.from(this.groups, (_, i) => i === id ? target - Number(target > id) : i - Number(i > id))
    this.groups.splice(id,1)
    const dst = remap[target]
    const promote = !local && !model && !!this.groups[dst].region
    if (promote) {
      delete this.groups[dst].region
      delete this.groups[dst].regionName
      delete this.groups[dst].parent
    }
    for (const g of this.groups) if (g.parent != null) g.parent = remap[g.parent]
    this.edits.push({remove:id,target,local,model,remap,global:promote})
    this.restoreFaces(this.edits)
    this.recount()
    return dst
  }
  recount() {
    for (const g of this.groups) { g.faces = 0; g.ratio = 0 }
    for (let face = 0; face < this.owner.length; face++) {
      const group = this.groups[this.owner[face]]
      group.faces++
      group.ratio += this.areas[face]
    }
  }
  // Replay membership against the immutable mesh. The journal stores only the
  // picked faces and row remaps, even for models with millions of triangles.
  restoreFaces(edits) {
    this.rawRows = null
    this.regionColors = null
    this.owner.set(this.initialOwner)
    this.base.set(this.initialBase)
    this.restoreUnderlay()
    let count = this.initialCount
    for (const edit of edits) {
      if (edit.remap) {
        const dst = edit.remap[edit.target]
        for (let i = 0; i < this.owner.length; i++) {
          if (edit.remove !== undefined && this.owner[i] === edit.remove)
            this.owner[i] = edit.local ? this.underlay[i] : edit.model ? this.base[i] : edit.target
          if (edit.model && this.underlay[i] === edit.remove) this.underlay[i] = this.base[i]
          this.owner[i] = edit.remap[this.owner[i]]
          this.base[i] = edit.remap[this.base[i]]
          this.underlay[i] = edit.remap[this.underlay[i]]
          if (edit.global && this.owner[i] === dst) this.base[i] = this.underlay[i] = dst
        }
        count = edit.remove !== undefined ? count - 1 : count - edit.merge.length + 1
      } else if (edit.modelObject !== undefined || edit.globalMaterial !== undefined) {
        this.replayMaterial(edit, false)
        if (edit.create) count++
      } else if (edit.faces) {
        const target = edit.assign ?? count++
        for (const i of edit.faces) {
          this.owner[i] = target
          if (edit.surface) this.underlay[i] = target
        }
      }
    }
    this.last = null
  }
  payload() {
    return this.edits.map(edit => {
      if (edit.modelObject !== undefined)
        return edit.create ? {modelObject:edit.modelObject, parent:edit.parent} : {modelMaterial:edit.row}
      if (edit.globalMaterial !== undefined) return {globalMaterial:edit.globalMaterial}
      if (edit.remove !== undefined) return {remove:edit.remove,target:edit.target}
      if (edit.lock !== undefined || edit.colorRow !== undefined || edit.renameRegion !== undefined) return edit
      if (edit.merge) return {merge:edit.merge, target:edit.target}
      const {faces} = edit
      const bytes = new Uint8Array(faces.buffer, faces.byteOffset, faces.byteLength)
      const chunks = []
      for (let i = 0; i < bytes.length; i += 16384)
        chunks.push(String.fromCharCode(...bytes.subarray(i, i + 16384)))
      return { [edit.assign === undefined ? 'parent' : 'assign']:edit.assign ?? edit.parent, faces:btoa(chunks.join('')),
        ...(edit.sampleFace === undefined ? {} : {sampleFace:edit.sampleFace})}
    })
  }
}
