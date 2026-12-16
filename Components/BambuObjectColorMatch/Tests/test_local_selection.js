// Run with node --test. Four faces form a strip; a fifth, equally colored
// triangle touches none of its edges.
const {test} = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const vm = require('node:vm')
const path = require('node:path')
const src = ['color-names.js','local-selection.js'].map(file => fs.readFileSync(path.join(__dirname,'../Web',file),'utf8')).join('\n')
const {LocalSelection,RegionDraft,colorName} = vm.runInNewContext(src + '\n;({LocalSelection,RegionDraft,colorName})',{btoa,atob})

function makeSelection(labels, neighbors, areas, groups, rgb) {
  const colors = rgb || Uint8Array.from(labels.flatMap(id =>
    [1,3,5].map(offset => parseInt(groups[id].hex.slice(offset,offset+2),16))))
  return new LocalSelection(labels,neighbors,areas,groups,null,colors)
}

function modelSelection() {
  const objects = [{id:'left',name:'Bolt',start:0,count:4}, {id:'right',name:'Bolt',start:4,count:2}]
  const groups = [{hex:'#AABBCC',faces:3,ratio:.5}, {hex:'#BBAADD',faces:3,ratio:.5}]
  return new LocalSelection([0,1,0,1,1,0],new Int32Array(18).fill(-1),new Float32Array(6).fill(1/6),
                            groups,null,new Uint8Array(18),[],objects)
}

function brushSelection(vertices, faces, labels = new Uint32Array(faces.length/3)) {
  const groups = [{hex:'#445566'},{hex:'#AABBCC'}]
  return new LocalSelection(labels,new Int32Array(faces.length).fill(-1),new Float32Array(labels.length),
    groups,null,new Uint8Array(faces.length),[],[],null,{v:Float32Array.from(vertices).buffer,f:Uint32Array.from(faces).buffer})
}

test('source groups and exact samples protect a thin seam for flood, toggle, erase and brush', () => {
  const s = brushSelection([0,0,0,1,0,0,0,1,0],[0,1,2,0,1,2,0,1,2,0,1,2],[0,0,1,0])
  s.rgb.set([255,255,255,220,120,80,20,20,20,220,120,80])
  s.neighbors.set([-1,1,-1,0,2,-1,1,3,-1,2,-1,-1])
  s.setExclusions(new Set([1]),new Set([0xffffff]))
  for (const operation of ['add','toggle','subtract']) {
    const draft = new RegionDraft(4,new Uint8Array([1,1,1,1]))
    for (const pick of [seed => s.candidate(seed,1,draft,operation,false), seed => s.surfaceCandidate(seed,45,draft,operation)]) {
      assert.deepEqual(Array.from(pick(1).faces),[1])
      assert.equal(pick(0),null)
    }
  }
  assert.deepEqual(Array.from(s.brushFaces([0,0,0],1)),[1,3])
  s.setExclusions(new Set(),new Set())
  assert.equal(s.candidate(1,0,null,'add',false).faces.length,4)
})

// A planar surface with vertical color bands, with two triangles per band.
function stripedBrush(xs, labels) {
  const v = [], f = [], owners = [], adjacent = []
  for (const x of xs) v.push(x,-2,0,x,2,0)
  labels.forEach((id,i) => {
    const j = i*2
    f.push(j,j+2,j+3, j,j+3,j+1)
    owners.push(id,id)
    adjacent.push(-1,i+1<labels.length?j+3:-1,j+1, j,-1,i?j-2:-1)
  })
  const s = brushSelection(v,f,owners)
  s.neighbors.set(adjacent)
  owners.forEach((id,face) => s.rgb.set(id?[170,55,50]:[235,230,220],face*3))
  return s
}

test('gap brush clips area to the sphere and admits a thin band only above its local share', () => {
  const s = stripedBrush([-20,-.04,.04,20],[0,1,0]), center = [0,0,0]
  const probe = (p,pane='reduced',materials) => Array.from(s.probeGaps(center,1,p,pane,materials)).sort()
  // This band covers 5.09% of a unit disk. The triangle count gives 33%, and
  // counting full triangle areas gives 0.2%.
  assert.deepEqual(probe(5),[])
  assert.deepEqual(probe(6),[2,3])
  assert.deepEqual(probe(6,'raw'),[2,3])
  assert.deepEqual(probe(6,'after',['#FFF','#FFF']),[])
  assert.deepEqual(probe(6,'after',['#FFF','#F00']),[2,3])
  s.groups[0].locked=true
  assert.deepEqual(probe(6),[2,3])
  s.setExclusions(new Set([1]),new Set())
  assert.deepEqual(probe(6),[])
  assert.ok(Math.abs(s.geometry.brush.coveredArea(2,center,1) + s.geometry.brush.coveredArea(3,center,1) -
    2*(.04*Math.sqrt(1-.04**2)+Math.asin(.04))) < 1e-7)
})

