// Bambu Studio FilamentMixer's monotone cubic Hermite interpolation. Tangent
// overrides in imported projects are dy/dx, stored as [x,y,m_in,m_out].
function gradientCurveSampler(points, transition = false) {
  if (points.length < 2) return () => 0.5
  if (!transition && points.length === 2 && points[0].length === 2 && points[1].length === 2 &&
      points[0][0] === 0 && points[1][0] === 1) {
    const a = points[0][1], b = points[1][1]
    return x => a + (b-a)*Math.min(1,Math.max(0,x))
  }
  // Physical end layers retain their full ratio. Studio's Hermite
  // interpolation uses its own narrower bounds inside the interval.
  const ends = [points[0][1],points.at(-1)[1]]
  if (!transition) points = points.map(([x,y,...t]) => [x,Math.max(.1,Math.min(.9,y)),...t])
  const secants = points.slice(1).map(([x,y],i) =>
    (y-points[i][1]) / Math.max(1e-12,x-points[i][0]))
  const slopes = points.map((_,i) => {
    if (transition && (i === 0 || i === points.length-1)) return 0
    if (i === 0) return secants[0]
    if (i === points.length-1) return secants[i-1]
    return (secants[i-1]+secants[i])/2
  })
  if (transition) {
    // Limit each knot using both original adjacent slopes, so reversing the
    // stops reproduces the same transition in the opposite direction.
    const limits = secants.map((s,i) => s ? Math.min(1,3/Math.hypot(slopes[i]/s,slopes[i+1]/s)) : 0)
    slopes.forEach((m,i) => { slopes[i] = m*Math.min(limits[i-1] ?? 1,limits[i] ?? 1) })
  } else {
    secants.forEach((s,i) => {
      if (!s) slopes[i] = slopes[i+1] = 0
      else {
        const norm = Math.hypot(slopes[i]/s,slopes[i+1]/s)
        if (norm > 3) { slopes[i] *= 3/norm; slopes[i+1] *= 3/norm }
      }
    })
  }
  return x => {
    if (x <= 0 || x >= 1) return ends[x <= 0 ? 0 : 1]
    if (x <= points[0][0]) return points[0][1]
    const right = points.findIndex(p => p[0] >= x)
    if (right < 1) return points.at(-1)[1]
    const left = right-1, a = points[left], b = points[right]
    const h = Math.max(1e-12,b[0]-a[0]), u = (x-a[0])/h, v = 1-u
    const m0 = Number.isFinite(a[3]) ? a[3] : slopes[left]
    const m1 = Number.isFinite(b[2]) ? b[2] : slopes[right]
    const y = v*v*(1+2*u)*a[1] + u*u*(3-2*u)*b[1] + h*u*v*(v*m0-u*m1)
    return transition ? Math.max(0,Math.min(1,y)) : Math.max(0.1,Math.min(0.9,y))
  }
}

// Studio describes a pair by the first spool's ratio. Each interval of a
// longer recipe instead describes progress toward its upper color.
function gradientTransitionFromPair(points) {
  const firstAtTop = points[0][1] < points.at(-1)[1]
  const curve = []
  for (const [x,y] of points) {
    const h = Number(x.toFixed(4))
    if (curve.length && h <= curve.at(-1)[0]) continue
    const ratio = Number((firstAtTop ? y : 1-y).toFixed(4))
    curve.push([h,Math.max(curve.at(-1)?.[1] ?? 0,ratio)])
  }
  if (curve[0][0] > 0) curve.unshift([0,curve[0][1]])
  if (curve.at(-1)[0] < 1) curve.push([1,curve.at(-1)[1]])
  return curve.length === 2 && curve[0][1] === 0 && curve[1][1] === 1 ? [] : curve
}

function gradientPairFromTransition(curve) {
  const points = (curve.length ? curve : [[0,0],[1,1]]).map(([x,y]) => [x,Number((1-y).toFixed(4))])
  // Only the native two-color editor restricts interior control points.
  for (const point of points.slice(1,-1)) point[1] = Math.max(.1,Math.min(.9,point[1]))
  return {range:[points[0][1],points.at(-1)[1]],ratios:[50,50],points}
}

