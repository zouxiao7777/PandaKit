function hexLab(hex) {
  const [r, g, b] = [1, 3, 5]
    .map((i) => parseInt(hex.slice(i, i + 2), 16) / 255)
    .map((n) => (n <= 0.04045 ? n / 12.92 : ((n + 0.055) / 1.055) ** 2.4))
  const f = (n) => (n > 216 / 24389 ? Math.cbrt(n) : ((24389 / 27) * n + 16) / 116)
  const x = f((0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047)
  const y = f(0.2126729 * r + 0.7151522 * g + 0.072175 * b)
  const z = f((0.0193339 * r + 0.119192 * g + 0.9503041 * b) / 1.08883)
  return [116 * y - 16, 500 * (x - y), 200 * (y - z)]
}
// A stroke records only the faces it changed. Undoing a subtraction restores
// the exact overlap, including faces selected before an edit started.
class RegionDraft {
  constructor(count, initial, target = -1, multiple = true) {
    this.initial = initial
    this.covered = initial ? initial.slice() : new Uint8Array(count)
    this.changedFaces = 0
    this.target = target
    this.multiple = multiple
    this.parts = []
    this.redoParts = []
    this.size = this.covered.reduce((sum, value) => sum + value, 0)
    this.anchor = -1
    this.revision = 0
  }
  add(seed, candidate, mode = 'add') {
    if (!candidate?.faces.length) return
    const picked = candidate.faces
    const added = mode === 'subtract' ? new Uint32Array() : picked.filter(face => !this.covered[face])
    let removed = new Uint32Array()
    if (mode === 'subtract') removed = picked.filter(face => this.covered[face])
    if (mode === 'replace') {
      const keep = new Set(picked)
      const old = this.faces()
      removed = old.filter(face => !keep.has(face))
    }
    if (!added.length && !removed.length) return
    const part = {added, removed, before:this.anchor, after:this.anchor}
    if (mode === 'replace' || this.anchor < 0) part.after = seed
    this.apply(part, true)
    if (this.anchor >= 0 && !this.covered[this.anchor]) {
      this.anchor = this.covered.indexOf(1)
      part.after = this.anchor
    }
    this.parts.push(part)
    this.redoParts.length = 0
  }
  apply(part, forward) {
    const added = forward ? part.added : part.removed
    const removed = forward ? part.removed : part.added
    for (const face of removed) {
      this.covered[face] = 0
      this.changedFaces += this.initial?.[face] ? 1 : -1
    }
    for (const face of added) {
      this.covered[face] = 1
      this.changedFaces += this.initial?.[face] ? -1 : 1
    }
    this.size += added.length - removed.length
    this.anchor = forward ? part.after : part.before
    this.revision++
  }
  reset() {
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
    const part = this.parts.pop()
    if (part) { this.apply(part,false); this.redoParts.push(part) }
  }
  redo() {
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
// Keep face order identical to Blender and the 3MF triangle stream.
class LocalSelection {
  constructor(labels, neighbors, areas, groups, base, rgb, splitNeighbors = [], modelObjects = [], savedTarget = null) {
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
    this.target = targetColors(this.base,groups,savedTarget)
    this.rgb = rgb
    this.groups = groups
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
  candidate(seed, precision, draft = null, operation = 'add', sameColor = true) {
    const owner = this.owner[seed]
    if (owner === undefined || this.groups[owner].locked) return null
    const subtract = operation === 'subtract'
    if (subtract && !draft?.covered[seed]) return null
    const rgb = this.rgb, k = seed * 3
    const red = rgb[k], green = rgb[k+1], blue = rgb[k+2]
    const boundary = sameColor ? this.groups[this.base[seed]].hex : '*'
    const seedKey = precision === 100 ? seed : precision === 0 ? '*' : (red << 16) | (green << 8) | blue
    const key = [boundary,seedKey,precision,operation].join(':')
    const mask = subtract ? draft : null
    if (this.last?.key === key && this.last.mask === mask && this.last.revision === mask?.revision && this.visited[seed] === this.generation)
      return this.last
    // Match the original face texture against the seed, so a gradual series
    // of small changes cannot carry the selection beyond the color tolerance.
    const threshold = ((1 - precision / 100) * 140) ** 2
    const mark = ++this.generation
    this.queue[0] = seed
    this.visited[seed] = mark
    let count = 1
    const visit = n => {
      if (n < 0 || this.visited[n] === mark || this.groups[this.owner[n]].locked) return
      if (subtract && !draft.covered[n]) return
      if (sameColor && this.groups[this.base[n]].hex !== boundary) return
      if (precision > 0) {
        const j = n * 3
        const difference = .30 * (rgb[j]-red)**2 + .59 * (rgb[j+1]-green)**2 + .11 * (rgb[j+2]-blue)**2
        if (difference > threshold) return
      }
      this.visited[n] = mark
      this.queue[count++] = n
    }
    for (let read = 0; precision < 100 && read < count; read++) {
      const start = this.queue[read] * 3
      for (let edge = start; edge < start + 3; edge++) {
        const n = this.neighbors[edge]
        if (n >= 0) visit(n)
        else this.splitNeighbors.get(edge)?.forEach(visit)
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
    this.last = {key, mask, revision:mask?.revision, faces, edges}
    return this.last
  }
  colorsForRegion(group) {
    if (!group?.region) return []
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
  saveDraft(draft, preservedRows) {
    if (draft.target >= 0) {
      if (!this.updateRegion(draft.target,draft,preservedRows)) return null
      return {id:draft.target}
    }
    let faces = draft.faces()
    if (preservedRows) faces = faces.filter(face => !preservedRows.has(this.owner[face]))
    if (!faces.length) return null
    const seed = draft.anchor >= 0 && !preservedRows?.has(this.owner[draft.anchor]) ? draft.anchor : faces[0]
    const parent = this.owner[seed]
    return {id:this.commit(seed,{faces}), parent}
  }
  commit(seed, candidate) {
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
    this.groups.push({parent:this.groups[parent].parent ?? parent, region, hex:this.groups[parent].hex, ratio, faces:faces.length})
    this.edits.push({parent, faces})
    this.last = null
    return id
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
      if (edit.lock !== undefined) return edit
      if (edit.merge) return {merge:edit.merge, target:edit.target}
      const {faces} = edit
      const bytes = new Uint8Array(faces.buffer, faces.byteOffset, faces.byteLength)
      const chunks = []
      for (let i = 0; i < bytes.length; i += 16384)
        chunks.push(String.fromCharCode(...bytes.subarray(i, i + 16384)))
      return { [edit.assign === undefined ? 'parent' : 'assign']:edit.assign ?? edit.parent, faces:btoa(chunks.join(''))}
    })
  }
}

// Common color names are anchors. Choose the nearest one in the same Lab
// space used by the filament matcher, independently of the installed spools.
const colorName = (() => {
  const anchors = [
    ['000000','黑色','Black'],['38383C','炭灰','Charcoal'],['737779','灰色','Gray'],
    ['AEB6B9','银灰','Silver gray'],['D9DBDA','浅灰','Light gray'],['FFFFFF','白色','White'],
    ['FFF4DA','象牙白','Ivory'],['E2CCAA','米色','Beige'],['CFAB83','沙色','Sand'],
    ['703618','棕色','Brown'],['592519','深棕','Dark brown'],['AA683E','焦糖棕','Caramel'],
    ['FDAE77','杏色','Apricot'],['FFCAAF','浅桃色','Peach'],['FA6104','橙色','Orange'],
    ['DA8546','琥珀橙','Amber orange'],['FF8369','珊瑚色','Coral'],['BF4B32','砖红','Brick red'],
    ['FF0000','红色','Red'],['E92D37','红色','Red'],['8E202C','深红','Crimson'],['6D243F','酒红','Burgundy'],
    ['F6BACA','浅粉','Pale pink'],['F17F9B','粉色','Pink'],['EF58B7','玫粉','Rose pink'],
    ['D52A92','洋红','Magenta'],['F6D31D','黄色','Yellow'],['FFD981','浅金','Pale gold'],
    ['CC9D21','金黄','Gold'],['F3ECC0','奶油黄','Cream'],['8D9338','橄榄绿','Olive'],
    ['A8D73C','黄绿','Lime green'],['3A9F52','绿色','Green'],['1F633F','深绿','Forest green'],
    ['8FD7A9','薄荷绿','Mint'],['009A94','青绿','Teal'],['55D7D0','青色','Turquoise'],
    ['8DCEED','天蓝','Sky blue'],['358CC5','湖蓝','Azure'],['305CDD','蓝色','Blue'],
    ['192D62','藏蓝','Navy'],['6868B5','蓝紫','Blue violet'],['AA8ECF','淡紫','Lavender'],
    ['8442A7','紫色','Purple'],['512F66','深紫','Deep purple']
  ].map(([rgb,zh,en]) => ({lab:hexLab('#'+rgb),zh,en}))
  const cache = new Map()
  return (hex, english) => {
    if (!cache.has(hex)) {
      const lab = hexLab(hex)
      let best = anchors[0], minimum = Infinity
      for (const item of anchors) {
        const d = lab.reduce((s,x,i) => s + (x-item.lab[i])**2,0)
        if (d < minimum) { minimum = d; best = item }
      }
      cache.set(hex,best)
    }
    return cache.get(hex)[english ? 'en' : 'zh']
  }
})()