test('gap brush separates disconnected islands, joins split edges and honors a strict percentage', () => {
  const s = stripedBrush([-2,-1,-.75,.75,1,2],[0,1,0,1,0])
  const probe = (p,pane) => Array.from(s.probeGaps([0,0,0],10,p,pane)).sort()
  // Each stripe is exactly 6.25%. Together they would be 12.5%.
  s.splitNeighbors.set(8,[3]); s.splitNeighbors.set(9,[2])
  s.neighbors[8]=s.neighbors[9]=-1
  assert.deepEqual(probe(6.25,'reduced'),[])
  assert.deepEqual(probe(7,'reduced'),[2,3,6,7])
  s.rgb.fill(230); s.rgb[7]=226
  assert.deepEqual(probe(20,'raw'),[])
})

test('gap brush skips the edge of a broad neighboring color grazed by the brush', () => {
  const s = stripedBrush([-10,.8,10],[0,1])
  assert.deepEqual(Array.from(s.probeGaps([0,0,0],1,20,'reduced')),[])
  const brush = s.geometry.brush
  const submergedArea = Array.from({length:4},(_,face)=>brush.coveredArea(face,[0,0,.6],1)).reduce((a,b)=>a+b)
  assert.ok(Math.abs(submergedArea-Math.PI*.64)<1e-9)
})

test('brush diameter uses the farthest vertex from the AABB center in raw model units', () => {
  const s = brushSelection([1,4,8, 7,4,8, 4,7,8, 4,1,8, 4,4,11, 4,4,5],[0,2,4, 1,3,5])
  assert.equal(s.brushRadius(1000),3)
  assert.equal(s.brushRadius(50),.15)
  assert.equal(s.brushRadius(0),0)
})

test('brush intersects triangle interiors, edges, vertices and separate sheets at true 3D distances', () => {
  const s = brushSelection([0,0,0, 8,0,0, 0,8,0, 0,0,1, 8,0,1, 0,8,1],[0,1,2, 5,4,3],[0,1])
  const hits = (center,radius) => Array.from(s.brushFaces(center,radius)).sort((a,b) => a-b)
  assert.deepEqual(hits([2,2,.5],.5),[0,1])
  assert.deepEqual(hits([2,2,.5],.499),[])
  assert.deepEqual(hits([5,5,0],1.4),[])
  assert.deepEqual(hits([5,5,0],Math.SQRT2),[0])
  assert.deepEqual(hits([-3,-4,0],5),[0])
  assert.deepEqual(hits([-3,-4,0],4.99),[])
  s.setLocked(1,true)
  assert.deepEqual(hits([2,2,.5],.5),[0])
  s.setLocked(1,false)
  assert.deepEqual(hits([2,2,.5],.5),[0,1])
})

test('zero-area triangles still intersect along their segments and repeated vertices', () => {
  const s = brushSelection([0,0,0, 8,0,0, 3,0,0, 7,0,0],[0,1,2, 3,3,3])
  const hits = (c,r) => Array.from(s.brushFaces(c,r))
  assert.deepEqual(hits([5,0,1],1),[0])
  assert.deepEqual(hits([7,0,0],0),[0,1])
  assert.deepEqual(hits([7,0,.01],0),[])
})

test('the spatial hierarchy keeps broad triangles and all raw face IDs in shuffled overlapping cells', () => {
  const v = [-200,-200,0, 200,-200,0, 0,200,0], f = [0,1,2]
  for (let face = 0; face < 80; face++) {
    const x = (face*37)%80, a = v.length/3
    v.push(x,0,0, x+.5,0,0, x,.5,0)
    f.push(a,a+1,a+2)
  }
  const s = brushSelection(v,f)
  for (let face = 0; face < 80; face++) {
    const x = (face*37)%80
    const hits = Array.from(s.brushFaces([x+.125,.125,0],.01)).sort((a,b) => a-b)
    assert.deepEqual(hits,[0,face+1])
  }
})