const gradientEditor = (() => {
  const plot = {left:46,top:26,width:260,height:136}
  const item = id => filaments.find(f => f.id === id)
  const bound = (n,lo,hi) => Math.max(lo,Math.min(hi,n))
  const pct = n => Number((n*100).toFixed(2))
  const percent = n => Number.isFinite(n) ? pct(n)+'%' : '—'
  const rgb = hex => [1,3,5].map(i => parseInt(hex.slice(i,i+2),16))
  let index, active, component, editing, request, drag, ramp, previewError
  let chain, segment, previewTimer, pair, pairRamps, alternate
  const multi = () => chain.slots.length > 2
  const solid = i => multi() && chain.slots[i] === chain.slots[i+1]
  const allSolid = () => multi() && chain.slots.every(id => id === chain.slots[0])
  const isOpen = () => $('gradientDialog').open
  const defaultTransition = () => [[0,0],[1,1]]
  const anchors = () => multi() ? (chain.curves[segment].length ? chain.curves[segment] : defaultTransition()) : pair.points
  const curveSlots = () => chain.slots.slice(segment,segment+2)
  // Display colors in height order but keep the original native spool order
  // for both the preview samples and the saved A/B ratios.
  const recipeSlots = () => !multi() && pair.firstAtTop ? chain.slots.slice().reverse() : chain.slots.slice()
  const visual = (value,base = component) => base === (multi() || pair.firstAtTop ? 1 : 0) ? value : 1-value
  // Keep Studio's [height, ratio] storage order independent of screen axes.
  const toPlot = ([height,ratio]) => [plot.left+ratio*plot.width,plot.top+(1-height)*plot.height]
  function svg(tag,attrs) {
    const el = document.createElementNS('http://www.w3.org/2000/svg',tag)
    for (const [key,value] of Object.entries(attrs)) el.setAttribute(key,value)
    return el
  }
  function pairOptions() {
    const physical = filaments.filter(f => f.mixFamily && !f.mixed && !f.support)
    return physical.filter(f => physical.some(g => f.id !== g.id && f.mixFamily === g.mixFamily))
  }
  function chainRecipe() {
    return {positions:chain.positions.slice(),curves:chain.curves.map((curve,i) => solid(i) ? [] : curve.map(p => p.slice())),perPart:chain.perPart}
  }
  function chainError() {
    if (!chain.slots.every(Boolean)) return t('gradientBases')
    if (!multi() && chain.slots[0] === chain.slots[1]) return t('gradientBases')
    return chain.positions.every((x,i,a) => Number.isFinite(x) && (!i || Math.round(a[i-1]*10000) < Math.round(x*10000))) ? '' : t('gradientHeightsInvalid')
  }
  function addChainStop() {
    if (!multi()) orderPair()
    const family = item(chain.slots[0])?.mixFamily
    const candidates = pairOptions().filter(f => f.mixFamily === family && f.id !== chain.slots.at(-1))
    const next = candidates.find(f => !chain.slots.includes(f.id)) || candidates[0]
    if (!next) return
    if (!multi()) {
      // Retain the exact native draft, including tangent overrides, while
      // this interval survives unedited. A temporary third stop is reversible.
      pair.transition = gradientTransitionFromPair(pair.points)
      chain.curves[0] = pair.transition
    }
    // Make room at the top while preserving the relative spacing of all existing stops.
    const scale = (chain.slots.length-1)/chain.slots.length
    chain.positions = chain.positions.map(x => Number((x*scale).toFixed(4)))
    chain.positions.push(1)
    chain.slots.push(next.id)
    chain.curves.push([])
  }
  function orderPair() {
    const firstAtTop = pair.points[0][1] < pair.points.at(-1)[1]
    if (firstAtTop !== Boolean(pair.firstAtTop)) chain.slots.reverse()
    pair.firstAtTop = firstAtTop
  }
  function switchMode(wantMulti) {
    if (wantMulti === multi() || chainError()) return
    filamentPicker.close()
    const previous = {chain,pair,segment}
    // Each mode owns its editable draft until the dialog closes.
    if (alternate) {
      chain = alternate.chain
      pair = alternate.pair
      selectSegment(alternate.segment)
    } else if (wantMulti) {
      chain = {...chain,slots:chain.slots.slice(),curves:[[]]}
      pair = {...pair,range:pair.range.slice(),ratios:pair.ratios.slice(),points:pair.points.map(p => p.slice())}
      addChainStop()
      selectSegment(chain.curves.length-1)
    } else {
      const i = solid(segment) ? chain.curves.findIndex((_,j) => !solid(j)) : segment
      pair = gradientPairFromTransition(i < 0 ? [] : chain.curves[i])
      chain = {slots:i < 0 ? [chain.slots[0],0] : chain.slots.slice(i,i+2),positions:[0,1],curves:[[]]}
      selectSegment(0)
    }
    alternate = previous
    chain.perPart = previous.chain.perPart
    chainPickers()
    revealInterval()
    loadColors()
  }
  function selectSegment(i) {
    segment = i
    active = 0
    component = multi() ? 1 : 0
  }
  function chooseInterval(i) {
    if (segment !== i) {
      selectSegment(i)
      updateIntervals()
      draw()
    }
    revealInterval()
  }
  function revealInterval() {
    // The list is scrollable in small windows. Keep both endpoints visible.
    const list = $('chainStops').closest('.chain-list')
    const [upper,lower] = list.querySelectorAll('.in-interval')
    const box = list.getBoundingClientRect()
    const top = upper.getBoundingClientRect().top - box.top - 4
    const bottom = lower.getBoundingClientRect().bottom - box.bottom + 4
    if (top < 0 || bottom > 0) list.scrollTop += top < 0 ? top : bottom
  }
  function followStop(i) {
    if (i < segment) selectSegment(i)
    if (i > segment+1) selectSegment(i-1)
  }
  function intervalName(i) {
    return t('gradientSegment')+' '+(chain.curves.length-i)
  }
  function updateIntervals() {
    const last = chain.positions.length-1
    const valid = !chainError()
    const guides = []
    const stops = $('chainStops').children
    chain.positions.forEach((z,i) => {
      const selected = i === segment || i === segment+1
      stops[last-i].classList.toggle('in-interval',selected)
      if (valid) guides.push(svg('line',{x1:0,x2:100,y1:100*(1-i/last),y2:100*(1-z),
        class:selected ? 'in-interval' : ''}))
    })
    $('chainGuides').replaceChildren(...guides)
    for (const button of $('chainIntervals').children) {
      const i = Number(button.dataset.segment)
      const label = intervalName(i)+' · '+percent(chain.positions[i])+' – '+percent(chain.positions[i+1])
      button.setAttribute('aria-pressed',String(i === segment))
      button.setAttribute('aria-label',label)
      button.title = label
      if (i === segment) $('chainCurrent').textContent = label
    }
    for (const handle of $('chainSample').querySelectorAll('.chain-handle')) {
      const i = Number(handle.dataset.stop)
      handle.hidden = !valid
      if (!valid) continue
      handle.style.bottom = percent(chain.positions[i])
      handle.title = t('gradientQuantile')+' '+pct(chain.positions[i])
      handle.setAttribute('aria-valuenow',pct(chain.positions[i]))
      handle.setAttribute('aria-valuemin',pct(chain.positions[i-1]+.0001))
      handle.setAttribute('aria-valuemax',pct(chain.positions[i+1]-.0001))
      handle.classList.toggle('selected',i === segment || i === segment+1)
    }
    const highlight = $('chainHighlight')
    highlight.hidden = !valid
    if (valid) {
      highlight.style.bottom = percent(chain.positions[segment])
      highlight.style.height = percent(chain.positions[segment+1]-chain.positions[segment])
    }
  }
  function setBoundary(i,value) {
    const units = j => Math.round(chain.positions[j]*10000)
    const next = bound(Math.round(value*10000),units(i-1)+1,units(i+1)-1)
    if (units(i) === next) return
    chain.positions[i] = next/10000
    $('chainStops').querySelector('[data-stop="'+i+'"] input').value = next/100
    followStop(i)
    updateIntervals()
    loadColors(true)
    // Redraw both neighbors immediately while the calibrated full ramp is pending.
    const neighbor = i === segment ? i-1 : i
    const colors = chain.slots.slice(neighbor,neighbor+2)
    const shades = pairRamps[colors.join(',')] || colors.map(id => item(id)?.hex)
    const band = $('chainNeighbor')
    band.style.bottom = percent(chain.positions[neighbor])
    band.style.height = percent(chain.positions[neighbor+1]-chain.positions[neighbor])
    const curve = chain.curves[neighbor]
    band.style.backgroundImage = swatch(gradientCurveSampler(curve.length ? curve : defaultTransition(),true),shades.map(rgb))
    band.hidden = false
  }
  function boundaryHandle(i) {
    const handle = document.createElement('button')
    handle.type = 'button'
    handle.className = 'chain-handle'
    handle.dataset.stop = i
    handle.setAttribute('role','slider')
    handle.setAttribute('aria-orientation','vertical')
    handle.setAttribute('aria-label',t('gradientStop')+' '+(i+1)+' · '+t('gradientQuantile'))
    let grab
    handle.onpointerdown = e => {
      if (e.button || !e.isPrimary) return
      e.preventDefault()
      handle.focus({preventScroll:true})
      handle.setPointerCapture(e.pointerId)
      grab = {id:e.pointerId, y:e.clientY, start:chain.positions[i], height:$('chainSample').getBoundingClientRect().height}
      followStop(i)
      updateIntervals()
      draw()
    }
    handle.onpointermove = e => {
      if (grab?.id === e.pointerId) setBoundary(i,grab.start+(grab.y-e.clientY)/grab.height)
    }
    handle.onpointercancel = e => {
      if (grab?.id === e.pointerId) setBoundary(i,grab.start)
    }
    handle.onlostpointercapture = () => { grab = null }
    handle.onkeydown = e => {
      const step = e.shiftKey ? .01 : .0001
      const delta = {ArrowUp:step,ArrowRight:step,ArrowDown:-step,ArrowLeft:-step,Home:-1,End:1}[e.key]
      if (delta === undefined) return
      e.preventDefault()
      setBoundary(i,chain.positions[i]+delta)
    }
    return handle
  }
  function reorderStop(from,to) {
    if (from === to) return
    // Heights and curves belong to intervals. Only move the spool assignment.
    chain.slots.splice(to,0,chain.slots.splice(from,1)[0])
    followStop(to)
    chainPickers()
    revealInterval()
    $('chainStops').querySelector('[data-stop="'+to+'"] .stop-grip').focus({preventScroll:true})
    loadColors()
  }
  function colorDrag(row,trigger,i) {
    const grip = document.createElement('button')
    grip.type = 'button'
    grip.className = 'stop-grip'
    grip.title = t('gradientMove')
    grip.setAttribute('aria-label',grip.title+' · '+(i+1))
    grip.onkeydown = e => {
      if (!['ArrowUp','ArrowDown','Home','End'].includes(e.key)) return
      e.preventDefault()
      const last = chain.slots.length-1
      reorderStop(i,bound(({ArrowUp:i+1,ArrowDown:i-1,Home:last,End:0})[e.key],0,last))
    }
    row.prepend(grip)
    const panel = $('chainStops'), list = panel.closest('.chain-list')
    let move
    function locate() {
      const rect = list.getBoundingClientRect()
      const speed = move.y < rect.top+18 ? -7 : move.y > rect.bottom-18 ? 7 : 0
      if (speed) list.scrollTop += speed
      const top = panel.getBoundingClientRect().top
      const last = panel.children.length-1
      const stride = (panel.children[last].getBoundingClientRect().top-top)/last
      const offset = move.y-move.start+list.scrollTop-move.scroll
      move.to = bound(i-Math.round(offset/stride),0,last)
      for (const other of panel.children) {
        const k = Number(other.dataset.stop)
        const shift = k === i ? offset : k > i && k <= move.to ? stride : k < i && k >= move.to ? -stride : 0
        other.style.setProperty('--shift',shift+'px')
      }
      if (speed) move.frame = requestAnimationFrame(locate)
    }
    function finish(e) {
      if (move?.id !== e.pointerId) return
      const {to,frame,moved} = move
      move = null
      cancelAnimationFrame(frame)
      row.classList.remove('moving')
      for (const other of panel.children) other.style.removeProperty('--shift')
      if (!moved || e.type !== 'pointerup') return
      // A drag that lands back on the same button must not open the picker.
      const suppress = click => click.stopImmediatePropagation()
      trigger.addEventListener('click',suppress,true)
      setTimeout(() => trigger.removeEventListener('click',suppress,true),0)
      reorderStop(i,to)
    }
    for (const button of [grip,trigger]) {
      button.onpointerdown = e => {
        if (!e.isPrimary || e.button || move) return
        move = {id:e.pointerId,start:e.clientY,scroll:list.scrollTop,to:i}
        button.setPointerCapture(e.pointerId)
      }
      button.onpointermove = e => {
        if (move?.id !== e.pointerId || (!move.moved && Math.abs(e.clientY-move.start)<4)) return
        move.moved = true
        move.y = e.clientY
        row.classList.add('moving')
        cancelAnimationFrame(move.frame)
        locate()
      }
      button.onpointerup = button.onpointercancel = button.onlostpointercapture = finish
    }
  }
  function removeStop(i) {
    const last = chain.slots.length-1
    chain.slots.splice(i,1)
    chain.positions.splice(i,1)
    chain.positions[0] = 0
    chain.positions[chain.slots.length-1] = 1
    // The newly adjacent pair starts with the default curve. Other segments
    // retain the curves belonging to their original pair of stops.
    if (i === 0) chain.curves.shift()
    else if (i === last) chain.curves.pop()
    else chain.curves.splice(i-1,2,[])
    if (!multi()) {
      alternate = null
      if (pair?.transition !== chain.curves[0]) pair = gradientPairFromTransition(chain.curves[0])
    }
    selectSegment(bound(segment - (segment >= i ? 1 : 0),0,chain.curves.length-1))
    chainPickers()
    loadColors()
  }
  function chainPickers() {
    $('gradientPair').setAttribute('aria-pressed',String(!multi()))
    $('gradientMulti').setAttribute('aria-pressed',String(multi()))
    $('chainAdd').hidden = !multi()
    $('gradientCurveHelp').textContent = t(multi() ? 'gradientMultiHelp' : 'gradientCurveHelp')
    $('gradientRanges').hidden = multi()
    $('gradientLinear').hidden = multi()
    $('chainHint').hidden = $('chainEven').hidden = !multi()
    $('chainSample').replaceChildren($('chainNeighbor'),$('chainHighlight'),...chain.positions.slice(1,-1).map((_,i) => boundaryHandle(i+1)))
    const physical = pairOptions()
    const panel = $('chainStops')
    panel.replaceChildren()
    chain.slots.forEach((id,i) => {
      const row = document.createElement('div')
      row.className = 'gradient-stop'
      row.dataset.stop = i
      const family = item(chain.slots[0])?.mixFamily
      const options = physical.filter(f => (!i || f.mixFamily === family) &&
        (multi() || f.id !== chain.slots[1-i]))
      if (!options.some(f => f.id === id)) chain.slots[i] = options[0]?.id || 0
      const select = document.createElement('select')
      select.setAttribute('aria-label', t('gradientStop')+' '+(i+1))
      for (const f of options) select.add(new Option('#'+f.id+' · '+f.name+' · '+filamentPicker.colorLabel(f), f.id))
      if (!options.length) select.add(new Option(t('noBase'),0))
      select.value = String(chain.slots[i])
      select.disabled = !options.length
      select.onchange = () => {
        chain.slots[i] = Number(select.value)
        followStop(i)
        chainPickers()
        panel.querySelector('[data-stop="'+i+'"] .fp-trigger').focus({preventScroll:true})
        loadColors()
      }
      const label = document.createElement('label'), height = document.createElement('input')
      height.type = 'number'
      height.min = 0
      height.max = 100
      height.step = '0.01'
      height.value = Number((chain.positions[i]*100).toFixed(6))
      height.disabled = !i || i === chain.slots.length-1
      height.setAttribute('aria-label', t('gradientStop')+' '+(i+1)+' · '+t('gradientQuantile'))
      height.oninput = () => {
        chain.positions[i] = height.valueAsNumber/100
        followStop(i)
        updateIntervals()
        loadColors(true)
      }
      label.append(height)
      row.append(select,label)
      filamentPicker.sync(select,options)
      colorDrag(row,select.filamentButton,i)
      const base = item(chain.slots[i])
      if (base) {
        const {name,series,hex} = filamentPicker.details(base,filaments)
        const title = document.createElement('strong'), source = document.createElement('small')
        title.textContent = name
        source.textContent = series
        select.filamentButton.querySelector('.fp-name').replaceChildren(title,hex,source)
        select.filamentButton.title = select.selectedOptions[0].textContent
      }
      const remove = document.createElement('button')
      remove.type = 'button'
      remove.className = 'stop-remove'
      const trash = svg('svg',{viewBox:'0 0 24 24',width:16,height:16,'aria-hidden':true})
      trash.append(svg('path',{d:'M3 6h18M9 6V3h6v3M5 6l1 15h12l1-15M10 10v7m4-7v7',fill:'none',stroke:'currentColor','stroke-width':1.8,'stroke-linecap':'round','stroke-linejoin':'round'}))
      remove.append(trash)
      remove.title = remove.ariaLabel = t('gradientRemoveColor')+' '+(i+1)
      const duplicate = chain.slots.length === 3 && new Set(chain.slots.filter((_,j) => j !== i)).size === 1
      remove.disabled = !multi() || duplicate
      if (duplicate) remove.title = t('gradientRemoveConflict')
      remove.onclick = () => {
        removeStop(i)
        panel.querySelector('[data-stop="'+Math.min(i,chain.slots.length-1)+'"] .fp-trigger').focus({preventScroll:true})
      }
      row.append(remove)
      // DOM order, tab order and the swatch all follow the model from top to bottom.
      panel.prepend(row)
    })
    const buttons = chain.curves.map((_,i) => {
      const button = document.createElement('button')
      button.type = 'button'
      button.dataset.segment = i
      button.textContent = intervalName(i)
      button.setAttribute('aria-controls',solid(i) ? 'gradientSolid' : 'gradientGraph')
      button.onclick = () => chooseInterval(i)
      return button
    })
    $('chainIntervals').replaceChildren(...buttons.reverse())
    updateIntervals()
  }
  function loadColors(debounce = false) {
    clearTimeout(previewTimer)
    $('chainNeighbor').hidden = true
    request = null
    ramp = []
    previewError = chainError()
    $('gradientMulti').disabled = !multi() && !!previewError
    $('chainAdd').disabled = !multi() || !!previewError || chain.slots.length >= 65
    $('chainSample').setAttribute('aria-busy',String(!previewError))
    if (previewError || !debounce) $('chainSample').style.backgroundImage = ''
    $('applyGradient').disabled = true
    $('gradientStatus').textContent = previewError || t('mixPending')
    draw()
    if (previewError) return
    if (allSolid()) {
      $('chainSample').style.backgroundImage = filamentPicker.gradientFill(chain.slots.map(id => item(id).hex))
      $('chainSample').setAttribute('aria-busy','false')
      $('gradientStatus').textContent = t('gradientAllSolid')
      $('applyGradient').disabled = false
      return
    }
    const send = () => {
      request = mixedFilaments.requestGradientColors(index,recipeSlots(),multi() ? chainRecipe() : null)
    }
    if (debounce) previewTimer = setTimeout(send,120)
    else send()
  }
  function receive(m) {
    if (!isOpen() || !request || m.token !== request) return
    request = null
    $('chainNeighbor').hidden = true
    const stops = m.gradient?.stops || []
    previewError = m.error || (stops.length < 2 ? t('failed') : '')
    $('chainSample').setAttribute('aria-busy','false')
    if (multi()) {
      $('chainSample').style.backgroundImage = stops.length ? filamentPicker.gradientFill(stops) : ''
      pairRamps = m.gradient?.ramps || {}
    } else {
      ramp = stops.map(rgb)
    }
    draw()
    $('applyGradient').disabled = !!previewError
    $('gradientStatus').textContent = previewError
  }
  function swatch(sample,colors) {
    if (colors.length < 2) return ''
    // Both tables span complete physical colors.
    const stops = Array.from({length:65},(_,i) => {
      const value = sample(i/64)
      const p = bound(value,0,1)*(colors.length-1)
      const left = Math.floor(p), next = Math.min(left+1,colors.length-1), u = p-left
      const channels = colors[left].map((v,c) => Math.round(v+(colors[next][c]-v)*u))
      return 'rgb('+channels.join(',')+')'
    })
    return filamentPicker.gradientFill(stops)
  }
  function paths(sample) {
    const paths = $('gradientPaths'), handles = $('gradientPoints'), bases = curveSlots()
    paths.replaceChildren()
    for (const i of [1-component,component]) {
      const coords = Array.from({length:145},(_,j) => {
        const x = j/144, y = sample(x)
        return toPlot([x,visual(y,i)]).map(n => n.toFixed(2)).join(' ')
      })
      const d = 'M'+coords.join(' L')
      const track = svg('path',{d,class:'gradient-track',stroke:item(bases[i])?.hex || '#888','data-component':i})
      track.style.strokeWidth = i === component ? 3.5 : 2
      const outline = svg('path',{d,class:'gradient-outline','stroke-width':i === component ? 5 : 3})
      const hit = svg('path',{d,class:'gradient-hit','data-component':i})
      paths.append(outline,track,hit)
    }
    handles.replaceChildren(...anchors().map(([x,y],i) => {
      const [cx,cy] = toPlot([x,visual(y)])
      return svg('circle',{cx,cy,r:i === active ? 5.5 : 4.5,class:i === active ? 'selected' : '', 'data-anchor':i})
    }))
  }
  function draw() {
    const curve = anchors(), bases = curveSlots(), on = multi()
    const hold = solid(segment)
    $('gradientGraph').hidden = $('gradientCurveHelp').hidden = $('gradientPointValue').parentElement.hidden = hold
    const startRatio = on || pair.firstAtTop ? 0 : 1
    $('gradientPureEnds').hidden = hold
    $('gradientPureEnds').disabled = curve[0][1] === startRatio && curve.at(-1)[1] === 1-startRatio
    $('chainReset').hidden = !on || hold
    $('gradientSolid').hidden = !hold
    if (hold) {
      const base = item(bases[0])
      $('gradientSolid').querySelector('i').style.background = base?.hex || '#ddd'
      $('gradientSolid').querySelector('strong').textContent = t('gradientSolid')+' · '+(base ? filamentPicker.details(base,filaments).name+' #'+base.id : t('noBase'))+' · 100%'
      $('chainHighlight').style.backgroundImage = base ? filamentPicker.gradientFill([base.hex,base.hex]) : ''
      return
    }
    const sample = gradientCurveSampler(curve,on)
    paths(sample)
    const colors = on ? (pairRamps[bases.join(',')] || bases.map(id => item(id)?.hex)) : null
    const image = previewError || colors?.some(c => !c) ? '' : swatch(sample,on ? colors.map(rgb) : ramp)
    $('gradientSample').style.backgroundImage = image
    $('chainHighlight').style.backgroundImage = image
    if (!on) {
      $('chainSample').style.backgroundImage = image
      $('gradientBottomRatio').value = pct(visual(curve[0][1]))
      $('gradientTopRatio').value = pct(visual(curve.at(-1)[1]))
    }
    for (const i of [0,1]) {
      const button = $('gradientCurve'+i)
      const base = item(bases[i])
      button.setAttribute('aria-pressed',String(component === i))
      button.style.setProperty('--gradient-base-color',base?.hex || '#ddd')
      const label = base ? filamentPicker.details(base,filaments).name : t('noBase')
      button.textContent = label + ' · #' + (bases[i] || '—')
    }
    const [start,end] = chain.positions.slice(segment,segment+2)
    $('sampleTop').textContent = $('curveHeightEnd').textContent = percent(end)
    $('curveHeightMiddle').textContent = percent((start+end)/2)
    $('sampleBottom').textContent = $('curveHeightStart').textContent = percent(start)
    $('gradientSample').setAttribute('aria-label',$('chainCurrent').textContent)
    const [x,y] = curve[active]
    const base = '#'+(bases[component] || '—')
    $('gradientPointValue').textContent = t('gradientHeight')+' '+percent(start+(end-start)*x)+' · '+base+' '+percent(visual(y))
    $('gradientRemovePoint').disabled = active === 0 || active === curve.length-1
    if (on) $('chainReset').disabled = !chain.curves[segment].length
    else $('gradientRatioLabel').textContent = $('gradientCurve'+component).textContent+' '+t('gradientRatio')
  }
  function open(row,edit = false) {
    if (!$('allowMix').checked || mixBusy || !groups[row] || groups[row].locked || isOpen()) return
    index = row
    const current = item(choices[index]), recipe = edit && current?.gradient
    editing = !!recipe
    const saved = recipe?.chain
    chain = saved ? {
      slots:saved.slots.slice(),positions:saved.positions.slice(),
      curves:saved.slots.slice(1).map((_,i) => (saved.curves?.[i] || []).map(p => p.slice())),
      perPart:saved.perPart ?? !!recipe.perPart
    } : {
      slots:recipe ? current.components.split(',').map(Number) : [current?.id || 0,0],
      positions:[0,1],curves:[[]],perPart:!!recipe?.perPart
    }
    alternate = pair = null
    if (!saved) {
      const range = recipe ? recipe.range.slice() : [1,0]
      pair = {
        range,ratios:(recipe && mixedFilaments.assignedRecipe(current)?.ratios) || [50,50],
        points:recipe?.points?.length ? recipe.points.map(p => p.slice()) : [[0,range[0]],[1,range[1]]]
      }
      orderPair()
    }
    selectSegment(chain.curves.length-1)
    pairRamps = {}
    drag = null
    $('gradientTargetChip').style.background = matchingTargetHex(groups[index])
    $('gradientDialog').showModal()
    labels()
    $('gradientDialog').querySelector('section').scrollTop = 0
    $('gradientDialog').querySelector('.chain-list').scrollTop = 0
    loadColors()
  }
  function labels() {
    $('gradientTitle').textContent = t(editing ? 'editGradient' : 'openGradient')
    $('applyGradient').textContent = t(editing ? 'saveGradient' : 'createMix')
    $('gradientTarget').textContent = matchingTargetLabel(groups[index])
    $('gradientPlot').setAttribute('aria-label',t('gradientCurve'))
    $('chainIntervals').setAttribute('aria-label',t('gradientSegment'))
    $('gradientScope').value = chain.perPart ? 'part' : 'object'
    chainPickers()
    $('chainSample').setAttribute('aria-label',t('gradientPreview'))
    $('chainSample').title = t('gradientPickInterval')
  }
  function language() {
    if (isOpen()) { labels(); draw() }
  }
  function close() {
    if (!isOpen()) return
    filamentPicker.close()
    clearTimeout(previewTimer)
    if (request) native('cancelMix')
    request = drag = null
    $('gradientDialog').close()
  }
  function submit() {
    if ($('applyGradient').disabled) return
    if (allSolid()) {
      const assignment = {index,slot:chain.slots[0]}
      close()
      confirmMaterial(index,() => mixedFilaments.plan({assignment}))
      return
    }
    const manual = {index,slots:recipeSlots(),ratios:multi() ? [] : pair.ratios.slice()}
    if (multi()) {
      manual.gradient = chainRecipe()
    } else {
      const {points,range} = pair
      const straight = points.length === 2 && points.every((p,i) => p[0] === i && p[1] === range[i] && !p.slice(2).some(Number.isFinite))
      manual.gradient = {range:range.slice(),points:straight ? [] : points.map(p => p.slice()),perPart:chain.perPart}
    }
    if (editing && item(choices[index])?.gradient?.chain) manual.replaceChain = choices[index]
    close()
    confirmMaterial(manual.index,() => mixedFilaments.plan({manual}))
  }
  function curveChanged(curve) {
    if (multi()) {
      if (chain.curves[segment] === pair?.transition) pair = null
      const standard = curve.length === 2 && curve[0][1] === 0 && curve[1][1] === 1
      chain.curves[segment] = standard ? [] : curve
      loadColors(true)
    } else draw()
  }
  function movePoint(x,y) {
    const curve = anchors()
    const prev = curve[active-1], next = curve[active+1]
    // Interval heights are edited on the color bar. Dragging either end
    // changes that point's ratio in place, even on a two-point curve.
    if (!prev || !next) {
      const ratio = Number((multi() ? bound(y,prev?.[1] ?? 0,next?.[1] ?? 1) : bound(y,0,1)).toFixed(4))
      if (ratio === curve[active][1]) return
      if (!multi() && (ratio < .1 || ratio > .9)) curve[active][0] = prev ? 1 : 0
      curve[active][1] = ratio
      if (!multi()) pair.range[prev ? 1 : 0] = ratio
      curveChanged(curve)
      return
    }
    const low = prev ? prev[0] : 0, high = next ? next[0] : 1
    const gap = Math.min(0.001,(high-low)/2)
    const height = bound(x,prev ? low+gap : 0,next ? high-gap : 1)
    curve[active] = multi()
      ? [Number(height.toFixed(4)),Number(bound(y,prev[1],next[1]).toFixed(4))]
      : [height,bound(y,0.1,0.9)]
    curveChanged(curve)
  }
  function removePoint(i) {
    const curve = anchors()
    if (i <= 0 || i >= curve.length-1) return
    curve.splice(i,1)
    active = Math.min(i,curve.length-1)
    curveChanged(curve)
  }
  function addPoint(x) {
    const curve = anchors()
    x = Number(x.toFixed(4))
    const after = curve.findIndex(p => p[0] >= x)
    if (after < 1 || curve.some(p => Math.round(p[0]*10000) === Math.round(x*10000))) return false
    const sampled = gradientCurveSampler(curve,multi())(x)
    const y = multi() ? sampled : bound(sampled,.1,.9)
    curve.splice(after,0,[x,multi() ? Number(y.toFixed(4)) : y])
    active = after
    curveChanged(curve)
    return true
  }
  function position(e) {
    const chart = $('gradientPlot')
    const local = new DOMPoint(e.clientX,e.clientY).matrixTransform(chart.getScreenCTM().inverse())
    const ratio = bound((local.x-plot.left)/plot.width,0,1)
    const height = bound(1-(local.y-plot.top)/plot.height,0,1)
    return [height,visual(ratio)]
  }
  function grid() {
    const lines = $('gradientGrid')
    for (let i=0;i<=4;i++) {
      const [x,y] = toPlot([i/4,i/4])
      lines.append(svg('line',{x1:x,x2:x,y1:plot.top,y2:plot.top+plot.height}),
        svg('line',{x1:plot.left,x2:plot.left+plot.width,y1:y,y2:y}))
    }
  }
  function bind() {
    grid()
    window.addEventListener('resize',() => {
      if (isOpen()) revealInterval()
    })
    $('gradientScope').onchange = () => {
      chain.perPart = $('gradientScope').value === 'part'
      if (multi()) loadColors()
    }
    $('chainSample').onclick = e => {
      if (chainError() || e.target.closest('.chain-handle')) return
      const rect = $('chainSample').getBoundingClientRect()
      const height = bound((rect.bottom-e.clientY)/rect.height,0,1)
      const next = chain.positions.findIndex(z => z > height)
      chooseInterval(next < 0 ? chain.curves.length-1 : next-1)
    }
    $('chainReset').onclick = () => { active = 0; curveChanged([]) }
    $('gradientPureEnds').onclick = () => {
      const curve = anchors()
      const start = multi() || pair.firstAtTop ? 0 : 1
      curve[0][0] = 0
      curve.at(-1)[0] = 1
      curve[0][1] = start
      curve.at(-1)[1] = 1-start
      if (!multi()) pair.range = [start,1-start]
      curveChanged(curve)
    }
    $('gradientPair').onclick = () => switchMode(false)
    $('gradientMulti').onclick = () => switchMode(true)
    $('chainAdd').onclick = () => {
      if (!multi()) return
      addChainStop()
      selectSegment(chain.curves.length-1)
      chainPickers()
      $('gradientDialog').querySelector('.chain-list').scrollTop = 0
      loadColors()
    }
    $('chainEven').onclick = () => {
      const last = chain.slots.length-1
      chain.positions = chain.positions.map((_,i) => Math.round(i*10000/last)/10000)
      chainPickers()
      loadColors()
    }
    $('chainReverse').onclick = () => {
      chain.slots.reverse()
      const mirror = x => Number((1-x).toFixed(8))
      chain.positions = chain.positions.reverse().map(mirror)
      const source = pair ? chain.curves.indexOf(pair.transition) : -1
      chain.curves = chain.curves.reverse().map(curve => curve.slice().reverse().map(([x,y]) => [mirror(x),mirror(y)]))
      if (pair) {
        if (source >= 0) pair.transition = chain.curves[chain.curves.length-1-source]
        // Both axes reverse, so incoming and outgoing tangents exchange sides.
        pair.range = pair.range.reverse().map(mirror)
        pair.ratios.reverse()
        pair.points = pair.points.reverse().map(([x,y,...slopes]) => [mirror(x),mirror(y),...slopes.reverse()])
      }
      selectSegment(chain.curves.length-1-segment)
      chainPickers()
      revealInterval()
      loadColors()
    }
    $('closeGradient').onclick = close
    $('gradientDialog').oncancel = e => { e.preventDefault(); close() }
    $('applyGradient').onclick = submit
    for (const [i,id] of ['gradientBottomRatio','gradientTopRatio'].entries()) {
      const input = $(id)
      input.oninput = () => {
        if (input.validity.valid && Number.isFinite(input.valueAsNumber)) {
          const raw = input.value
          active = i ? pair.points.length-1 : 0
          movePoint(pair.points[active][0],visual(input.valueAsNumber/100))
          input.value = raw
        }
      }
      input.onchange = () => {
        if (Number.isFinite(input.valueAsNumber)) {
          active = i ? pair.points.length-1 : 0
          movePoint(pair.points[active][0],visual(input.valueAsNumber/100))
        } else draw()
      }
    }
    $('gradientLinear').onclick = () => {
      pair.range = pair.firstAtTop ? [0,1] : [1,0]
      pair.points = [[0,pair.range[0]],[1,pair.range[1]]]
      active = 0
      draw()
    }
    for (const i of [0,1]) $('gradientCurve'+i).onclick = () => { component = i; draw() }
    const chart = $('gradientPlot')
    $('gradientAddPoint').onclick = () => {
      const curve = anchors(), left = Math.min(active,curve.length-2)
      addPoint((curve[left][0]+curve[left+1][0])/2)
      chart.focus()
    }
    $('gradientRemovePoint').onclick = () => { removePoint(active); chart.focus() }
    chart.onpointerdown = e => {
      if (!e.isPrimary || e.button !== 0) return
      const {anchor, component:hit} = e.target.dataset
      if (anchor === undefined && hit === undefined) return
      e.preventDefault()
      chart.focus()
      if (anchor === undefined && Number(hit) !== component) { component = Number(hit); draw(); return }
      chart.setPointerCapture(e.pointerId)
      if (anchor !== undefined) { active = Number(anchor); draw() }
      else if (!addPoint(position(e)[0])) return
      drag = {id:e.pointerId,x:e.clientX,y:e.clientY}
    }
    chart.onpointermove = e => {
      if (drag?.id !== e.pointerId || (e.clientX === drag.x && e.clientY === drag.y)) return
      drag.x = e.clientX
      drag.y = e.clientY
      movePoint(...position(e))
    }
    chart.onpointerup = e => { chart.onpointermove(e); drag = null }
    chart.onpointercancel = chart.onlostpointercapture = () => { drag = null }
    chart.oncontextmenu = e => {
      e.preventDefault()
      if (e.target.dataset.anchor !== undefined) removePoint(Number(e.target.dataset.anchor))
    }
    chart.onkeydown = e => {
      const [x,y] = anchors()[active], step = e.shiftKey ? 0.05 : 0.01
      const right = visual(1) > visual(0) ? step : -step
      switch(e.key) {
        case '[': active = Math.max(0,active-1); draw(); break
        case ']': active = Math.min(anchors().length-1,active+1); draw(); break
        case 'ArrowLeft': movePoint(x,y-right); break
        case 'ArrowRight': movePoint(x,y+right); break
        case 'ArrowUp': movePoint(x+step,y); break
        case 'ArrowDown': movePoint(x-step,y); break
        case 'Backspace': case 'Delete': removePoint(active); break
        case 'Insert': $('gradientAddPoint').click(); break
        default: return
      }
      e.preventDefault()
    }
  }
  return {open,close,bind,receive,language}
})()
