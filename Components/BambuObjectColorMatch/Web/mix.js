const mixCopy = {
  allowMix:['启用混色','Enable color mixing'], officialKit:['使用官方混色套装','Use official mixing kit'],
  editMix:['手动调配…','Edit recipe…'], batchPending:['正在匹配单色与混色…','Matching filaments and recipes…'],
  openMix:['添加混色耗材','Add mixed filament'], closeMix:['关闭','Close'],
  mixTarget:['匹配的颜色对象','Target color object'], autoMix:['自动计算配比','Find a recipe'],
  recipeScope:['自动配比范围','Recipe search'], allBases:['全部可用基料','All available bases'], paletteLibrary:['官方 PLA Palette 色卡','Official PLA Palette library'],
  baseFilaments:['基料与配比','Base filaments and ratios'], 
  kitHint:['补齐工程中的青、品红、黄、黑、白五种基料。打印时需装入对应料卷。','Adds missing CMYKW bases to the project. Load the corresponding spools for printing.'],
  addThird:['＋ 添加第三种基料','＋ Add third filament'], removeThird:['移除第三种基料','Remove third filament'],
  createMix:['创建并匹配','Create and assign'], mixPending:['正在计算…','Calculating…'], kitPending:['正在读取官方耗材预设…','Loading official filament presets…'],
  mixInputs:['每种基料至少 10%，合计须为 100%。','Each base needs at least 10%, totaling 100%.'],
  mixBases:['请选择两种或三种同材质、同口径的基料。','Choose two or three compatible base filaments.'],
  noBase:['没有可用基料','No base filament'], ratio:['配比','Ratio'],
  measured:['Studio 官方实测色卡','Studio measured swatch'], interpolated:['Studio 官方插值色卡','Studio interpolated swatch'],
  predicted:['Studio 混色模型预测','Studio pigment model prediction'],
  mixHandoff:['在新 Studio 窗口打开带完整耗材配方的 3MF 工程。','Open a complete 3MF project with filament recipes in a new Studio window.'],
  openMixedProject:['保存并打开混色工程…','Save and open mixed project…'],
  mixedDestination:['目标工程 · 新混色工程','Destination · New mixed project'],
}
let mixWorkspace = false, kitWorkspace = false, mixBusy = false
let manualChoices = new WeakSet()
const mixedFilaments = (() => {
  let serial = 0, timer, pending = '', parts = [], weights = [], valid = false
  let batchToken = 0, applied = false, previousMode = false, beforeChange = null
  const item = id => filaments.find(f => f.id === id)
  const base = () => filaments.filter(f => f.mixFamily)
  const candidates = i => base().filter(f => !i || f.mixFamily === item(parts[0])?.mixFamily)
  function close() {
    if (!$('mixDialog').open) return
    clearTimeout(timer)
    serial++
    pending = ''
    $('mixDialog').close()
    native('cancelMix')
  }
  function controls() {
    $('createMix').disabled = !valid || !!pending
    $('autoMix').disabled = !base().length
    $('thirdMix').disabled = parts.length < 3 && candidates(1).length < 3
  }
  function request(op) {
    clearTimeout(timer)
    const i = Number($('mixTarget').value)
    if (!groups[i] || groups[i].locked) return
    pending = op
    valid = false
    $('mixMessage').textContent = t('mixPending')
    controls()
    native('mix',{op, token:++serial, palette:paletteID, group:groupID, target:groups[i].hex, scope:$('recipeScope').value, slots:parts, ratios:weights})
  }
  let manualTarget = null
  function plan({kit = false, manual = null} = {}) {
    if (mixBusy || !paletteID || !groupID || !groups.length || step !== 2) return
    beforeChange = null
    if (kit || manual || $('allowMix').checked !== previousMode) {
      beforeChange = objectState()
      beforeChange.mixing = previousMode
    }
    if (kit) $('allowMix').checked = true
    const enabled = $('allowMix').checked
    manualTarget = manual?.index ?? null
    batchToken = ++serial
    mixBusy = true
    err = false
    msg = t(kit ? 'kitPending' : 'batchPending')
    const targets = groups.map((g, i) => {
      const target = {hex:g.hex, area:g.ratio}
      if (g.locked) target.protect = true
      if (g.locked || manualChoices.has(g) || (restored && manual)) target.pinned = choices[i]
      return target
    })
    rows()
    native('mix', {op:'batch', token:batchToken, palette:paletteID, group:groupID,
                   enabled, targets, kit, manual})
  }
  function invalidate() {
    batchToken = 0
    manualTarget = null
    beforeChange = null
    previousMode = false
    mixBusy = applied = false
    manualChoices = new WeakSet()
  }
  function ensure() {
    if (!applied && ($('allowMix').checked || filaments.some(f=>f.automaticMix))) plan()
  }
  function restoreMode(enabled) { applied = true; previousMode = enabled }
  function restoredMapping() {
    const hasMix = choices.some(id=>item(id)?.mixed)
    $('allowMix').checked = previousMode = hasMix
    applied = true
  }
  function discardUnused() {
    if (filaments.some(f=>f.automaticMix && !choices.includes(f.id))) plan()
  }
  function receivePlan(m) {
    if (!mixBusy || m.token !== batchToken) return
    mixBusy = false
    if (m.error) {
      $('allowMix').checked = previousMode
      msg = m.error; err = true
    } else {
      applied = true
      previousMode = $('allowMix').checked
      kitWorkspace ||= m.kitAdded
      mixWorkspace = kitWorkspace || m.derived
      $('recipeScope').value = m.scope
      if (m.changed) { paletteID = m.id; filaments = m.items }
      const edited = choices.some((id,i)=>id !== m.mapping[i])
      choices = m.mapping
      manualChoices = new WeakSet(groups.filter((g,i)=>m.pinned[i] && (!g.locked || manualChoices.has(g))))
      if (manualTarget !== null) applyMaterialCoverage(manualTarget)
      if (beforeChange) recordObjectChange(beforeChange)
      if (edited || m.changed) { native('dirty',{value:true}); result = ''; restored = false }
      msg = ''; err = false
    }
    beforeChange = null
    rows()
  }
  function lines() {
    const nodes = parts.map((id,i) => {
      const row=document.createElement('div'), pick=document.createElement('select'), number=document.createElement('input')
      row.className='mixPart'
      pick.setAttribute('aria-label',t('baseFilaments')+' '+(i+1))
      for(const f of candidates(i)) {
        if (parts.includes(f.id) && f.id !== id && i !== 0) continue
        pick.add(new Option(f.id+' · '+f.name.split(' @')[0]+' · '+filamentPicker.colorLabel(f),f.id))
      }
      if (!id) pick.add(new Option(t('noBase'),0))
      pick.value=String(id)
      pick.onchange=()=>{
        parts[i]=Number(pick.value)
        if (i===0) fillBases()
        lines()
        preview()
      }
      number.type='number'; number.min=10; number.max=90; number.step=1; number.value=weights[i]
      number.setAttribute('aria-label',t('ratio')+' '+(i+1))
      number.oninput=()=>{
        weights[i]=number.valueAsNumber
        if(parts.length===2 && Number.isInteger(weights[i]) && weights[i]>=10 && weights[i]<=90) {
          weights[1-i]=100-weights[i]
          $('mixParts').querySelectorAll('input')[1-i].value=weights[1-i]
        }
        preview()
      }
      row.append(swatch(item(id)?.hex),pick,number,document.createTextNode('%'))
      return row
    })
    $('mixParts').replaceChildren(...nodes)
    $('thirdMix').textContent=t(parts.length===3?'removeThird':'addThird')
    controls()
  }
  function fillBases() {
    for(let i=1;i<parts.length;i++) {
      const options=candidates(i).filter(f=>!parts.slice(0,i).includes(f.id))
      if(!options.some(f=>f.id===parts[i])) parts[i]=options[0]?.id || 0
    }
  }
  function preview() {
    clearTimeout(timer); serial++; pending=''; valid=false
    $('mixHex').textContent='—'; $('mixMethod').textContent=''; $('mixChip').style.background='transparent'
    const complete=parts.every(id=>id && item(id)?.mixFamily===item(parts[0])?.mixFamily) && new Set(parts).size===parts.length
    const total=weights.every(n=>Number.isInteger(n)&&n>=10) && weights.reduce((a,b)=>a+b,0)===100
    $('mixMessage').textContent=!complete?t('mixBases'):!total?t('mixInputs'):''
    controls()
    if(complete && total) timer=setTimeout(()=>request('preview'),100)
  }
  function targetChanged() {
    $('mixGoalChip').style.background=groups[Number($('mixTarget').value)].hex
    const assigned = item(choices[Number($('mixTarget').value)])
    if (assigned?.mixed && assigned.components && assigned.ratios) {
      parts = assigned.components.split(',').map(Number)
      weights = assigned.ratios.split(',').map(v=>Math.round(100*Number(v)))
      lines(); preview()
    } else request('auto')
  }
  function open() {
    const select=$('mixTarget'); select.replaceChildren()
    const eligible = g => g && !g.locked && (g.faces > 0 || !g.region)
    groups.forEach((g,i)=>{ if (eligible(g)) select.add(new Option((i+1)+' · '+sourceLabel(g),i)) })
    if (eligible(groups[selected])) select.value=String(selected)
    if(!select.options.length) return
    parts=[base()[0]?.id || 0,0]; weights=[50,50]; fillBases()
    $('mixHex').textContent='—'; $('mixMethod').textContent=''; $('mixChip').style.background='transparent'
    $('mixDialog').showModal(); lines(); targetChanged()
  }
  function receive(m) {
    if (!$('mixDialog').open || m.token!==serial) return
    pending=''; valid=false
    if(m.error) { $('mixMessage').textContent=m.error;controls();return }
    parts=m.slots; weights=m.ratios;valid=true
    $('mixChip').style.background=m.hex; $('mixHex').textContent=colorName(m.hex,en)+' · '+m.hex
    $('mixMethod').textContent=t(m.method); $('mixMessage').textContent=''
    lines()
  }
  function bind() {
    $('openMix').onclick=open
    $('closeMix').onclick=()=>close()
    $('mixDialog').oncancel=e=>{e.preventDefault();close()}
    $('autoMix').onclick=()=>request('auto')
    $('allowMix').onchange=()=>plan()
    $('loadKit').onclick=()=>plan({kit:true})
    $('mixTarget').onchange=targetChanged
    $('recipeScope').onchange=()=>request('auto')
    $('thirdMix').onclick=()=>{
      if(parts.length===2){parts.push(0); weights=[40,30,30];fillBases()}
      else {parts.pop();weights=[50,50]}
      lines();preview()
    }
    $('createMix').onclick=()=>{
      if (!valid) return
      const manual = {index:Number($('mixTarget').value), slots:parts.slice(), ratios:weights.slice()}
      close()
      confirmMaterial(manual.index,() => plan({manual}))
    }
  }
  return {bind,receive,close,plan,invalidate,ensure,restoreMode,restoredMapping,discardUnused,receivePlan}
})()