test('a continuous toggle touches each face once, updates live, and commits one reversible edit', () => {
  const d = new RegionDraft(6,Uint8Array.of(1,0,1,0,0,0))
  d.beginStroke('toggle')
  assert.equal(d.extendStroke([0,1,1],1),true)
  assert.deepEqual(Array.from(d.faces()),[1,2])
  assert.equal(d.extendStroke([1,0]),false)
  assert.equal(d.extendStroke([0,2,3]),true)
  assert.deepEqual(Array.from(d.faces()),[1,3])
  assert.equal(d.parts.length,0)
  assert.equal(d.endStroke(),true)
  assert.equal(d.parts.length,1)
  assert.equal(d.anchor,1)
  assert.equal(d.changedFaces,4)
  d.undo()
  assert.deepEqual(Array.from(d.faces()),[0,2])
  assert.equal(d.changedFaces,0)
  assert.equal(d.anchor,-1)
  d.redo()
  assert.deepEqual(Array.from(d.faces()),[1,3])
  assert.equal(d.anchor,1)
})

test('cancellation restores membership, anchor and redo history, and an empty drag never commits', () => {
  const d = new RegionDraft(6)
  d.add(1,{faces:[0,1]})
  d.add(4,{faces:[4]})
  d.undo()
  d.beginStroke('subtract')
  d.extendStroke([1,2])
  d.extendStroke([1,0])
  assert.equal(d.size,0)
  assert.equal(d.cancelStroke(),true)
  assert.deepEqual(Array.from(d.faces()),[0,1])
  assert.equal(d.anchor,1)
  assert.equal(d.changedFaces,2)
  d.beginStroke('add')
  assert.equal(d.extendStroke([0,1]),false)
  assert.equal(d.endStroke(),false)
  d.redo()
  assert.deepEqual(Array.from(d.faces()),[0,1,4])
  d.beginStroke('subtract')
  d.extendStroke([1,4])
  d.endStroke()
  assert.deepEqual(Array.from(d.faces()),[0])
  d.undo()
  assert.deepEqual(Array.from(d.faces()),[0,1,4])
})

test('region count follows ordinary and split edges, tracks live revisions and keeps candidate queries valid', () => {
  const neighbors = Int32Array.of(1,-1,-1, 0,-1,-1, -1,-1,-1, -1,-1,-1, -1,-1,-1)
  const s = new LocalSelection([0,0,0,0,0],neighbors,new Float32Array(5),[{hex:'#445566'}],null,
    new Uint8Array(15),[4,2,4,3, 6,1,9,1])
  const d = new RegionDraft(5)
  assert.equal(s.countRegions(d),0)
  d.add(0,{faces:[0,2,3,4]})
  assert.deepEqual(Array.from(s.candidate(0,0).faces),[0,1,2,3])
  assert.equal(s.countRegions(d),4)
  assert.deepEqual(Array.from(s.candidate(4,0).faces),[4])
  d.beginStroke('add')
  d.extendStroke([1])
  assert.equal(s.countRegions(d),2)
  assert.equal(s.countRegions(d),2)
  d.cancelStroke()
  assert.equal(s.countRegions(d),4)
  d.undo()
  assert.equal(s.countRegions(d),0)
  d.redo()
  assert.equal(s.countRegions(d),4)
})

test('keeping overlapping regions filters both the new faces and the inherited material source', () => {
  const s = modelSelection()
  const previous = s.commit(0,{faces:Uint32Array.of(0,1)})
  const draft = new RegionDraft(s.owner.length)
  draft.add(0,{faces:Uint32Array.of(0,1,4)})
  const overlaps = s.overlappingRegions(draft)
  assert.deepEqual([...overlaps],[previous])
  const saved = s.saveDraft(draft,overlaps)
  assert.equal(saved.parent,1)
  assert.deepEqual(Array.from(s.owner),[previous,previous,0,1,saved.id,0])
  assert.deepEqual([...s.colorsForRegion(s.groups[saved.id])],['#BBAADD'])
  assert.deepEqual([...s.colorsForRegion(s.groups[previous])],['#AABBCC','#BBAADD'])
  const length = s.edits.length
  assert.equal(s.saveDraft(draft,s.overlappingRegions(draft)),null)
  assert.equal(s.edits.length,length)
})

test('editing a region prompts only for another local owner and updates both palettes on overlap', () => {
  const s = modelSelection()
  const a = s.commit(0,{faces:Uint32Array.of(0,1)})
  const b = s.commit(2,{faces:Uint32Array.of(2)})
  const initial = Uint8Array.from(s.owner,row => row === b)
  const edit = new RegionDraft(s.owner.length,initial,b)
  assert.equal(s.overlappingRegions(edit).size,0)
  edit.add(1,{faces:Uint32Array.of(1,3)})
  const overlaps = s.overlappingRegions(edit)
  assert.deepEqual([...overlaps],[a])
  s.saveDraft(edit,overlaps)
  assert.deepEqual(Array.from(s.owner),[a,a,b,b,1,0])
  s.saveDraft(edit)
  assert.deepEqual(Array.from(s.owner),[a,b,b,b,1,0])
  assert.deepEqual([...s.colorsForRegion(s.groups[a])],['#AABBCC'])
  assert.deepEqual([...s.colorsForRegion(s.groups[b])],['#AABBCC','#BBAADD'])
})

