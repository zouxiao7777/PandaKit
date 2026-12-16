// Keep the form control as the value source. The macOS native option menu accepts
// only text, so present the actual project swatches in an accessible listbox.
const filamentPicker = (() => {
  let open = null,
    sequence = 0
  function close(focus = false) {
    hideTooltip()
    if (!open) return
    const { panel, button } = open
    open = null
    panel.remove()
    button.setAttribute('aria-expanded', 'false')
    button.removeAttribute('aria-controls')
    if (focus && button.isConnected) button.focus({ preventScroll: true })
  }
  function chip(f) {
    const el = document.createElement('span')
    el.className = 'fp-chip'
    if (f) {
      el.style.backgroundColor = f.hex
      if (f.gradient?.stops?.length) el.style.backgroundImage = gradientFill(f.gradient.stops)
      el.dataset.hex = f.hex
      const rgb = [1, 3, 5]
        .map((i) => parseInt(f.hex.slice(i, i + 2), 16) / 255)
        .map((n) => (n <= 0.04045 ? n / 12.92 : ((n + 0.055) / 1.055) ** 2.4))
      el.style.color = 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2] > 0.18 ? '#12261e' : 'white'
      el.textContent = f.id
    } else {
      el.classList.add('fp-empty')
      el.textContent = '–'
    }
    el.setAttribute('aria-hidden', 'true')
    return el
  }
  function registeredName(f) {
    if (typeof f.colorName === 'string') return f.colorName
    const names = f.colorName
    return names?.[document.documentElement.lang === 'en' ? 'en' : 'zh'] || names?.en || names?.zh || ''
  }
  function colorWheel(colors) {
    const wheel = document.createElement('span')
    wheel.className = 'regionWheel'
    wheel.setAttribute('aria-hidden','true')
    const stops = colors.map((hex,i) => hex+' '+i/colors.length+'turn '+(i+1)/colors.length+'turn')
    wheel.style.backgroundImage = 'conic-gradient('+stops.join(',')+')'
    return wheel
  }
  const english = () => document.documentElement.lang === 'en'
  const gradientFill = stops => 'linear-gradient(to top,' + stops.join(',') + ')'
  const mixedName = f => f.gradient?.chain ? (english() ? 'Multi-color gradient' : '多色渐变') : f.gradient ? (english() ? 'Gradient' : '渐变耗材') : (english() ? 'Mixed · ' : '混色·') + colorName(f.hex,english())
  const displayName = f => f.mixed ? mixedName(f) : registeredName(f) || colorName(f.hex,english())
  const seriesName = f => (f.name || '').replace(/\s*@BBL.*$/, '').trim()
  const mixedLabel = f => mixedName(f) + ' · ' + (f.gradient?.chain ? '#' + f.gradient.chain.slots.join(' → #') : f.gradient ? '#' + f.components.split(',').join(' + #') : f.hex)
  function details(f, filaments) {
    let series = seriesName(f)
    if (f.mixed && f.components) {
      const bases = (f.gradient?.chain?.slots || f.components.split(',')).map(id => filaments.find(base => base.id === Number(id)))
      series = [...new Set(bases.filter(Boolean).map(seriesName).filter(Boolean))].join(' / ')
    }
    return {hex:f.hex, series, name:displayName(f), gradient:f.gradient}
  }
  function createCard(className) {
    const card = document.createElement('div')
    card.className = 'color-info-card ' + className
    card.innerHTML = '<i></i><div><small></small><strong></strong><code></code></div>'
    return card
  }
  function fillCard(card, {hex, series, name, gradient}) {
    const sample = card.querySelector('i')
    sample.hidden = !hex
    sample.style.backgroundColor = hex || ''
    sample.style.backgroundImage = gradient?.stops?.length ? gradientFill(gradient.stops) : ''
    card.querySelector('small').textContent = series || ''
    card.querySelector('strong').textContent = name
    card.querySelector('code').textContent = gradient?.stops?.length ? [gradient.stops[0],gradient.stops.at(-1)].join(' → ') : hex || ''
  }
  function gradientEnds(f) {
    const {range, points} = f.gradient
    return points?.length ? [points[0][1], points.at(-1)[1]] : range
  }
  function colorLabel(f) {
    if (f.gradient?.chain) {
      const {slots,positions} = f.gradient.chain
      return mixedName(f) + ' · ' + slots.map((id,i) => '#' + id + ' (' + Number((positions[i]*100).toFixed(2)) + '%)').join(' → ')
    }
    if (f.gradient) {
      const range = gradientEnds(f).map(n => Math.round(n * 100) + '%').join(' → ')
      return mixedLabel(f) + ' · #' + f.components.split(',')[0] + ' ' + range
    }
    if (f.mixed && f.components && f.ratios) {
      const slots = f.components.split(','), ratios = f.ratios.split(',')
      const recipe = slots.map((slot,i) => '#' + slot + ' ' + Math.round(Number(ratios[i])*100) + '%')
      return [mixedName(f), recipe.join(' + '), f.hex].join(' · ')
    }
    return [displayName(f), f.hex].join(' · ')
  }
  function recipeChips(f, filaments) {
    if (!f?.mixed || !f.components || !f.ratios) return null
    const chain = f.gradient?.chain
    const parts = (chain?.slots || f.components.split(',')).map(id=>filaments.find(base=>base.id === Number(id)))
    const weights = chain?.positions || f.ratios.split(',').map(Number)
    if (parts.length !== weights.length || !parts.every(Boolean) || !weights.every(Number.isFinite)) return null
    const recipe = document.createElement('span')
    recipe.className = 'fp-recipe'
    parts.forEach((base,i)=>{
      const part = document.createElement('span')
      const card = chip(base)
      card.classList.add('fp-base')
      const info = details(base,filaments)
      card.dataset.name = info.name
      card.dataset.series = info.series
      card.setAttribute('aria-label', [info.series,info.name,info.hex].filter(Boolean).join(' · '))
      const endpoints = !chain && f.gradient && gradientEnds(f)
      const label = endpoints
        ? endpoints.map(n => Math.round((i ? 1-n : n)*100) + '%').join('→')
        : Math.round(weights[i] * 100) + '%'
      part.append(card, document.createTextNode(label))
      recipe.append(i ? (chain ? ' → ' : ' + ') : f.gradient ? '' : '= ', part)
    })
    return recipe
  }
  function objectSummary(object) {
    const summary = document.createElement('span')
    summary.className = 'fp-object'
    for (const [sample,label] of [[object.source,object.title],[object.slot,object.detail]]) {
      const row = document.createElement('span')
      const text = document.createElement('span')
      text.textContent = label
      row.append(sample?.colors ? colorWheel(sample.colors) : chip(sample),text)
      summary.append(row)
    }
    return summary
  }
  function show(button, select) {
    if (open?.button === button) {
      close(true)
      return
    }
    close()
    const films = select.paletteItems
    const isEnglish = document.documentElement.lang === 'en'
    const panel = document.createElement('div')
    panel.className = 'fp-panel'
    const actions = select.filamentActions
    panel.setAttribute('role', actions ? 'dialog' : 'listbox')
    panel.id = 'filament-list-' + ++sequence
    panel.setAttribute('aria-label', select.colorObjects ? select.getAttribute('aria-label') : (isEnglish ? 'Project filaments' : '项目耗材'))
    const options = []
    function command(label, action) {
      const control = document.createElement('button')
      control.type = 'button'
      control.textContent = label
      control.onclick = () => { close(true); action() }
      options.push(control)
      return control
    }
    function add(f, id, title, detail, object = null) {
      const el = document.createElement('button')
      el.type = 'button'
      el.className = 'fp-option'
      el.tabIndex = -1
      if (!actions) el.setAttribute('role', 'option')
      el.setAttribute(actions ? 'aria-pressed' : 'aria-selected', String(String(id) === select.value))
      el.dataset.id = id
      const text = document.createElement('span')
      text.className = 'fp-text'
      const name = document.createElement('strong')
      name.textContent = title
      const hex = document.createElement('small')
      hex.textContent = detail
      text.append(name, recipeChips(f, films) || hex)
      const check = document.createElement('span')
      check.className = 'fp-check'
      check.textContent = String(id) === select.value ? '✓' : ''
      el.setAttribute('aria-label', [id || '', title, detail].filter(Boolean).join(' '))
      if (object) el.append(objectSummary(object),check)
      else el.append(chip(f), text, check)
      el.onclick = () => {
        close()
        select.value = String(id)
        select.dispatchEvent(new Event('change', { bubbles: true }))
        if (button.isConnected) button.focus({ preventScroll: true })
      }
      options.push(el)
      if (actions?.mix && f?.mixed && String(id) === select.value) {
        const pair = document.createElement('div')
        pair.className = 'fp-mix-option'
        const edit = f.gradient && actions.gradient
        pair.append(el,edit ? command(actions.editGradientLabel,() => actions.gradient(true)) : command(actions.regenerateLabel,actions.mix))
        panel.append(pair)
      } else panel.append(el)
    }
    if (select.colorObjects) {
      for (const item of select.colorObjects) add(null,item.value,item.title,item.detail,item)
    } else for (const f of films) {
      const mark = f.support
        ? isEnglish
          ? 'Support'
          : '支撑'
        : f.mixed
          ? isEnglish
            ? 'Mixed'
            : '混色'
          : ''
      add(f, f.id, f.mixed ? mixedLabel(f) : seriesName(f), [colorLabel(f), mark].filter(Boolean).join(' · '))
    }
    if (select.dataset.clearable === 'true') add(null, 0, isEnglish ? 'Unassigned' : '暂不匹配', '')
    if (actions) {
      const footer = document.createElement('div')
      footer.className = 'fp-actions'
      footer.append(command(actions.addLabel,actions.add))
      if (actions.mix) footer.append(command(actions.mixLabel,actions.mix))
      if (actions.gradient) footer.append(command(actions.gradientLabel,() => actions.gradient(false)))
      panel.append(footer)
    }
    if (!options.length) return
    // A modal dialog lives in the top layer. Keep the popup in the same
    // focus scope so its options can receive pointer and keyboard events.
    const host = button.closest('dialog[open]') || document.body
    host.append(panel)
    const bounds = button.getBoundingClientRect(),
      width = Math.min(innerWidth - 20, select.colorObjects ? 380 : films.length > 5 ? 540 : 320)
    panel.style.width = width + 'px'
    const columns = !select.colorObjects && width >= 480 && films.length > 5 ? 2 : 1
    panel.style.gridTemplateColumns = 'repeat(' + columns + ',minmax(0,1fr))'
    panel.style.left = Math.max(10, Math.min(bounds.left, innerWidth - width - 10)) + 'px'
    const above = bounds.top - 12,
      below = innerHeight - bounds.bottom - 12
    const up = below < Math.min(310, panel.scrollHeight) && above > below
    panel.style.maxHeight = Math.max(70, up ? above : below) + 'px'
    panel.style.top = (up ? Math.max(5, bounds.top - panel.offsetHeight - 5) : bounds.bottom + 5) + 'px'
    button.setAttribute('aria-controls', panel.id)
    button.setAttribute('aria-expanded', 'true')
    open = { panel, button }
    const active = options.find(el => el.matches('[aria-selected=true],[aria-pressed=true]')) || options[0]
    active.focus({ preventScroll: true })
    active.scrollIntoView({ block: 'nearest' })
    panel.onkeydown = (e) => {
      let i = options.indexOf(document.activeElement)
      const offsets = { ArrowDown: columns, ArrowUp: -columns, ArrowLeft: -1, ArrowRight: 1 }
      if (e.key in offsets) i = Math.max(0, Math.min(options.length - 1, i + offsets[e.key]))
      else if (e.key === 'Home') i = 0
      else if (e.key === 'End') i = options.length - 1
      else if (e.key === 'Escape') {
        e.preventDefault()
        close(true)
        return
      } else if (actions && e.key === 'Tab' && options[i + (e.shiftKey ? -1 : 1)]) {
        i += e.shiftKey ? -1 : 1
      } else if (e.key === 'Tab') {
        close(true)
        return
      } else return
      e.preventDefault()
      options[i].focus()
    }
  }
  function sync(select, filaments, colorObjects = null) {
    select.colorObjects = colorObjects
    select.paletteItems = filaments
    let button = select.filamentButton
    if (!button) {
      button = document.createElement('button')
      button.type = 'button'
      button.className = 'fp-trigger'
      button.setAttribute('aria-haspopup', select.filamentActions ? 'dialog' : 'listbox')
      button.setAttribute('aria-expanded', 'false')
      select.hidden = true
      select.after(button)
      select.filamentButton = button
      button.onfocus = () => {
        if (typeof select.onfocus === 'function') select.onfocus()
      }
      button.onclick = () => show(button, select)
      button.onkeydown = (e) => {
        if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
          e.preventDefault()
          show(button, select)
        }
      }
    }
    const f = filaments.find((item) => String(item.id) === select.value)
    const label = select.selectedOptions[0]?.textContent || '—'
    const name = document.createElement('span')
    name.className = 'fp-name'
    const recipe = recipeChips(f, filaments)
    if (f?.mixed) {
      name.classList.add('fp-mixed')
      const heading = document.createElement('strong')
      heading.textContent = mixedLabel(f)
      name.append(heading)
      if (recipe) name.append(recipe)
    }
    else name.textContent = f ? [seriesName(f),colorLabel(f)].filter(Boolean).join(' · ') : label
    const arrow = document.createElement('span')
    arrow.className = 'fp-arrow'
    arrow.setAttribute('aria-hidden', 'true')
    arrow.textContent = '⌄'
    if (colorObjects) {
      const object = colorObjects.find(item => String(item.value) === select.value)
      if (object) button.replaceChildren(objectSummary(object),arrow)
      else button.replaceChildren(chip(null),document.createTextNode(label),arrow)
    } else button.replaceChildren(chip(f), name, arrow)
    button.disabled = select.disabled
    button.setAttribute('aria-label', [select.getAttribute('aria-label') || '', label].join(' ').trim())
    if (open?.button === button && button.disabled) close()
  }
  let tooltip, anchor
  function hideTooltip() {
    tooltip?.remove()
    tooltip = anchor = null
  }
  function showTooltip(card) {
    hideTooltip()
    anchor = card
    tooltip = createCard('fp-tooltip')
    tooltip.setAttribute('role','tooltip')
    fillCard(tooltip, card.dataset)
    document.body.append(tooltip)
    const r = card.getBoundingClientRect()
    tooltip.style.left = Math.max(4,Math.min(innerWidth-tooltip.offsetWidth-4,r.left))+'px'
    tooltip.style.top = Math.max(4,r.top-tooltip.offsetHeight-8)+'px'
  }
  document.addEventListener('pointerover', e => {
    const card = e.target.closest?.('.fp-base')
    if (card && card !== anchor) showTooltip(card)
  })
  document.addEventListener('pointerout', e => {
    if (e.target === anchor && !(e.relatedTarget instanceof Node && anchor.contains(e.relatedTarget))) hideTooltip()
  })
  window.addEventListener('blur',hideTooltip)
  document.addEventListener('scroll',hideTooltip,true)
  document.addEventListener(
    'pointerdown',
    (e) => {
      if (open && !open.panel.contains(e.target) && !open.button.contains(e.target)) close()
    },
    true,
  )
  window.addEventListener('resize', () => close())
  document.addEventListener(
    'scroll',
    (e) => {
      if (open && !open.panel.contains(e.target)) close()
    },
    true,
  )
  return { sync, close, colorLabel, details, createCard, fillCard, colorWheel, gradientFill }
})()
