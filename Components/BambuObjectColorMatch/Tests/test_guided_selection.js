const test = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const vm = require('node:vm')
const code = ['local-selection.js','guided-selection.js'].map(name =>
  fs.readFileSync(path.join(__dirname,'../Web',name),'utf8')).join('\n')
const {LocalSelection,GuideMarks,guidedFaces} = vm.runInNewContext(code+'\n;({LocalSelection,GuideMarks,guidedFaces})')

function strip(count, colors) {
  const v = [], f = [], edges = new Int32Array(count*3).fill(-1)
  for (let i=0;i<count;i++) {
    v.push(i,0,0, i+1,0,0, i,1,0)
    f.push(3*i,3*i+1,3*i+2)
    if (i) { edges[i*3] = i-1; edges[(i-1)*3+1] = i }
  }
  const rgb = Uint8Array.from(Array.from({length:count},(_,i)=>Array(3).fill(colors?.[i] || 0)).flat())
  return new LocalSelection(new Uint8Array(count),edges,new Float32Array(count),[{hex:'#AAAAAA'}],null,rgb,[],[],null,
    {v:Float32Array.from(v),f:Uint32Array.from(f)})
}
function solve(s, entries, radius) {
  const solver = guidedFaces(s,new Map(entries),radius)
  let result
  do { result = solver.next() } while (!result.done)
  return Array.from(result.value).sort((a,b)=>a-b)
}
test('strokes compete along the surface and protection wins ties',()=>{
  const s = strip(7)
  assert.deepEqual(solve(s,[[0,1],[6,2]],10),[0,1,2])
  assert.deepEqual(solve(s,[[6,2],[0,1]],10),[0,1,2])
  assert.deepEqual(solve(s,[[0,1]],2.1),[0,1,2])
  assert.deepEqual(solve(s,[[3,2]],20),[])
})
test('colors, folds, exclusions, splits and disconnected walls bound the preview',()=>{
  const s = strip(6,[0,0,180,180,180,180])
  assert.deepEqual(solve(s,[[0,1]],3),[0,1])
  s.rgb.fill(0)
  s.geometry.f.set([7,6,8],6)
  assert.deepEqual(solve(s,[[0,1]],3),[0,1])
  const t = strip(6)
  t.neighbors[4] = t.neighbors[6] = -1
  assert.deepEqual(solve(t,[[0,1]],10),[0,1])
  t.splitNeighbors.set(4,[2]); t.splitNeighbors.set(6,[1])
  assert.deepEqual(solve(t,[[0,1]],10),[0,1,2,3,4,5])
  t.rgb[6] = 255
  t.setExclusions(new Set(),new Set([0xff0000]))
  assert.deepEqual(solve(t,[[0,1],[2,1]],10),[0,1])
})
test('switching the sign of a stroke is cancellable and undoable',()=>{
  const g = new GuideMarks()
  g.begin(1); g.paint(3); g.paint(3); g.end(false)
  g.begin(2); g.paint(3); g.paint(7); g.end(true)
  assert.deepEqual(Array.from(g.faces,([face,label])=>[face,label]),[[3,1]])
  g.begin(2); g.paint(3); g.paint(7); g.end(false)
  g.undo(); assert.deepEqual(Array.from(g.faces,([face,label])=>[face,label]),[[3,1]])
  g.redo(); assert.deepEqual(Array.from(g.faces,([face,label])=>[face,label]),[[3,2],[7,2]])
})