test('model definitions keep explicit paint, can be applied in either order and preserve locked surfaces', () => {
  const s = modelSelection()
  assert.equal(s.objectAt(3).id,'left')
  assert.equal(s.objectAt(4).id,'right')
  assert.equal(s.objectAt(6),null)
  assert.deepEqual(Array.from(s.facesForObject('left')),[0,1,2,3])
  s.applyGlobalMaterial(1)
  const local = s.commit(2,{faces:Uint32Array.of(2)})
  s.setLocked(local,true)
  const [left,right] = s.saveModelObjects(['left','right','left'])
  assert.deepEqual(Array.from(s.owner),[left,1,local,1,1,right])
  assert.deepEqual(Array.from(s.saveModelObjects(['right','left'])),[right,left])
  assert.equal(s.groups.length,5)
  assert.ok(s.objectConflict(left) && s.objectConflict(right))
  s.applyModelMaterial(left)
  assert.deepEqual(Array.from(s.owner),[left,left,local,left,1,right])
  s.applyGlobalMaterial(0)
  assert.deepEqual(Array.from(s.owner),[0,left,local,left,1,0])
  s.setLocked(local,false)
  s.applyModelMaterial(left)
  assert.deepEqual(Array.from(s.owner),[left,left,left,left,1,0])
  assert.equal(s.objectConflict(left),false)
  const previous = s.edits.slice()
  s.applyGlobalMaterial(1)
  assert.deepEqual(Array.from(s.owner),[left,1,left,1,1,0])
  const final = Array.from(s.owner)
  s.restoreFaces(previous)
  assert.deepEqual(Array.from(s.owner),[left,left,left,left,1,0])
  s.restoreFaces(s.edits)
  assert.deepEqual(Array.from(s.owner),final)
  assert.deepEqual(Array.from(s.base),[0,1,0,1,1,0])
})

test('new local paint uncovers the active model or global on subtraction, deletion and replay', () => {
  const s = modelSelection()
  const [left] = s.saveModelObjects(['left'])
  assert.equal(s.objectConflict(left),false)
  const local = s.commit(0,{faces:Uint32Array.of(0,1,4)})
  s.applyGlobalMaterial(0)
  assert.deepEqual(Array.from(s.owner),[local,local,0,left,local,0])
  const draft = new RegionDraft(6,Uint8Array.from(s.owner,n=>Number(n===local)),local)
  draft.add(0,{faces:Uint32Array.of(0,1)},'subtract')
  s.updateRegion(local,draft)
  assert.deepEqual(Array.from(s.owner),[0,left,0,left,local,0])
  const before = s.edits.slice()
  s.remove(left,s.replacement(left))
  assert.deepEqual(Array.from(s.owner),[0,1,0,1,2,0])
  s.remove(2,s.replacement(2))
  assert.deepEqual(Array.from(s.owner),[0,1,0,1,1,0])
  s.restoreFaces(before)
  assert.deepEqual(Array.from(s.owner),[0,left,0,left,local,0])
  s.restoreFaces(s.edits)
  assert.deepEqual(Array.from(s.owner),[0,1,0,1,1,0])
})

test('same-color local picking uses original global colors after applying a whole model', () => {
  const s = modelSelection()
  s.neighbors.set([1,-1,-1, 0,2,-1, 1,3,-1, 2,-1,-1])
  s.saveModelObjects(['left'])
  assert.deepEqual(Array.from(s.candidate(0,0).faces),[0])
  assert.deepEqual(Array.from(s.candidate(0,0,null,'add',false).faces),[0,1,2,3])
  s.applyGlobalMaterial(0)
  assert.deepEqual(Array.from(s.candidate(1,0).faces),[1])
})

test('reopened hidden model surfaces are restored when a covering local object is removed', () => {
  const obj = {id:'saved',name:'Saved',start:0,count:3}
  const groups = [{hex:'#AAAAAA',faces:0}, {parent:0,modelObject:'saved',hex:'#AAAAAA',underLocal:'AQ==',faces:1},
                  {region:1,parent:0,hex:'#AAAAAA',faces:2}]
  const s = new LocalSelection([2,2,1],new Int32Array(9).fill(-1),new Float32Array(3),groups,
                               Uint32Array.of(0,0,0),new Uint8Array(9),[],[obj])
  s.remove(2,0)
  assert.deepEqual(Array.from(s.owner),[1,0,1])
})

