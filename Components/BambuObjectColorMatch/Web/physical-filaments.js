// Add a compatible Studio preset and assign the new physical slot to one color object.
const physicalFilaments = (() => {
  let request = 0, catalog = null, chosen = null
  const preset = () => catalog?.presets.find(p => p.name === $('physicalPreset').value)
  const localized = names => names?.[en ? 'en' : 'zh'] || names?.en || names?.zh
  function showColor(color) {
    chosen = color
    if (color) $('physicalHex').value = color.colors[0].slice(0,7)
    const hex = $('physicalHex').value.toUpperCase()
    $('physicalColor').textContent = [localized(color?.name) || colorName(hex,en), hex].join(' · ')
    for (const b of $('physicalSwatches').children) b.setAttribute('aria-pressed',String(!!color && b.dataset.code === color.code))
  }
  function swatches() {
    const p = preset(), entries = catalog?.colors[p?.id] || []
    const group = groups[Number($('physicalTarget').value)]
    const target = group ? matchingTargetHex(group) : '#FFFFFF'
    const goal = hexLab(target)
    let nearest = null, smallest = Infinity
    const buttons = entries.map(c => {
      const values = c.colors.map(h => h.slice(0,7)), hex = values[0], b = document.createElement('button')
      b.type = 'button'; b.dataset.code = c.code
      b.style.background = values.length === 1 ? hex : 'linear-gradient(90deg,'+values.join(',')+')'
      b.title = [localized(c.name), c.code, values.join(' / ')].filter(Boolean).join(' · ')
      b.setAttribute('aria-label',b.title)
      b.onclick = () => showColor(c)
      const distance = hexLab(hex).reduce((sum,v,i) => sum + (v-goal[i])**2,0)
      if (distance < smallest) { nearest = c; smallest = distance }
      return b
    })
    $('physicalSwatches').replaceChildren(...buttons)
    $('physicalHex').value = /^#[0-9a-f]{6}$/i.test(p?.default || '') ? p.default : '#FFFFFF'
    $('physicalHex').disabled = $('confirmPhysical').disabled = !p
    showColor(nearest)
  }
  function filter(resetVendor = false) {
    const list = $('physicalPreset'), previous = list.value
    const profiles = (catalog?.presets || []).filter(p => p.user === ($('presetKind').value === 'user'))
    const vendor = $('presetVendor')
    if (resetVendor) {
      vendor.replaceChildren(new Option(t('anyVendor'),''))
      for (const name of [...new Set(profiles.map(p => p.vendor))].sort()) vendor.add(new Option(name,name))
    }
    const query = $('presetQuery').value.trim().toLowerCase()
    const matches = profiles.filter(p => (!vendor.value || p.vendor === vendor.value) &&
        [p.name,p.vendor,p.material].join(' ').toLowerCase().includes(query)).sort((a,b) => a.name.localeCompare(b.name))
    list.replaceChildren(...matches.map(p => new Option(p.name,p.name)))
    if (matches.length) list.value = matches.some(p => p.name === previous) ? previous : matches[0].name
    $('catalogStatus').textContent = catalog && !matches.length ? t('noPresets') : ''
    swatches()
  }
  function close() {
    request = 0
    if ($('physicalDialog').open) $('physicalDialog').close()
  }
  function open(row = null) {
    const select = $('physicalTarget')
    select.replaceChildren()
    groups.forEach((g,i) => { if (!g.locked) select.add(new Option((i+1)+' · '+matchingTargetLabel(g),i)) })
    if (!select.options.length) return
    if (row !== null || (selected >= 0 && !groups[selected].locked)) select.value = String(row ?? selected)
    select.disabled = row !== null
    catalog = null
    $('catalogPrinter').textContent = ''
    $('presetKind').value = 'system'
    $('presetQuery').value = ''
    filter(true)
    $('catalogStatus').textContent = t('kitPending')
    $('physicalDialog').showModal()
    request = mixedFilaments.requestCatalog()
  }
  function receive(m) {
    if (m.token !== request || !$('physicalDialog').open) return
    if (m.error) { $('catalogStatus').textContent = m.error; return }
    catalog = m
    $('catalogPrinter').textContent = m.machine
    filter(true)
  }
  function bind() {
    $('addPhysical').onclick = () => open()
    $('presetKind').onchange = () => filter(true)
    $('presetVendor').onchange = $('presetQuery').oninput = () => filter()
    $('physicalPreset').onchange = $('physicalTarget').onchange = swatches
    $('physicalHex').oninput = () => showColor(null)
    $('cancelPhysical').onclick = close
    $('confirmPhysical').onclick = () => {
      if (!preset()) return
      const index = Number($('physicalTarget').value)
      const physical = {index,preset:preset().name,hex:$('physicalHex').value,code:chosen?.code || ''}
      close()
      confirmMaterial(index,() => mixedFilaments.plan({physical}))
    }
  }
  return {bind,open,close,receive}
})()
