const mixCopy = {
  allowMix:['启用混色','Enable color mixing'], officialKit:['使用官方混色套装','Use official mixing kit'],
  enableMixTitle:['启用混色后，是否进行自动匹配？','Match colors automatically when enabling mixing?'],
  enableMixMessage:['自动匹配会为可重新匹配的颜色对象比较单色和混色。仅启用会保留当前分配，你可以手动选择或创建混色耗材。','Automatic matching compares solid and mixed filaments for eligible color objects. Enable only keeps current assignments and lets you select or create mixed filaments.'],
  enableAndMatch:['启用并进行自动匹配','Enable and match automatically'], enableOnly:['仅启用','Enable only'],
  editMix:['手动调配…','Edit recipe…'], batchPending:['正在匹配单色与混色…','Matching filaments and recipes…'],
  openMix:['添加混色耗材','Add mixed filament'], closeMix:['关闭','Close'],
  openGradient:['添加混色渐变耗材','Add gradient mixed filament'], editGradient:['编辑渐变配方','Edit gradient recipe'],
  saveGradient:['保存并匹配','Save and assign'], gradientRatio:['配比','ratio'],
  gradientPair:['双色渐变','Two colors'], gradientMulti:['多色渐变','Multi-color'],
  gradientBetaHint:['多色渐变目前为实验功能。受拓竹官方切片算法限制，实际渐变效果可能不稳定，请按需尝试。','Multi-color gradients are experimental. Results may vary due to limitations in Bambu Studio’s slicing algorithm. Try this mode as needed.'],
  gradientRatioHint:['默认两端为纯色。拖动端点或输入 0%–100% 调整配比。','Both ends default to solid colors. Drag an endpoint or enter a ratio from 0% to 100%.'],
  gradientHeightAxis:['高度位置','Height'], gradientRatioAxis:['颜色比例','Color ratio'],
  gradientSolid:['纯色区间','Solid interval'],
  gradientPureEnds:['两端纯色','Solid ends'],
  gradientSolidHint:['两端使用同一耗材，整个区间保持单色。更换一端颜色即可编辑渐变。','Both stops use the same filament. The interval stays solid. Change either stop to edit a gradient.'],
  gradientAllSolid:['所有色标相同，将直接匹配该耗材。','All stops match. This filament will be assigned directly.'],
  gradientCurve:['渐变曲线','Gradient curve'], gradientReverse:['反转方向','Reverse direction'], gradientLinear:['恢复默认渐变','Reset gradient'],
  gradientAddPoint:['添加控制点','Add point'], gradientRemovePoint:['删除控制点','Remove point'],
  gradientBottom:['底部','Bottom'], gradientTop:['顶部','Top'], gradientHeight:['打印高度','Print height'],
  gradientScope:['高度范围','Height range'], gradientWhole:['整个对象','Whole object'], gradientPart:['各零件独立渐变','Each part independently'],
  gradientCurveHelp:['左右拖动调配比。点击曲线加点，右键删除。中间点可上下调高度，比例范围为 10%–90%。','Drag horizontally to change ratios. Click to add a point, right-click to remove it. Drag interior points vertically for height. Their ratios span 10%–90%.'],
  gradientMultiHelp:['左右拖动端点调配比。点击曲线加点，右键删除。每层按曲线选取混色配比。','Drag endpoints horizontally to adjust ratios. Click the curve to add points or right-click to remove them. Each layer uses a mix selected from this curve.'],
  gradientOrder:['颜色与打印高度','Colors and print heights'], gradientAddColor:['添加颜色','Add color'],
  gradientQuantile:['高度分位','Height (0–100)'], gradientEven:['平均分布','Space evenly'],
  gradientMove:['拖动颜色排序，也可按上下方向键移动','Drag to reorder or use the up and down arrows'],
  gradientDragHint:['悬停在色条上，拖动抓手调整区间。拖动颜色行可换序。','Hover over the color bar and drag a handle to resize an interval. Drag a color to reorder it.'],
  gradientSliceHint:['Studio 的“准备”页显示各混色档位。切片后在“预览”页按耗材查看实际走线。','Prepare shows individual mix levels. After slicing, choose Filament in Preview to inspect the toolpaths.'],
  gradientRemoveColor:['移除颜色','Remove color'], gradientStop:['颜色','Color'],
  gradientSegment:['区间','Interval'], gradientSmooth:['恢复默认渐变','Reset gradient'],
  gradientPickInterval:['点击色条选择区间','Click the color bar to select an interval'],
  gradientRemoveConflict:['切换到双色渐变需要两种不同的耗材。','Two-color mode requires two different filaments.'],
  gradientHeightsInvalid:['中间颜色的高度必须在相邻两色之间。','Each intermediate height must be between its neighbors.'],
  gradientPreview:['底部至顶部的渐变预览','Bottom-to-top gradient preview'], gradientBases:['需要两种同材质、同口径的非支撑基料。','Two compatible non-support base filaments are required.'],
  addPhysical:['添加耗材','Add filament'], regenerate:['重新生成','Regenerate'], regenerateAll:['重新生成混色','Regenerate mixes'],
  presetSystem:['系统耗材','System filaments'], presetUser:['自定义耗材','Custom filaments'],
  vendor:['品牌','Vendor'], anyVendor:['全部品牌','All vendors'], presetSearch:['搜索预设','Search presets'],
  preset:['耗材预设','Filament preset'], swatches:['耗材色卡','Filament swatches'],
  noPresets:['没有符合条件的耗材预设','No matching filament presets'],
  addAndAssign:['添加并匹配','Add and assign'],
  mixTarget:['匹配的颜色对象','Target color object'], autoMix:['自动选基料和配比','Find bases and ratios'],
  recipeScope:['自动配比范围','Recipe search'], allBases:['全部可用基料','All available bases'], paletteLibrary:['官方 PLA Palette 色卡','Official PLA Palette library'],
  baseFilaments:['基料与配比','Base filaments and ratios'], 
  kitHint:['补齐项目中的青、品红、黄、黑、白五种基料。打印时需装入对应料卷。','Adds missing CMYKW bases to the project. Load the corresponding spools for printing.'],
  addThird:['手动添加第三种基料','Add a third base manually'], removeThird:['手动移除第三种基料','Remove third base manually'],
  twoBases:['两种基料','2 bases'], threeBases:['三种基料','3 bases'],
  autoChoice:['自动推荐：','Recommended: '], colorDifference:['与目标色差','Target difference'],
  visibleDifference:['与目标色仍有明显差异','Noticeable difference from target'],
  createMix:['创建并匹配','Create and assign'], mixPending:['正在计算…','Calculating…'], kitPending:['正在读取官方耗材预设…','Loading official filament presets…'],
  mixInputs:['每种基料至少 10%，合计须为 100%。','Each base needs at least 10%, totaling 100%.'],
  mixTriangleHelp:['拖动圆点或用方向键调整，各基料至少 10%。','Drag the point or use the arrow keys. Each base needs at least 10%.'],
  mixBases:['请选择两种或三种同材质、同口径的基料。','Choose two or three compatible base filaments.'],
  noBase:['没有可用基料','No base filament'], ratio:['配比','Ratio'],
  measured:['Studio 官方实测色卡','Studio measured swatch'], interpolated:['Studio 官方插值色卡','Studio interpolated swatch'],
  predicted:['Studio 混色模型预测','Studio pigment model prediction'],
  mixHandoff:['在新 Studio 窗口打开带完整耗材配置的 3MF 项目。','Open a complete 3MF project with its filament settings in a new Studio window.'],
  openMixedProject:['保存并打开配色项目…','Save and open color project…'],
  mixedDestination:['目标项目 · 新配色项目','Destination · New color project'],
}
let mixWorkspace = false, extendedPalette = false, mixBusy = false
let manualChoices = new WeakSet()
const mixedFilaments = (() => {
  let serial = 0, timer, pending = '', parts = [], weights = [], valid = false
  let batch = null
  const item = id => filaments.find(f => f.id === id)
  const base = () => filaments.filter(f => f.mixFamily && !f.mixed && !f.support)
  function candidates(i) {
    const available = base()
    if (i) return available.filter(f => f.mixFamily === item(parts[0])?.mixFamily)
    const counts = new Map()
    for (const f of available) counts.set(f.mixFamily, (counts.get(f.mixFamily) || 0) + 1)
    return available.filter(f => counts.get(f.mixFamily) >= parts.length)
  }
  function close() {
    if (!$('mixDialog').open) return
    filamentPicker.close()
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
    native('mix',{op, token:++serial, palette:paletteID, group:groupID, target:matchingTargetHex(groups[i]), scope:$('recipeScope').value, slots:parts, ratios:weights})
  }
  function plan({enabled = $('allowMix').checked, kit = false, manual = null, physical = null, assignment = null, rematch = false} = {}) {
    if (mixBusy || !paletteID || !groupID || !groups.length || step !== 2 || (manual && !enabled)) return
    const before = objectState()
    if (enabled && !before.mixing && !kit && !rematch) {
      $('allowMix').checked = true
      recordObjectChange(before)
      rows()
      return
    }
    const editedRow = manual?.index ?? physical?.index ?? assignment?.index ?? null
    const targets = groups.map((g, i) => {
      const target = {hex:matchingTargetHex(g), area:g.ratio}
      if (g.locked) target.protect = true
      if (assignment && i === editedRow) target.pinned = assignment.slot
      else if (g.locked || manualChoices.has(g)) target.pinned = choices[i]
      else if (!rematch && i !== editedRow) target.keep = choices[i]
      return target
    })
    batch = {token:++serial, before, editedRow, enabled}
    mixBusy = true
    err = false
    msg = t(kit ? 'kitPending' : 'batchPending')
    rows()
    native('mix', {op:'batch', token:batch.token, palette:paletteID, group:groupID,
                   enabled, targets, kit, manual, physical, rematch, scope:$('recipeScope').value})
  }
  function askToEnable(kit) {
    const dialog = $('enableMixDialog')
    if (dialog.open || mixBusy) return
    const palette = paletteID, group = groupID
    dialog.returnValue = ''
    dialog.onclose = () => {
      if (palette !== paletteID || group !== groupID || !['match','enable'].includes(dialog.returnValue)) return
      plan({enabled:true, kit, rematch:dialog.returnValue === 'match'})
    }
    dialog.showModal()
  }
  function invalidate(retainAssignments = false) {
    const dialog = $('enableMixDialog')
    dialog.onclose = null
    if (dialog.open) dialog.close()
    if (batch) native('cancelMix')
    batch = null
    mixBusy = false
    physicalFilaments.close()
    gradientEditor.close()
    if (!retainAssignments) {
      manualChoices = new WeakSet()
      $('recipeScope').value = 'all'
    }
  }
  function restoredMapping() {
    $('allowMix').checked = choices.some(id=>item(id)?.mixed)
  }
  function receivePlan(m) {
    if (!batch || m.token !== batch.token) return
    const {before, editedRow, enabled} = batch
    batch = null
    mixBusy = false
    if (m.error) {
      msg = m.error; err = true
    } else {
      $('allowMix').checked = enabled
      extendedPalette ||= m.kitAdded || m.filamentAdded
      mixWorkspace = extendedPalette || m.derived
      if (m.changed) { paletteID = m.id; filaments = m.items }
      const edited = choices.some((id,i)=>id !== m.mapping[i])
      choices = m.mapping
      manualChoices = new WeakSet(groups.filter((g,i)=>m.pinned[i] && (!g.locked || manualChoices.has(g))))
      if (editedRow !== null && objectEntry) applyMaterialCoverage(editedRow)
      if (edited || m.changed || editedRow !== null || before.mixing !== enabled) {
        recordObjectChange(before)
        restored = false
      }
      msg = ''; err = false
    }
    rows()
  }
  function paintTriangle(colors) {
    const canvas = $('mixTriangle').querySelector('canvas')
    const ctx = canvas.getContext('2d')
    const {width, height} = canvas
    const pixels = ctx.createImageData(width, height)
    const channels = colors.map(hex => [1,3,5].map(i => parseInt(hex.slice(i,i+2),16)))
    for (let y = 0; y < height; y++) {
      const top = 1 - (y + 0.5) / height
      for (let x = 0; x < width; x++) {
        const right = (x + 0.5) / width - top / 2
        const left = 1 - top - right
        if (left < 0 || right < 0) continue
        const offset = 4 * (y * width + x)
        for (let c = 0; c < 3; c++)
          pixels.data[offset+c] = top*channels[0][c] + left*channels[1][c] + right*channels[2][c]
        pixels.data[offset+3] = 255
      }
    }
    ctx.putImageData(pixels,0,0)
  }
  function ratioLabels() {
    const labels = parts.map((id,i) => '#' + (id || '—') + ' · ' + weights[i] + '%')
    const pair = parts.length === 2
    const captions = $(pair ? 'mixPair' : 'mixTriple').querySelectorAll('.mixEnds span, .mixApex')
    captions.forEach((span,i) => { span.textContent = labels[i] })
    if (pair) {
      const slider = $('mixSlider')
      slider.value = weights[1]
      slider.setAttribute('aria-label',t('ratio') + ' #' + (parts[1] || '—'))
      slider.setAttribute('aria-valuetext',labels.join(', '))
    } else {
      // Each corner represents the most that base can contribute (80%).
      const top = (weights[0] - 10) / 70, right = (weights[2] - 10) / 70
      $('mixPoint').style.left = (right + top/2)*100 + '%'
      $('mixPoint').style.top = (1 - top)*100 + '%'
      $('mixTriangle').setAttribute('aria-label',t('ratio') + ' ' + labels.join(', '))
    }
  }
  function setWeights(next) {
    if (next.every((value,i) => value === weights[i])) return
    weights = next
    ratioLabels()
    preview()
  }
  function bindRatios() {
    const slider = $('mixSlider'), field = $('mixTriangle')
    slider.oninput = () => setWeights([100 - slider.valueAsNumber, slider.valueAsNumber])
    function move(e) {
      const rect = field.getBoundingClientRect()
      const top = Math.max(0,Math.min(1,1 - (e.clientY - rect.top)/rect.height))
      const right = (e.clientX - rect.left)/rect.width - top/2
      const a = Math.round(top*70)
      const c = Math.max(0,Math.min(70-a,Math.round(right*70)))
      setWeights([10+a,80-a-c,10+c])
    }
    field.onpointerdown = e => {
      if (!e.isPrimary || e.button !== 0) return
      e.preventDefault()
      field.focus({preventScroll:true})
      field.setPointerCapture(e.pointerId)
      move(e)
    }
    field.onpointermove = e => { if (field.hasPointerCapture(e.pointerId)) move(e) }
    field.onkeydown = e => {
      if (!['ArrowUp','ArrowDown','ArrowLeft','ArrowRight'].includes(e.key)) return
      e.preventDefault()
      const [a,b,c] = weights
      const step = e.shiftKey ? 5 : 1
      if (e.key === 'ArrowLeft' || e.key === 'ArrowRight') {
        const delta = e.key === 'ArrowLeft' ? -Math.min(step,c-10) : Math.min(step,b-10)
        setWeights([a,b-delta,c+delta])
      } else {
        const nextA = Math.max(10,Math.min(80,a + (e.key === 'ArrowUp' ? step : -step)))
        const free = 80-nextA
        const nextB = 10 + Math.round(free*(a === 80 ? 0.5 : (b-10)/(80-a)))
        setWeights([nextA,nextB,100-nextA-nextB])
      }
    }
  }
  function lines() {
    filamentPicker.close()
    const list = $('mixParts')
    list.replaceChildren()
    parts.forEach((id,i) => {
      const row = document.createElement('div'), pick = document.createElement('select')
      row.className = 'mixPart'
      pick.setAttribute('aria-label',t('baseFilaments')+' '+(i+1))
      const options = candidates(i).filter(f => i === 0 || f.id === id || !parts.includes(f.id))
      for (const f of options) pick.add(new Option('#'+f.id+' · '+f.name+' · '+filamentPicker.colorLabel(f), f.id))
      if (!id) pick.add(new Option(t('noBase'),0))
      pick.disabled = !options.length
      pick.value = String(id)
      row.append(pick)
      list.append(row)
      filamentPicker.sync(pick,options)
      pick.onchange = () => {
        parts[i] = Number(pick.value)
        if (i === 0) fillBases()
        lines()
        list.querySelectorAll('.fp-trigger')[i].focus({preventScroll:true})
        preview()
      }
    })
    const colors = parts.map(id => item(id)?.hex || '#dddddd')
    const pair = parts.length === 2
    $('mixPair').hidden = !pair
    $('mixTriple').hidden = pair
    if (pair) {
      $('mixSlider').style.setProperty('--mix-left',colors[0])
      $('mixSlider').style.setProperty('--mix-right',colors[1])
    } else paintTriangle(colors)
    ratioLabels()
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
  function assignedRecipe(assigned) {
    if (!assigned?.mixed || !assigned.components || !assigned.ratios) return null
    const slots = assigned.components.split(',').map(Number)
    const raw = assigned.ratios.split(',').map(v => 100 * Number(v))
    const family = item(slots[0])?.mixFamily
    if (![2,3].includes(slots.length) || new Set(slots).size !== slots.length ||
        !family || !slots.every(id => base().some(f => f.id === id && f.mixFamily === family)) ||
        raw.length !== slots.length || !raw.every(n => Number.isFinite(n) && n >= 10) ||
        Math.abs(raw.reduce((a,b) => a+b,0) - 100) > 0.05) return null
    // Studio projects can contain fractional percentages. Retain their
    // proportions to the nearest percent while keeping the editable sum at 100.
    const ratios = raw.map(Math.floor)
    const remainders = ratios.map((n,i) => i).sort((a,b) => (raw[b]-ratios[b]) - (raw[a]-ratios[a]))
    const remaining = 100 - ratios.reduce((a,b) => a+b,0)
    for (const i of remainders.slice(0,remaining)) ratios[i]++
    return {slots,ratios}
  }
  function targetChanged() {
    const index = Number($('mixTarget').value)
    $('mixGoalChip').style.background = matchingTargetHex(groups[index])
    if (item(choices[index])?.gradient) {
      close()
      gradientEditor.open(index, true)
      return
    }
    const assigned = assignedRecipe(item(choices[index]))
    if (!assigned) {request('auto'); return}
    parts = assigned.slots; weights = assigned.ratios
    lines(); preview()
  }
  function open(index = null) {
    if (!$('allowMix').checked || mixBusy) return
    const select=$('mixTarget'); select.replaceChildren()
    const eligible = g => g && !g.locked && (g.faces > 0 || !g.region)
    groups.forEach((g,i)=>{ if (eligible(g)) select.add(new Option((i+1)+' · '+matchingTargetLabel(g),i)) })
    const row = index ?? selected
    if (eligible(groups[row])) select.value=String(row)
    select.disabled = index !== null
    if(!select.options.length) return
    parts=[0,0]; parts[0]=candidates(0)[0]?.id || 0; weights=[50,50]; fillBases()
    $('mixHex').textContent='—'; $('mixMethod').textContent=''; $('mixChip').style.background='transparent'
    $('mixDialog').showModal(); lines()
    if (index === null) targetChanged()
    else {
      $('mixGoalChip').style.background=matchingTargetHex(groups[index])
      request('auto')
    }
  }
  function receive(m) {
    if (!$('mixDialog').open || m.token!==serial) return
    pending=''; valid=false
    if(m.error) { $('mixMessage').textContent=m.error;controls();return }
    const basesChanged = m.slots.length !== parts.length || m.slots.some((id,i) => parts[i] !== id)
    parts=m.slots; weights=m.ratios;valid=true
    $('mixChip').style.background=m.hex; $('mixHex').textContent=colorName(m.hex,en)+' · '+m.hex
    $('mixMethod').textContent=t(m.method)
    const countLabel = n => t(n === 2 ? 'twoBases' : 'threeBases')
    const details = []
    if (m.byCount) {
      details.push(t('autoChoice') + countLabel(parts.length))
      const comparisons = Object.entries(m.byCount).map(([n,value]) => countLabel(Number(n)) + ' ΔE₀₀ ' + value.toFixed(1))
      details.push(comparisons.join(' / '))
    } else if (Number.isFinite(m.deltaE)) {
      details.push(t('colorDifference') + ' ΔE₀₀ ' + m.deltaE.toFixed(1))
    }
    if (m.deltaE >= 5) details.push(t('visibleDifference'))
    $('mixMessage').textContent=details.join(' · ')
    if (basesChanged) lines()
    else {ratioLabels(); controls()}
  }
  function bind() {
    bindRatios()
    gradientEditor.bind()
    $('openMix').onclick=()=>open()
    $('regenerateMix').onclick=()=>plan({rematch:true})
    $('closeMix').onclick=()=>close()
    $('mixDialog').oncancel=e=>{e.preventDefault();close()}
    $('autoMix').onclick=()=>request('auto')
    $('allowMix').onchange=()=>{
      const enabling = $('allowMix').checked
      $('allowMix').checked = !enabling
      if (enabling) askToEnable(false)
      else plan({enabled:false})
    }
    $('loadKit').onclick=()=> $('allowMix').checked ? plan({kit:true}) : askToEnable(true)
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
  function requestCatalog() {
    const token = ++serial
    native('mix',{op:'catalog',token,palette:paletteID,group:groupID})
    return token
  }
  function requestGradientColors(index, slots, chain) {
    const token = ++serial
    native('mix',{op:'preview',token,palette:paletteID,group:groupID,target:matchingTargetHex(groups[index]),
      slots,ratios:chain ? [] : [50,50],gradient:chain || {range:[0,1],points:[],perPart:false}})
    return token
  }
  return {bind,open,receive,close,plan,assignedRecipe,requestCatalog,requestGradientColors,invalidate,restoredMapping,receivePlan}
})()