test('local precision expands only along shared edges, and undo restores every source row', () => {
  const labels = [0,0,1,1,0]
  const neighbors = new Int32Array([1,-1,-1, 0,2,-1, 1,3,-1, 2,-1,-1, -1,-1,-1])
  const groups = [{hex:'#32281E',faces:3,ratio:.6},{hex:'#524228',faces:2,ratio:.4}]
  const selection = makeSelection(labels,neighbors,new Float32Array(5).fill(.2),groups)
  assert.deepEqual(Array.from(selection.candidate(0,100).faces),[0])
  const region = selection.candidate(0,0,null,'add',false)
  assert.deepEqual(Array.from(region.faces),[0,1,2,3])
  assert.deepEqual(Array.from(region.edges),[6,4,4,6])
  const id = selection.commit(0,region)
  assert.deepEqual(Array.from(selection.owner),[id,id,id,id,0])
  assert.deepEqual(groups.map(g=>g.faces),[1,0,4])
  assert.equal(groups[id].region,1)
  assert.deepEqual(Array.from(selection.candidate(1,100).faces),[1])
  assert.deepEqual(Array.from(selection.candidate(4,0).faces),[4])
  const encoded = Buffer.from(selection.payload()[0].faces,'base64')
  assert.deepEqual([0,4,8].map(offset=>encoded.readUInt32LE(offset)),[0,1,2])
  selection.restoreFaces([])
  selection.edits = []
  selection.groups.pop()
  selection.recount()
  assert.deepEqual(Array.from(selection.owner),labels)
  assert.deepEqual(groups.map(g=>g.faces),[3,2])
  assert.equal(selection.payload().length,0)
})

test('a draft unions overlapping picks, preserves prior faces on undo and branches after redo', () => {
  const draft = new RegionDraft(6)
  const pick = (seed,faces) => draft.add(seed,{faces:Uint32Array.from(faces)})
  pick(0,[0,1])
  pick(0,[0,1,2])
  pick(5,[5])
  pick(2,[1,2])
  assert.equal(draft.parts.length,3)
  assert.deepEqual(Array.from(draft.faces()),[0,1,2,5])
  draft.undo()
  draft.undo()
  assert.deepEqual(Array.from(draft.faces()),[0,1])
  draft.redo()
  assert.equal(draft.covered[2],1)
  pick(4,[4])
  assert.equal(draft.redoParts.length,0)
  assert.deepEqual(Array.from(draft.faces()),[0,1,2,4])
})

test('merging into a local color remaps owners and remaining region parents', () => {
  const groups = ['#AABBCC','#552211'].map(hex => ({hex,faces:3,ratio:.5}))
  const selection = makeSelection([0,0,0,1,1,1],new Int32Array(18).fill(-1),new Float32Array(6).fill(1/6),groups)
  selection.commit(0,{faces:Uint32Array.of(0,4)})
  selection.commit(1,{faces:Uint32Array.of(1)})
  const {keep,target} = selection.merge([0,2],2)
  assert.deepEqual(Array.from(keep),[1,2,3])
  assert.equal(target,1)
  assert.deepEqual(Array.from(selection.owner),[1,2,1,0,1,0])
  assert.equal(groups[2].parent,1)
  assert.equal(groups[1].region,undefined)
  assert.deepEqual(groups.map(g=>g.faces),[2,3,1])
  assert.deepEqual(JSON.parse(JSON.stringify(selection.payload().at(-1))),{merge:[0,2],target:2})
})

test('model color names follow the interface language', () => {
  assert.equal(colorName('#F75C02',false),'橙色')
  assert.equal(colorName('#F75C02',true),'Orange')
  assert.equal(colorName('#FFFFFF',false),'白色')
  assert.equal(colorName('#FF0000',false),'红色')
})

test('filament menus and hover cards agree on registered, inferred and mixed color names', () => {
  const document = {documentElement:{lang:'zh-CN'}, addEventListener() {}}
  const pickerScript = fs.readFileSync(path.join(__dirname,'../Web/filament-picker.js'),'utf8')
  const picker = vm.runInNewContext(pickerScript + '\n;filamentPicker',{document,window:{addEventListener() {}},colorName})
  const hex = '#E53935'
  const spool = {id:4,name:'Bambu PLA Basic',hex}
  const verify = (f,name) => {
    assert.equal(picker.details(f,[spool]).name,name)
    assert.ok(picker.colorLabel(f).startsWith(name+' · '))
    assert.ok(picker.colorLabel(f).endsWith(hex))
  }
  verify(spool,'红色')
  verify({...spool,colorName:'我的朱红'},'我的朱红')
  const registered = {...spool,colorName:{zh:'朱砂红',en:'Vermilion'}}
  verify(registered,'朱砂红')
  const mixed = {...spool,mixed:true,components:'4',ratios:'1'}
  verify(mixed,'混色·红色')
  document.documentElement.lang = 'en'
  verify(registered,'Vermilion')
  verify(spool,'Red')
  verify(mixed,'Mixed · Red')
})

