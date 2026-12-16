const test = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const vm = require('node:vm')
const source = name => fs.readFileSync(path.join(__dirname,'../Web',name),'utf8')
const {sampleCurve, toPair, toTransition} = vm.runInNewContext(source('gradient-editor.js')+
  '\n;({sampleCurve:gradientCurveSampler,toPair:gradientPairFromTransition,toTransition:gradientTransitionFromPair})')
const close = (actual,expected) => assert.ok(Math.abs(actual-expected) < 1e-10,actual+' ≠ '+expected)

test('linear and plateau gradient segments use Studio height and ratio coordinates', () => {
  const linear = sampleCurve([[0,.9],[1,.1]])
  close(linear(.25),.7)
  close(linear(.75),.3)
  const curve = sampleCurve([[0,.2],[.25,.5],[.6,.5],[1,.8]])
  close(curve(.125),.3875)
  close(curve(.4),.5)
  close(curve(.8),.6125)
})

test('imported tangent overrides apply to the correct end and clamp at printable ratios', () => {
  const eased = sampleCurve([[0,.1,null,0],[1,.9,0,null]])
  close(eased(.25),.225)
  close(eased(.75),.775)
  const extreme = sampleCurve([[0,.5,null,10],[1,.5,-10,null]])
  close(extreme(.5),.9)
  const linear = sampleCurve([[.2,.3],[.8,.7]])
  close(linear(0),.3)
  close(linear(1),.7)
})

test('each interval uses native two-color ratios in either component order', () => {
  const points = [[0,.8],[.25,.65],[.6,.35],[1,.2]]
  const curve = [[0,.2],[.25,.35],[.6,.65],[1,.8]]
  for (const pair of [points, points.map(([x,y])=>[x,1-y])]) {
    assert.deepEqual(Array.from(toTransition(pair), p => [...p]), curve)
  }
  const pair = toPair(curve)
  assert.deepEqual([...pair.range],[.8,.2])
  assert.deepEqual(pair.points.map(p=>[...p]),points)
  for (let i=0;i<=100;i++) close(sampleCurve(pair.points)(i/100),1-sampleCurve(curve)(i/100))
  assert.deepEqual([...toPair([]).range],[1,0])
  close(sampleCurve(toPair([]).points)(.25),.75)
  assert.deepEqual(Array.from(toTransition([[0,.7],[1,.4]]), p=>[...p]),[[0,.3],[1,.6]])
  assert.equal(toTransition([[0,1],[1,0]]).length,0)
  assert.deepEqual(Array.from(toTransition([[0,.9],[1,.1]]), p=>[...p]),[[0,.1],[1,.9]])
})

test('linear ranges preserve mixed endpoints and custom curves retain pure ends', () => {
  const linear = sampleCurve([[0,.0025],[1,.9975]])
  for (const x of [0,.01,.5,.99,1]) close(linear(x),.0025+.995*x)
  assert.deepEqual([...toPair([[0,.0025],[1,.9975]]).range],[.9975,.0025])
  const custom = sampleCurve([[0,1],[.4,.71],[1,0]])
  close(custom(0),1)
  close(custom(.4),.71)
  close(custom(1),0)
})

test('filament picker uses the actual gradient endpoints and physical slots in either language', () => {
  const document = {documentElement:{lang:'zh-CN'},addEventListener() {}}
  const picker = vm.runInNewContext(source('filament-picker.js')+'\n;filamentPicker',
    {document,window:{addEventListener() {}}})
  const gradient = {range:[.9,.1],points:[[0,.2],[.5,.9],[1,.7]],perPart:true}
  const spool = {id:3,name:'PLA',hex:'#444444',components:'1,2',ratios:'.5,.5',mixed:true,gradient}
  assert.equal(picker.colorLabel(spool),'渐变耗材 · #1 + #2 · #1 20% → 70%')
  document.documentElement.lang='en'
  gradient.points=[]
  assert.equal(picker.colorLabel(spool),'Gradient · #1 + #2 · #1 90% → 10%')
  assert.equal(picker.gradientFill(['#101010','#EFEFEF']),'linear-gradient(to top,#101010,#EFEFEF)')
})

test('multi-color preview eases into both stops and accepts the full range of ratios', () => {
  const smooth = sampleCurve([[0,0],[1,1]],true)
  close(smooth(.25),.15625)
  close(smooth(.75),.84375)
  const custom = sampleCurve([[0,.02],[.4,.05],[1,.88]],true)
  close(custom(0),.02)
  close(custom(.4),.05)
  close(custom(1),.88)
  close(sampleCurve([[0,0],[1,1]])(.25),.25)
})