test('same-color boundary, precision endpoints and locked barriers apply to the actual flood', () => {
  const labels = [0,0,1,1,0]
  const neighbors = Int32Array.from([1,-1,-1,0,2,-1,1,3,-1,2,-1,-1,-1,-1,-1])
  const groups = ['#FF0000','#0000FF'].map(hex => ({hex,faces:2,ratio:.5}))
  groups[0].faces = 3
  const selection = makeSelection(labels,neighbors,new Float32Array(5).fill(.2),groups)
  const faces = (p,same) => Array.from(selection.candidate(0,p,null,'add',same).faces)
  assert.deepEqual(faces(0,true),[0,1])
  assert.deepEqual(faces(0,false),[0,1,2,3])
  assert.deepEqual(faces(100,false),[0])
  selection.setLocked(1,true,{hex:'#0000FF'})
  assert.deepEqual(faces(0,false),[0,1])
  assert.equal(selection.candidate(2,0,null,'add',false),null)
})

test('an editable draft accumulates after subtraction and replays undo and redo', () => {
  const draft = new RegionDraft(6)
  const stroke = (seed,faces,op) => draft.add(seed,{faces:Uint32Array.from(faces)},op)
  stroke(1,[0,1,2],'add')
  stroke(4,[4,5],'add')
  stroke(1,[1,2,3,4],'subtract')
  assert.deepEqual(Array.from(draft.faces()),[0,5])
  draft.undo()
  assert.deepEqual(Array.from(draft.faces()),[0,1,2,4,5])
  draft.redo()
  stroke(3,[3,4])
  assert.deepEqual(Array.from(draft.faces()),[0,3,4,5])
  draft.undo()
  assert.deepEqual(Array.from(draft.faces()),[0,5])
  assert.equal(draft.anchor,0)
})

test('edit, lock, deletion and history replay preserve face ownership and the original global colors', () => {
  const labels = [0,1,0,1,0]
  const groups = ['#FF0000','#0000FF'].map(hex => ({hex,faces:0,ratio:0}))
  const selection = makeSelection(labels,new Int32Array(15).fill(-1),new Float32Array(5).fill(.2),groups)
  selection.recount()
  selection.commit(0,{faces:Uint32Array.of(0,1,4)})
  const edit = new RegionDraft(5,Uint8Array.from(selection.owner,id=>Number(id===2)),2)
  edit.add(1,{faces:Uint32Array.of(1)},'subtract')
  selection.updateRegion(2,edit)
  assert.deepEqual(Array.from(selection.owner),[2,1,0,1,2])
  const before = selection.edits.slice()
  selection.setLocked(2,true,{hex:'#CCAACC'})
  assert.throws(()=>selection.commit(0,{faces:Uint32Array.of(0)}),/Locked/)
  assert.throws(()=>selection.updateRegion(2,edit))
  selection.setLocked(2,false)
  selection.remove(2,0)
  assert.deepEqual(Array.from(selection.owner),labels)
  selection.restoreFaces(before)
  assert.deepEqual(Array.from(selection.owner),[2,1,0,1,2])
  const since = selection.edits.length
  const cols = [{hex:'#FF0000',faces:2,ratio:.4},{hex:'#0000FF',faces:1,ratio:.2},{hex:'#FF0000',region:1,parent:0,faces:2,ratio:.4}]
  groups.splice(0,groups.length,...cols)
  selection.edits=before
  selection.merge([1,2],2)
  selection.restoreFaces(selection.edits)
  assert.deepEqual(Array.from(selection.owner),[1,1,0,1,1])
  assert.ok(since>0)
})

test('precision follows connected texture colors along a stripe, independent of distance', () => {
  // From 0 a long similar stripe continues through 1, 2 and 3. Face 4
  // touches the seed directly and has the same simplified color, but a different tint.
  const labels = [0,0,0,1,0,0]
  const neighbors = Int32Array.from([1,4,-1, 0,2,-1, 1,3,-1, 2,-1,-1, 0,5,-1, 4,-1,-1])
  const raw = Uint8Array.from([100,102,103,104,180,100].flatMap(v => [v,v,v]))
  const groups = [{hex:'#777777'}, {hex:'#888888'}]
  const selection = makeSelection(labels,neighbors,new Float32Array(6),groups,raw)
  const faces = (precision,same) => Array.from(selection.candidate(0,precision,null,'add',same).faces)
  assert.deepEqual(faces(95,true),[0,1,2])
  assert.deepEqual(faces(95,false),[0,1,2,3])
  assert.deepEqual(faces(99,true),[0])
  assert.deepEqual(faces(30,true),[0,1,4,2,5])
  assert.deepEqual(faces(100,false),[0])
})

test('color tolerance limits cumulative drift from the seed', () => {
  const neighbors = Int32Array.of(1,-1,-1, 0,2,-1, 1,3,-1, 2,4,-1, 3,5,-1, 4,-1,-1)
  const raw = Uint8Array.from([10,20,30,40,80,85].flatMap(v => [v,v,v]))
  const s = makeSelection([0,0,0,0,0,0],neighbors,new Float32Array(6),[{hex:'#555555'}],raw)
  const faces = seed => Array.from(s.candidate(seed,80).faces).sort((a,b)=>a-b)
  assert.deepEqual(faces(0),[0,1,2])
  assert.deepEqual(faces(2),[0,1,2,3])
})

test('an angular barrier can be bypassed through a smoother split edge, subject to draft and lock masks', () => {
  const groups = [{hex:'#888888'},{hex:'#999999'}]
  const neighbors = Int32Array.of(1,2,-1, 0,3,-1, 0,-1,-1, 1,-1,-1)
  // Paths 0 → 1 → 3 and 0 → 2 → 3 turn by (20°,60°) and (20°,20°).
  const faceNormals = Float32Array.from([0,-20,20,40].flatMap(deg =>
    [0, Math.sin(deg*Math.PI/180), Math.cos(deg*Math.PI/180)]))
  const s = new LocalSelection([0,0,1,0],neighbors,new Float32Array(4),groups,null,new Uint8Array(12),
    [7,3,10,2],[],null,{faceNormals})
  const draft = new RegionDraft(4,Uint8Array.of(1,1,0,1))
  const faces = op => Array.from(s.surfaceCandidate(0,25,draft,op).faces)
  assert.deepEqual(faces('toggle'),[0,1,2,3])
  assert.deepEqual(faces('subtract'),[0,1])
  draft.add(2,{faces:Uint32Array.of(2)})
  assert.deepEqual(faces('subtract'),[0,1,2,3])
  s.setLocked(1,true)
  assert.deepEqual(faces('toggle'),[0,1])
  assert.equal(s.surfaceCandidate(2,25,draft,'toggle'),null)
})

test('surface angle crosses different paint on a plane and stops at a same-color right angle', () => {
  const geometry = {v:Float32Array.of(0,0,0, 1,0,0, 0,1,0, 1,1,0, 1,0,1),
    f:Uint32Array.of(0,1,2, 2,1,3, 3,1,4, 1,1,1)}
  const neighbors = Int32Array.of(-1,1,-1, 0,2,-1, 1,3,-1, 2,-1,-1)
  const groups = [{hex:'#2D0F0A'},{hex:'#EB7855'}]
  const rgb = Uint8Array.of(45,15,10, 235,120,85, 235,120,85, 235,120,85)
  const s = new LocalSelection([0,1,1,1],neighbors,new Float32Array(4),groups,null,rgb,[],[],null,geometry)
  const faces = (seed,angle) => Array.from(s.surfaceCandidate(seed,angle).faces)
  assert.deepEqual(faces(0,0),[0,1])
  assert.deepEqual(faces(0,89),[0,1])
  assert.deepEqual(faces(2,89),[2])
  assert.deepEqual(faces(0,90),[0,1,2])
  assert.deepEqual(faces(0,180),[0,1,2])
  assert.equal(s.surfaceCandidate(3,180),null)
  assert.deepEqual(Array.from(s.candidate(0,0).faces),[0])
  assert.deepEqual(faces(0,0),[0,1])
})

test('each toggle inverts the full candidate and undo and redo restore its anchor and original membership', () => {
  const draft = new RegionDraft(5,Uint8Array.of(1,1,0,0,0))
  const toggle = (seed,faces) => draft.add(seed,{faces:Uint32Array.from(faces)},'toggle')
  const check = (faces,anchor,changed) => {
    assert.deepEqual(Array.from(draft.faces()),faces)
    assert.equal(draft.anchor,anchor)
    assert.equal(draft.size,faces.length)
    assert.equal(draft.changedFaces,changed)
  }
  toggle(2,[1,2,3])
  check([0,2,3],2,3)
  toggle(2,[0,2,3,4])
  check([4],4,3)
  toggle(4,[4])
  check([],-1,2)
  draft.undo()
  check([4],4,3)
  draft.undo()
  check([0,2,3],2,3)
  draft.undo()
  check([0,1],-1,0)
  draft.redo()
  draft.redo()
  draft.redo()
  check([],-1,2)
  toggle(4,[4])
  check([4],4,3)
})

test('reset restores the entry mask and is one undoable selection change', () => {
  for (const initial of [null, Uint8Array.of(1,0,0,1)]) {
    const draft = new RegionDraft(4,initial)
    const original = initial ? [0,3] : []
    draft.add(1,{faces:Uint32Array.of(1,2)})
    draft.reset()
    assert.deepEqual(Array.from(draft.faces()),original)
    assert.equal(draft.changedFaces,0)
    assert.equal(draft.anchor,-1)
    draft.undo()
    assert.deepEqual(Array.from(draft.faces()),initial ? [0,1,2,3] : [1,2])
    assert.equal(draft.anchor,1)
    draft.redo()
    assert.deepEqual(Array.from(draft.faces()),original)
    draft.add(2,{faces:Uint32Array.of(2)})
    draft.undo()
    assert.equal(draft.changedFaces,0)
    assert.deepEqual(Array.from(draft.faces()),original)
  }
})

test('sample an omitted original color, redefine it, and retain distinct target rows', () => {
  const raw = Uint8Array.of(255,10,80, 210,90,10, 210,90,10)
  const groups = [{hex:'#D25A0A',faces:3,ratio:1}]
  const selection = makeSelection([0,0,0],new Int32Array(9).fill(-1),[.2,.4,.4],groups,raw)
  const draft = new RegionDraft(3)
  draft.add(0,{faces:Uint32Array.of(0)})
  const {id} = selection.saveDraft(draft,null,true)
  assert.equal(groups[id].hex,'#FF0A50')
  selection.redefineColor(id,'#0088FF')
  selection.redefineColor(0,'#FFCC33')
  selection.refreshTarget()
  const visible = () => Array.from(selection.target.ids,i => selection.target.colors[i].hex)
  assert.deepEqual(visible(),['#0088FF','#FFCC33','#FFCC33'])
  assert.equal(selection.payload()[0].sampleFace,0)
  assert.equal(selection.payload()[1].colorRow,id)
  assert.equal(selection.faceHex(0),'#FF0A50')
  selection.remove(id,0)
  selection.refreshTarget()
  assert.deepEqual(visible(),['#FFCC33','#FFCC33','#FFCC33'])
})

test('the original model column measures raw RGB independently of target colors and region edits', () => {
  const s = makeSelection([0,0,0,0],new Int32Array(12).fill(-1),[.25,.25,.25,.25],
    [{hex:'#FFBB00',faces:4,ratio:1}],Uint8Array.of(255,80,0, 255,80,0, 255,84,0, 255,84,0))
  const original = () => s.originalColorSummaries()
  assert.equal(original()[0].colors[0],'#FF5200')
  assert.equal(original()[0].approximate,true)
  const local = s.commit(0,{faces:Uint32Array.of(0,1)},true)
  assert.deepEqual([...original()[local].colors],['#FF5000'])
  s.redefineColor(0,'#000000')
  s.redefineColor(local,'#0000FF')
  assert.equal(original()[0].colors[0],'#FF5200')
  assert.deepEqual([...original()[local].colors],['#FF5000'])
  const edit = new RegionDraft(4,Uint8Array.of(1,1,0,0),local)
  edit.add(2,{faces:Uint32Array.of(2)})
  s.saveDraft(edit)
  assert.deepEqual([...original()[local].colors],['#FF5000','#FF5400'])
  assert.equal(original()[local].count,2)
})

test('color range follows the pointer pane across texture, target and filament boundaries', () => {
  const groups = [{hex:'#F3DFD2',faces:2,ratio:2/3},{hex:'#FF0088',faces:1,ratio:1/3}]
  const s = makeSelection([0,0,1],[1,-1,-1,0,2,-1,1,-1,-1],[1/3,1/3,1/3],groups,
    Uint8Array.from([247,206,52, 243,223,210, 243,223,210]))
  const pick = (pane, same = true, materials, seed = 0) =>
    Array.from(s.candidate(seed,95,null,'add',same,pane,materials)?.faces || [])
  assert.deepEqual(pick('raw'),[0])
  assert.deepEqual(pick('reduced'),[0,1])
  assert.deepEqual(pick('raw'),[0])
  assert.deepEqual(pick('after',true,['#123456','#123456']),[0,1,2])
  assert.deepEqual(pick('after',true,['#123456','#123457']),[0,1])
  assert.deepEqual(pick('after',false,['#123456','#123457']),[0,1,2])
  assert.deepEqual(pick('after',false,['#123456',null],2),[])
})
