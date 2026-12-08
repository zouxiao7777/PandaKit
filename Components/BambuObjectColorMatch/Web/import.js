const $ = (id) => document.getElementById(id)
const native = (action, attrs = {}) =>
  window.webkit.messageHandlers.host.postMessage({ action, ...attrs })
const copy = {
  ...mixCopy,
  objectTitle: ['对象配色', 'Object Color Match'], selectedObjects: ['当前所选对象', 'Selected objects'],
  currentProject: ['当前项目', 'Current project'], noCurrentProject: ['尚未选择项目', 'No project selected'],
  changeProject: ['更换项目…', 'Change project…'],
  openProject: ['打开项目…', 'Open project…'], projectPalette: ['使用此项目的耗材', 'Use this project’s filaments'],
  chooseObject: ['请点「选择项目对象…」，勾选要配色的对象。', 'Use Choose project objects to select the objects to recolor.'],
  sharedInstances: ['个实例共用配色', 'instances share this paint'],
  applyObject: ['保存回项目', 'Save to project'], saveCopy: ['另存项目副本…', 'Save project copy…'],
  savedObject: ['已保存到项目。','Saved to the project.'],
  retryObjectReload: ['在原窗口重试载入','Retry in original window'],
  pendingObjectReload: ['已写入 3MF。请处理 Studio 中的提示，然后重试载入。','Saved to the 3MF. Resolve any Studio dialog, then retry loading.'],
  appliedObject: ['已保存，配色已在原 Studio 窗口生效。','Saved and applied in the original Studio window.'],
  objectEmpty: ['打开已保存的 3MF 项目或从 Studio 选择对象。','Open a saved 3MF project or select an object in Studio.'],
  stacked:['上下布局','Stacked'], sideBySide:['左右布局','Side by side'],
  splitWidth:['调整预览区与颜色列表的宽度','Resize preview and color list width'],
  viewColor: ['查看颜色','Inspect color'], pick: ['选取颜色','Pick color'], globalPick: ['全局选取','Global selection'], localPick: ['局部选取','Local selection'],
  objectPick:['对象选取','Object selection'], chooseByName:['按名称选择…','Choose by name…'],
  modelGroup:['模型对象','Model objects'], modelPrefix:['模型对象：','Model object: '],
  chooseModelsTitle:['选择模型对象','Select model objects'], chooseProjectObjects:['选择项目对象…','Choose project objects…'],
  objectsCount:['已选 {n} 个对象','{n} objects selected'], clearSelection:['清空选区','Clear selection'], confirm:['确定','Confirm'],
  objectPickHint:['可连续选取模型对象。保存时每个对象各占一行。','Select model objects, then save. Each object gets its own row.'],
  replaceTitle:['替换对象表面的配色？','Replace surface assignments?'], applyWhole:['应用到整对象','Apply to whole object'],
  replaceMessage:['「{name}」已有全局或局部配色。要用本次耗材覆盖该对象所有未锁定的表面吗？','“{name}” has global or local surface assignments. Apply this filament to all its unlocked surfaces?'],
  deleteModelText:['删除「{name}」后，其表面将恢复底层配色。','Deleting “{name}” restores its underlying surface assignments.'],
  precision: ['色差判定','Color tolerance'], region: ['区域','Region'],
  scope: ['选取范围','Selection scope'], precisionTip: ['越精细，允许的原色差异越小。','Finer allows less variation from the picked color.'],
  browseMode: ['3D 浏览','3D navigation'], previewModes: ['预览操作模式','Preview interaction mode'],
  modeShortcut: ['按 Tab 切换','Press Tab to switch'],
  cameraGestures: ['右键拖动或双指滑动，绕光标下的模型表面点旋转。Shift + 右键拖动或中键拖动平移','Right-drag or slide two fingers to orbit around the surface point under the pointer. Shift + right-drag or middle-drag to pan.'],
  pickMethod:['选取方式','Selection method'],
  colorRange:['按颜色范围','By color range'], boundaryRange:['按表面边界','By surface boundary'],
  manualBrush:['按手动涂抹','Manual brush'], brushDiameter:['球体大小','Sphere size'],
  smallBrush:['小','Small'], largeBrush:['大','Large'],
  brushUnits:['球径按模型外接球直径的千分比计算','Diameter in ‰ of the model’s bounding sphere diameter'],
  selectedRegions:['已选区域','Selected regions'], regionBlocks:['{n} 个独立区块','{n} connected regions'],
  excludeColors:['排除色','Exclude colors'], chooseExclusions:['选择要排除的原色','Choose original colors to exclude'],
  originalList:['原色列表','Original colors'], eyedropper:['取色针','Eyedropper'],
  endSampling:['完成取色','Finish sampling'], doneExclusions:['完成','Done'],
  excludeHelp:['勾选要保护的原色或近似组。排除色只影响接下来的局部选取。','Check the original colors or groups to protect during subsequent local selections.'],
  sampleHelp:['点击模型表面可连续添加原色，按 Esc 完成取色。','Click surfaces to add original colors. Press Esc to finish.'],
  sampledColors:['表面取样（精确原色）','Surface samples (exact colors)'],
  renameRegion:['重命名选区','Rename region'], regionName:['选区名称','Region name'],
  singleBlock:['1 个独立区块','1 connected region'],
  brushHint:['拖动蓝色球体，选取它接触的模型表面。','Drag the blue sphere to select the faces it touches.'],
  brushGestures:['左键涂抹 · {key} + 左键反选 · Shift + 左键擦除','Drag to paint · {key} + drag to toggle · Shift + drag to erase'],
  broad: ['宽泛','Broad'], fine: ['精细','Fine'],
  boundary: ['边界判定','Boundary sensitivity'], strictEdge:['严格','Strict'], smoothEdge:['平滑','Smooth'],
  boundaryTip: ['越严格，越容易在相邻面的颜色变化或折角处停止扩展。','Stricter settings stop growth at smaller color changes or folds between adjacent faces.'],
  pickRangeShortcut: ['{key} + 滚轮 · 向上增大，向下减小','{key} + scroll · Up to increase, down to decrease'],
  gestures: ['左键增加 · {key} + 左键反选 · Shift + 左键减选','Left click to add · {key} + click to toggle · Shift + click to subtract'],
  stepSimplify: ['简化颜色','Simplify colors'], colorMatch: ['颜色匹配','Color matching'],
  objectSnapshot:['查看对象快照','Preview model object'],
  multiRegionName:['多个颜色@区域{n}','Multiple colors @ Region {n}'],
  approxColor:['{name}（{hex}）近似组','{name} ({hex}) group'],
  originalRegionName:['{name}@区域{n}','{name} @ Region {n}'],
  multipleOriginal:['多个颜色','Multiple colors'],
  limitedPalette:['共 {n} 种原色，按面积显示前 {k} 种','{n} original colors · showing the top {k} by area'],
  regionPaletteTitle:['所选区域包含以下 {n} 种颜色','This region contains {n} colors'],
  existingTargets:['目前已有目标颜色','Existing target colors'],
  projectColors:['当前项目耗材颜色','Current project filament colors'],
  noProjectColors:['未读取到当前项目的耗材颜色','No filament colors available from the current project'],
  customColor:['自选颜色','Custom color'], useColor:['使用此色','Use color'],
  regionOverlapTitle:['如何处理重叠区域？','How should overlapping areas be saved?'],
  regionOverlapMessage:['当前选区与{names}重叠。覆盖后，重叠部分归入本次保存的区域。保留已有时，只保存其余部分。','This selection overlaps {names}. Overwrite to include the shared area in this region, or keep existing regions and save only the rest.'],
  keepExisting:['保留已有','Keep existing'], overwriteExisting:['覆盖已有','Overwrite existing'],
  keptRegions:['已保留已有区域，本次没有需要保存的更改。','Existing regions kept. No changes to save.'],
  unassigned: ['暂未匹配耗材','No filament assigned'],
  undo: ['撤销','Undo'], redo: ['重做','Redo'],
  commitDraft: ['保存颜色对象','Save color object'], cancel: ['取消','Cancel'],
  draftHint: ['继续点击可扩大选区，保存后合为一个颜色对象。','Click to add more areas, then save them as one color object.'],
  resetPick:['重置','Reset'], resetPickTip:['恢复到本次选取或编辑开始时的选区','Restore the selection at the start of this edit'],
  sameColorTip:['开启后，每次点击只在相同的简化颜色内扩展。关闭后可跨越简化颜色边界。','Each pick stays within one simplified color when enabled. Turn off to allow it to cross simplified color boundaries.'],
  sameColor:['仅选择同色','Same color only'],
  editHint:['在当前对象上增加或减少选区，完成后保存。','Add or subtract areas, then save the object.'],
  undoObject:['撤销对象操作','Undo object change'], redoObject:['重做对象操作','Redo object change'],
  delete:['删除','Delete'], deleteTitle:['删除颜色对象？','Delete color object?'],
  deleteRegionText:['删除「{name}」后，其区域将恢复底层配色。','Deleting “{name}” restores its underlying surface assignments.'],
  deleteText:['删除「{name}」后，其区域将归入「{target}」。','Deleting “{name}” will return its faces to “{target}”.'],
  lockHelp:['请先解锁颜色对象再重新简化。','Unlock the color objects before simplifying again.'],
  missingLocked:['当前来源缺少已锁定耗材','Locked filament unavailable in this palette'],
  editArea:['编辑选区','Edit region'], lock:['锁定','Lock'], unlock:['解锁','Unlock'],
  globalGroup:['全局颜色对象','Global color objects'], localGroup:['局部颜色对象','Local color objects'],
  objectActions:['对象操作','Object actions'], split:['调整预览区与颜色列表的高度','Resize preview and color list'],
  lockedColor:['已锁定','Locked'], lockedMissing:['当前来源缺少锁定耗材。请恢复耗材来源，或解锁后重新匹配。','Locked filament unavailable. Restore the source or unlock to rematch.'],
  unlockRegroup:['解锁颜色对象后可重新简化','Unlock color objects to regroup'],
  multiRows: ['多选颜色对象','Select color objects'], adopt: ['采用颜色','Use color'],
  chooseColor: ['请选择','Choose a color'], commitMerge: ['合并所选','Merge selected'],
  selectedCount: ['已选','Selected'], mergeHint: ['勾选要合并的对象，再选择要保留的颜色和对应耗材。','Select objects, then choose which color and filament assignment to keep.'],
  globalHint: ['点击模型颜色可定位对应的颜色条目。','Click a model color to find its entry in the list.'],
  localHint: ['悬停预览边界，连续点击可将多个区域加入同一选区。','Hover to preview a boundary. Click successive areas to add them to the same selection.'],
  title: ['导入并配色', 'Import and Match Colors'],
  refine: ['按独立区域细调','Refine individual regions'],
  changeModel: ['更换模型…','Change model…'],
  projectSaved: ['已保存','Saved'], projectUnsaved: ['未保存','Unsaved'], untitledProject: ['未命名项目','Untitled project'],
  step1: ['1　简化颜色','1　Simplify colors'], step2: ['2　耗材匹配','2　Match filaments'],
  raw: ['原模型颜色','Original model colors'], reduced: ['目标打印颜色','Target print colors'],
  next: ['下一步 · 匹配耗材','Next · Match filaments'], auto: ['自动色数','Auto count'],
  smooth: ['边界平滑度','Boundary smoothness'],
  gap: ['合并小于此面积占比的色块','Merge patches below this area'],
  sample: ['使用示例耗材（P1S PLA）','Use example filaments (P1S PLA)'],
  colors: ['色','colors'], simplify: ['颜色简化','Color simplification'],
  simplifyHint: ['编辑列表中的目标颜色，或从原模型选取要补充的区域。','Edit a target color in the list, or pick a region on the original model.'],
  reapply: ['参数已调整，点「应用简化」查看结果。','Parameters changed. Apply simplification to update the preview.'],
  open: ['打开模型…', 'Open Model…'],
  current: ['取当前项目模型', 'Use Project Model'],
  library: ['耗材来源…', 'Filament source…'],
  other: ['从 3MF 读取耗材…', 'Load filaments from 3MF…'],
  refresh: ['刷新', 'Refresh'], running: ['运行中的项目', 'Running projects'],
  devices: ['从设备读取实际耗材', 'Filaments on a printer'],
  searching: ['正在查找已连接的打印机…', 'Finding connected printers…'],
  noDevices: ['没有发现在线且已连接的打印机', 'No connected printers online'],
  noProjects: ['没有打开的项目', 'No open projects'],
  login: ['请先在 Studio 登录拓竹账号，再刷新设备。', 'Sign in to your Bambu account in Studio, then refresh.'],
  directoryDenied: ['无法获取云端设备列表。请在 Studio 的设备页选中打印机，再刷新。', 'The cloud printer list is unavailable. Select a printer in Studio’s Device tab, then refresh.'],
  studioDevice: ['Studio 当前设备', 'Current Studio printer'],
  network: ['设备服务未响应，请检查连接后刷新。','Printer service unavailable. Check the connection and refresh.'],
  before: ['匹配前 · 模型原色', 'Before · source colors'],
  after: ['匹配耗材颜色', 'Matched filament colors'],
  reset: ['复位视角', 'Reset view'],
  mapping: ['模型颜色与耗材', 'Source colors and filaments'],
  all: ['全部颜色', 'All colors'],
  limit: ['目标色数','Target colors'],
  regroup: ['应用简化','Apply simplification'],
  cancelParams: ['取消调整','Cancel changes'],
  selectionLocked: ['选区包含已锁定的颜色对象，请先解锁或调整选区。','Unlock the colors in this selection or adjust the selection.'],
  source: ['目标颜色', 'Target color'],
  addTarget: ['添加到目标颜色','Add to target colors'],
  area: ['表面积占比', 'Surface area'],
  filament: ['匹配的项目耗材', 'Assigned filament'],
  triple: ['三图对照','Compare all three'], views: ['视图','Views'],
  back: ['上一步','Back'], add: ['添加到当前项目','Add to current project'],
  adding: ['正在将配好色的模型添加到 Studio…','Adding the matched model to Studio…'],
  sent: ['已发送到 Studio 项目','Sent to Studio project'], checkStudio: ['Studio 尚未返回，请先检查对象列表','Studio has not replied. Check its object list'],
  target: ['目标项目','Destination'], noTarget: ['请先打开目标 Studio 项目','Open the destination Studio project'],
  height: ['模型高度', 'Model height'],
  studio: ['在 Studio 中打开', 'Open in Studio'],
  save: ['另存 3MF…', 'Save 3MF as…'],
  empty: [
    '打开 OBJ 等模型可对照原色、简化结果和耗材配色。',
    'Open a model to compare the original, simplified, and filament colors.',
  ],
  hint: [
    '拖动旋转，双指滑动平移，捏合缩放。点颜色条目可高亮对应区域。',
    'Drag to orbit. Pan with two fingers and pinch to zoom. Click a color entry to highlight its region.',
  ],
  unavailable: ['尚未读到此 Studio 窗口的耗材。请在「耗材来源」里刷新。','This Studio window’s filament list is unavailable. Refresh under Filament source.'],
  noPalette: ['请选择一个 Bambu 项目作为耗材来源。', 'Choose a Bambu project for its filament list.'],
  reading: ['正在读取模型和贴图…', 'Reading model and textures…'],
  grouping: ['正在分析表面原色…', 'Grouping surface colors…'],
  preparingPreview: ['正在生成模型预览…', 'Preparing model preview…'],
  loadingPalette: ['正在读取项目耗材…', 'Reading project filaments…'],
  saving: ['正在写入逐面的耗材映射…', 'Writing filament assignments to the mesh…'],
  saved: ['已保存', 'Saved'],
  support: ['支撑', 'Support'],
  mixed: ['混色', 'Mixed'],
  choose: ['选择耗材', 'Choose a filament'],
  project: ['耗材来源', 'Filaments'],
  unitless: [
    '原模型没有长度单位，请核对模型高度。',
    'This model has no length unit. Check the model height.',
  ],
  review: ['请对照原色检查小面积细节。','Check small details against the original colors.'],
  projected: [
    '已按近似色预选，可逐行更改。',
    'Closest colors are preselected. Adjust the rows as needed.',
  ],
  restored: ['已恢复上次保存的配色。', 'Saved color assignments restored.'],
  active: ['选中源色', 'Selected source color'],
  faces: ['个三角面', 'faces'],
  failed: ['读取失败', 'Could not read data'],
  regroupHint: ['重新分组会重新计算耗材建议。', 'Regrouping recalculates suggested assignments.'],
}
const objectEntry = new URLSearchParams(location.search).get('entry') === 'object'
let projectFile = '', projectPath = '', projectObjects = [], currentObjects = [], suggestedObjects = [], sourceFileName = '', sourceFilePath = ''
let en = false,
  modelID = '',
  groupID = '',
  paletteID = '',
  info = null,
  groups = [],
  filaments = [],
  choices = [],
  projects = [],
  library = '',
  sourceID = '',
  selected = -1,
  meshReady = null
let pendingObjectReload = false
let phase = '',
  msg = '',
  err = false,
  exporting = false,
  result = '',
  paletteBusy = false,
  paletteUnavailable = false,
  nonce = 0,
  groupLimit = 4,
  restored = false
let step = 1, stats = null, hasGeometry = false, pendingParams = false
let appliedParams = null, groupingLimit = 4
let targetID = '', targetName = '', sentKey = '', pendingInsertion = '', writingToStudio = false
const paneOrder = ['raw', 'reduced', 'after']
const defaultPanes = {1:['raw','reduced'], 2:['reduced','after']}
const preferences = {1:[...defaultPanes[1]], 2:[...defaultPanes[2]]}
const previousPair = {1:[...defaultPanes[1]], 2:[...defaultPanes[2]]}
let geometryData = null
let stage, selection = null, picking = false, revision = 0
let draft = null, mergeRows = null, reportedDraft = false
const excludedRowKeys = new Set(), sampledColors = new Set()
let samplingExclusions = false
// Object snapshots copy symbol properties. Native edit payloads omit them.
const rowIdentity = Symbol('pick row')
let pausedPick = null, reportedPaused = false
function rowKey(index) {
  const row = groups[index]
  return row ? (row[rowIdentity] ??= Symbol()) : null
}
let pickedModels = new Set(), hoveredModel = null
let pastObjects = [], futureObjects = []
const mac = /Mac|iPhone|iPad/.test(navigator.platform)
const selectionModifier = mac ? '⌘' : 'Ctrl'
function modeAvailable() { return !!selection && !mixBusy && !phase && !exporting && !mergeRows }
function pickEnabled() { return modeAvailable() && picking }
function localEnabled() { return pickEnabled() && $('pickScope').value === 'local' }
function brushEnabled() { return localEnabled() && !samplingExclusions && $('pickRangeMode').value === 'brush' }
function modelScope() { return $('pickScope').value === 'object' }
function countObjects(n) { return t('objectsCount').replace('{n}',n) }
function pickControls() {
  const active = pickEnabled()
  $('previewModes').hidden = !selection || !!phase
  $('browseMode').disabled = $('pickMode').disabled = !modeAvailable()
  $('browseMode').setAttribute('aria-pressed',String(!active))
  $('pickMode').setAttribute('aria-pressed',String(active))
  $('pickTools').hidden = !active
  $('pickLabel').textContent = t('pick')
  $('previewDivider').setAttribute('aria-label', t($('workspace').dataset.layout === 'side' ? 'splitWidth' : 'split'))
  $('pickScope').querySelector('[value="object"]').disabled = !info?.modelObjects?.length
  if (modelScope() && !info?.modelObjects?.length) $('pickScope').value = 'global'
  $('pickScope').disabled = exporting || !!draft || !!mergeRows || pickedModels.size > 0
  $('modelPickTools').hidden = !modelScope()
  $('modelPickCount').textContent = countObjects(pickedModels.size)
  $('saveModels').disabled = $('clearModels').disabled = !pickedModels.size || mixBusy || exporting
  $('chooseModels').disabled = mixBusy || exporting
  $('pickScope').setAttribute('aria-label', t('scope'))
  const local = localEnabled()
  if (!local) samplingExclusions = false
  $('exclusionTools').hidden = !local
  const excluding = $('excludeColors').checked
  $('chooseExclusions').hidden = $('sampleExclusion').hidden = !excluding
  $('sampleExclusion').textContent = t(samplingExclusions ? 'endSampling' : 'eyedropper')
  $('sampleExclusion').setAttribute('aria-pressed',String(samplingExclusions))
  $('model').classList.toggle('samplingExclusions',samplingExclusions)
  const method = $('pickRangeMode').value
  $('sameColorControl').hidden = !local || method !== 'color'
  $('precisionPanel').hidden = method !== 'color'
  $('boundaryPanel').hidden = method !== 'boundary'
  $('brushPanel').hidden = $('brushUnits').hidden = method !== 'brush'
  $('precisionControl').hidden = $('selectedRegions').hidden = !local
  if (local) {
    const count = draft ? selection.countRegions(draft) : 0
    $('regionCount').value = t(count === 1 ? 'singleBlock' : 'regionBlocks').replace('{n}', count.toLocaleString(en ? 'en' : 'zh-CN'))
  }
  if ($('pickTools').hidden || $('sameColorControl').hidden) hideSameColorTip()
  $('selectionGestures').hidden = !active || (!modelScope() && !localEnabled())
  $('selectionGestures').textContent = t(brushEnabled() ? 'brushGestures' : 'gestures').replace('{key}',selectionModifier)
  if (samplingExclusions) $('selectionGestures').textContent = t('sampleHelp')
  if (!localEnabled()) $('wheelValue').hidden = true
  stage?.setSelectionVisible(picking || !!mergeRows)
  $('draftControls').hidden = !draft
  $('commitDraft').textContent = t(step === 1 && (draft?.target ?? -1) < 0 ? 'addTarget' : 'commitDraft')
  if (draft) {
    $('resetPick').disabled = !draft.changedFaces
    $('resetPick').title = t('resetPickTip')
    $('undoPick').disabled = !draft.parts.length
    $('redoPick').disabled = !draft.redoParts.length
    $('commitDraft').disabled = !draft.changedFaces
  }
  $('model').classList.toggle('picking',active)
  let hint = step === 1 ? 'simplifyHint' : 'hint'
  if (mergeRows) hint = 'mergeHint'
  else if (active) {
    if (samplingExclusions) hint = 'sampleHelp'
    else if (brushEnabled()) hint = 'brushHint'
    else if (draft) hint = draft.target >= 0 ? 'editHint' : 'draftHint'
    else hint = modelScope() ? 'objectPickHint' : localEnabled() ? 'localHint' : 'globalHint'
  }
  $('hint').textContent = t(hint)
}
function setPreviewMode(pick) {
  if (picking === pick) return
  stage?.cancelBrushStroke()
  stage?.clearHover(false)
  stage?.setBrowseFilter()
  if (!pick) {
    const row = groups[selected]
    const globalFace = row && !row.region && !row.modelObject ? selection.base.indexOf(selected) : -1
    pausedPick = {draft, models:pickedModels, target:rowKey(draft?.target), selected:rowKey(selected), globalFace}
    draft = null
    pickedModels = new Set()
    selected = -1
    stage?.markFaces(null)
  } else if (pausedPick) {
    const paused = pausedPick
    pausedPick = null
    draft = paused.draft
    pickedModels = paused.models
    selected = groups.findIndex(g => g[rowIdentity] === paused.selected)
    if (selected < 0 && paused.globalFace >= 0) selected = selection.base[paused.globalFace]
    if (draft) {
      const target = groups.findIndex(g => g[rowIdentity] === paused.target)
      if (draft.target >= 0 && target < 0) {
        // The edited region was removed in Browse. Keep the faces as a new selection.
        const faces = draft.faces()
        draft = new RegionDraft(selection.owner.length)
        if (faces.length) draft.add(faces[0],{faces})
      } else draft.target = target
      stage?.markFaces(draft.covered,draft.size)
    }
  } else selected = -1
  picking = pick
  if (pickedModels.size) showPickedModels()
  else rows()
  if (pickEnabled()) stage?.queueHover()
}
function localCandidate(face, operation = 'add') {
  const colorRange = $('pickRangeMode').value === 'color'
  const value = $(colorRange ? 'precision' : 'boundary').valueAsNumber
  // Both sliders run from strictest (1) to broadest (100). The flood fill uses 100 to 0.
  const precision = Math.round((100 - value) * 100 / 99)
  return selection.candidate(face, colorRange ? precision : 0, draft, operation,
    colorRange && $('sameColor').checked, colorRange ? 0 : precision)
}
function brushContact(face, pointer) {
  if (!brushEnabled() || face < 0 || !pointer) return null
  const point = stage.surfacePoint(face,pointer)
  if (!point) return null
  const radius = selection.brushRadius($('brushDiameter').valueAsNumber)
  return {point, radius, faces:selection.brushFaces(point,radius)}
}
function mirrorPointer(pointer) {
  const layer = $('peerPointers'), count = stage?.panes.length || 0
  const box = layer.parentElement.getBoundingClientRect()
  const x = pointer?.clientX - box.left, y = pointer?.clientY - box.top
  layer.hidden = !(stage?.ranges.length && count > 1 && x >= 0 && x < box.width && y >= 0 && y < box.height)
  if (layer.hidden) return
  const width = box.width / count, active = Math.floor(x / width)
  while (layer.childElementCount < count) {
    const marker = document.createElement('i')
    marker.className = 'peerPointer'
    layer.append(marker)
  }
  Array.from(layer.children).forEach((marker,i) => {
    marker.hidden = i === active || i >= count
    if (!marker.hidden) marker.style.transform = 'translate(' + (x + (i-active)*width) + 'px,' + y + 'px)'
  })
}
const canvas = $('model')
for (const event of ['pointerenter','pointermove']) canvas.addEventListener(event,e => mirrorPointer(e.pointerType === 'touch' ? null : e))
for (const event of ['pointerleave','pointercancel']) canvas.addEventListener(event,() => mirrorPointer(null))
window.addEventListener('blur',() => mirrorPointer(null))
function hover(face, pointer) {
  if (!stage) return
  const owner = pickEnabled() && face >= 0 ? selection.owner[face] : undefined
  const local = owner !== undefined && localEnabled()
  const object = owner !== undefined && modelScope() ? selection.objectAt(face) : null
  const sourceRow = groups[owner]?.modelObject ? selection.base[face] : owner
  const next = owner === undefined || local || object ? undefined : sourceRow
  if (stage.hovered !== next) {
    stage.hovered = next
    stage.draw()
  }
  if (object && hoveredModel?.id !== object.id) {
    const faces = selection.facesForObject(object.id)
    hoveredModel = {id:object.id, faces, edges:new Uint8Array(faces.length)}
  }
  const brush = brushEnabled()
  const contact = brush ? brushContact(face,pointer) : null
  stage.setBrushCursor(contact?.point,contact?.radius,pointer)
  const candidate = contact ? {faces:contact.faces, edges:new Uint8Array(contact.faces.length)} :
    local && !brush && !samplingExclusions ? localCandidate(face) : null
  stage.previewRegion(object ? hoveredModel : candidate)
  const cards = $('pickCards')
  cards.hidden = owner === undefined || !pointer || brush
  if (cards.hidden) return
  const box = stage.canvas.getBoundingClientRect()
  const paneWidth = box.width / stage.panes.length
  const offsetX = (pointer.clientX - box.left) % paneWidth
  const group = groups[owner]
  const slot = filaments.find(f => f.id === choices[owner]) || group.lockedMaterial
  if (cards.childElementCount !== stage.panes.length)
    cards.replaceChildren(...stage.panes.map(() => filamentPicker.createCard('preview-color-card')))
  stage.panes.forEach((pane,i) => {
    let info
    if (samplingExclusions) {
      const hex = selection.faceHex(face)
      info = {hex,name:colorName(hex,en)}
    } else if (pane === 'after') {
      info = slot ? filamentPicker.details(slot,filaments) : {name:t('unassigned')}
    } else {
      let hex = selection.target.colors[selection.target.ids[face]].hex
      if (pane === 'raw') {
        const rgb = geometryData.rgb
        const k = face * 3
        hex = '#' + ((rgb[k] << 16) | (rgb[k+1] << 8) | rgb[k+2]).toString(16).padStart(6,'0').toUpperCase()
      }
      info = {hex, name:colorName(hex,en), series:object?.name}
    }
    const card = cards.children[i]
    filamentPicker.fillCard(card,info)
    card.style.maxWidth = Math.min(250,paneWidth-8) + 'px'
    const paneLeft = box.left + i*paneWidth
    const left = Math.max(4,Math.min(offsetX-card.offsetWidth/2,paneWidth-card.offsetWidth-4))
    card.style.left = (paneLeft + left) + 'px'
    card.style.top = Math.max(3,pointer.clientY-card.offsetHeight-12) + 'px'
  })
}
function filterRow(id, scroll) {
  if (!picking) stage?.setBrowseFilter(id, !!groups[id]?.region)
  select(id,scroll)
}
function browsePick(face) {
  if (picking || !modeAvailable() || paletteBusy) return
  const owner = selection.owner[face]
  const row = face < 0 ? -1 : groups[owner]?.region ? owner : selection.base[face]
  filterRow(row,true)
}
function pickOperation(event) {
  return event?.shiftKey ? 'subtract' : (mac ? event?.metaKey : event?.ctrlKey) ? 'toggle' : 'add'
}
let brushStroke = null, brushUpdateFrame = 0
function refreshDraft() {
  if (!draft) return
  stage.markFaces(draft.covered,draft.size)
  pickControls()
}
function brushStart(face,event) {
  brushStroke = {operation:pickOperation(event), started:false, created:false}
  brushMove(face,event)
}
function brushMove(face,event) {
  if (!brushStroke) return
  const contact = brushContact(face,event)
  if (!contact?.faces.length) return
  if (!brushStroke.started) {
    if (!draft) {
      if (brushStroke.operation === 'subtract') return
      startDraft(-1)
      brushStroke.created = true
    }
    draft.beginStroke(brushStroke.operation)
    brushStroke.started = true
  }
  stage.setBrushCursor(contact.point,contact.radius,event)
  if (draft.extendStroke(contact.faces,face) && !brushUpdateFrame)
    brushUpdateFrame = requestAnimationFrame(() => { brushUpdateFrame = 0; refreshDraft() })
}
function brushEnd(cancelled) {
  const stroke = brushStroke
  brushStroke = null
  cancelAnimationFrame(brushUpdateFrame)
  brushUpdateFrame = 0
  if (!stroke?.started || !draft) return
  if (cancelled) draft.cancelStroke()
  else draft.endStroke()
  if (stroke.created && !draft.changedFaces) {
    draft = null
    stage.markFaces(null)
    rows()
  } else refreshDraft()
}
function commitFace(face, event) {
  if (!pickEnabled() || brushEnabled()) return
  if (samplingExclusions) {
    if (face >= 0) {
      sampledColors.add(parseInt(selection.faceHex(face).slice(1),16))
      updateExclusions()
    }
    return
  }
  const operation = pickOperation(event)
  if (face < 0) { if (!draft && operation === 'add') select(-1,false); return }
  const owner = selection.owner[face]
  if (modelScope()) {
    const object = selection.objectAt(face)
    if (!object) return
    if (operation === 'subtract' || (operation === 'toggle' && pickedModels.has(object.id))) pickedModels.delete(object.id)
    else pickedModels.add(object.id)
    showPickedModels()
    return
  }
  if (!localEnabled()) {
    const row = groups[owner].modelObject ? selection.base[face] : owner
    if (operation !== 'subtract' || selected === row)
      select(operation !== 'add' && selected === row ? -1 : row,true)
    return
  }
  const candidate = localCandidate(face,operation)
  if (!candidate) return
  if (!draft && operation === 'subtract') return
  if (!draft) startDraft(-1)
  draft.add(face, candidate, operation)
  stage.markFaces(draft.covered,draft.size)
  pickControls()
}
function showPickedModels() {
  const mask = new Uint8Array(selection.owner.length)
  let total = 0
  for (const object of info.modelObjects) {
    if (!pickedModels.has(object.id)) continue
    mask.fill(1,object.start,object.start + object.count)
    total += object.count
  }
  selected = -1
  stage.markFaces(mask,total)
  rows()
}
$('clearModels').onclick = () => { pickedModels.clear(); showPickedModels() }
$('saveModels').onclick = () => {
  if (!pickedModels.size) return
  const before = objectState(), oldCount = groups.length
  const saved = selection.saveModelObjects([...pickedModels])
  for (let i = oldCount; i < groups.length; i++) choices[i] = inheritedFilament(groups[i],groups[i].parent)
  pickedModels.clear()
  stage.clearHover()
  if (groups.length !== oldCount) {
    recordObjectChange(before)
    regionChanged(saved[0] ?? -1)
  } else {
    stage.markFaces(null)
    selected = saved[0] ?? -1
    rows()
  }
}
function refreshFaceColors() {
  selection.refreshTarget()
  stage.setFaceOwners(selection.owner,selection.base,groups,selection.target.ids)
}
function regionChanged(id) {
  revision++
  selected = id
  refreshFaceColors()
  msg = result = ''
  rows()
  select(id,true)
}
function groupName(g, colors = selection?.colorsForRegion(g) || []) {
  if (g.modelObject) return t('modelPrefix') + g.objectName
  if (colors.length > 1) return t('multiRegionName').replace('{n}',g.region)
  const name = colorName(colors[0] || g.hex,en)
  return g.region ? name + ' @ ' + t('region') + ' ' + g.region : name
}
function sourceLabel(g, colors = selection?.colorsForRegion(g) || []) {
  const name = groupName(g,colors)
  return g.modelObject || colors.length > 1 ? name : name + ' · ' + (colors[0] || g.hex)
}
function matchingTargetHex(g) {
  const colors = selection?.colorsForRegion(g)
  return colors?.length === 1 ? colors[0] : g.hex
}
function matchingTargetLabel(g) {
  return groupName(g) + ' · ' + matchingTargetHex(g)
}
let previewError = ''
try {
  stage = new MeshPreview($('model'), commitFace, {enabled:pickEnabled, hover, browsePick, adjustWheel,
    brushEnabled, brushStart, brushMove, brushEnd})
} catch (e) {
  previewError = msg = e.message
  err = true
}
function t(key) {
  return copy[key][en ? 1 : 0]
}
function objectState() {
  if (paletteID) native('rememberPalette',{id:paletteID})
  groups.forEach((_,index) => rowKey(index))
  return {
    groups:groups.map(g => ({...g})), edits:selection.edits.slice(), choices:choices.slice(),
    manual:groups.map(g => manualChoices.has(g)), selected, paletteID, filaments,
    mixWorkspace, extendedPalette, mixing:$('allowMix').checked, scope:$('recipeScope').value
  }
}
function recordObjectChange(before) {
  pastObjects.push(before)
  futureObjects = []
  result = msg = ''
  native('dirty',{value:true})
}
function undoObject(redo) {
  const from = redo ? futureObjects : pastObjects
  if (!from.length || pickedModels.size || draft || mergeRows || mixBusy || exporting || paletteBusy) return
  const snapshot = from.pop()
  const destination = redo ? pastObjects : futureObjects
  destination.push(objectState())
  if (snapshot.paletteID !== paletteID) native('restoreObjectPalette',{id:snapshot.paletteID})
  paletteID = snapshot.paletteID
  filaments = snapshot.filaments
  mixWorkspace = snapshot.mixWorkspace
  extendedPalette = snapshot.extendedPalette
  $('allowMix').checked = snapshot.mixing
  $('recipeScope').value = snapshot.scope
  groups.splice(0,groups.length,...snapshot.groups.map(g => ({...g})))
  selection.edits = snapshot.edits.slice()
  selection.restoreFaces(selection.edits)
  choices = snapshot.choices.slice()
  manualChoices = new WeakSet(groups.filter((_,i) => snapshot.manual[i]))
  revision++
  stage.clearHover()
  refreshFaceColors()
  selected = snapshot.selected
  msg = result = ''
  native('dirty',{value:true})
  rows()
}
function materialIdentity(f, palette) {
  const identity = row => [row.name,row.hex,!!row.support,row.mixFamily || '']
  const parts = f.mixed && f.components ? f.components.split(',').map((slot,i) =>
    [palette.find(row => row.id === Number(slot)), Number(f.ratios.split(',')[i])]) : []
  return JSON.stringify([identity(f),parts.map(([row,weight]) => [row && identity(row),weight])])
}
function rowButton(key, action, disabled) {
  const button = document.createElement('button')
  button.textContent = t(key)
  button.disabled = disabled
  button.onclick = action
  return button
}
const targetMenu = $('targetColorMenu')
let targetEditor = null, projectColorRequest = 0
function closeTargetMenu(restoreFocus = false) {
  if (!targetEditor) return
  const {button} = targetEditor
  targetEditor = null
  targetMenu.hidePopover?.()
  targetMenu.hidden = true
  button.setAttribute('aria-expanded','false')
  if (restoreFocus) button.focus({preventScroll:true})
}
function applyTargetColor(hex) {
  if (!targetEditor) return
  const {i,group} = targetEditor
  closeTargetMenu(true)
  if (groups[i] !== group || group.locked || (group.sourceColor && group.hex === hex)) return
  const before = objectState()
  selection.redefineColor(i,hex)
  if (!manualChoices.has(group)) choices[i] = nearestFilament(hex)
  recordObjectChange(before)
  regionChanged(i)
}
function namedColor(name,hex) {
  const named = document.createElement('span'), code = document.createElement('span')
  named.className = 'named'
  code.className = 'code'
  code.textContent = hex
  named.append(name,code)
  return named
}
function targetOption(hex,name,detail = '') {
  const button = document.createElement('button')
  button.type = 'button'
  button.className = 'colorOption'
  button.append(swatch(hex),namedColor(name,hex))
  if (detail) {
    const note = document.createElement('small')
    note.textContent = detail
    button.append(note)
  }
  button.onclick = () => applyTargetColor(hex)
  return button
}
function showProjectColors(items) {
  const options = items.map(f => {
    const {hex,name,series} = filamentPicker.details(f,items)
    return targetOption(hex.toUpperCase(),name,['#'+f.id,series].filter(Boolean).join(' · '))
  })
  $('projectColors').replaceChildren(...(options.length ? options : [t('noProjectColors')]))
}
function positionTargetMenu() {
  if (!targetEditor) return
  const rect = targetEditor.button.getBoundingClientRect(), margin = 6
  const above = rect.top - margin*2, below = innerHeight - rect.bottom - margin*2
  const up = below < targetMenu.scrollHeight && above > below
  targetMenu.style.maxHeight = Math.max(40,up ? above : below) + 'px'
  targetMenu.style.left = Math.max(margin,Math.min(rect.left,innerWidth - targetMenu.offsetWidth - margin)) + 'px'
  targetMenu.style.top = (up ? rect.top - margin - targetMenu.offsetHeight : rect.bottom + margin) + 'px'
}
function openTargetMenu(i,button) {
  if (targetEditor?.button === button) { closeTargetMenu(true); return }
  closeTargetMenu()
  const group = groups[i], colors = selection.colorsForRegion(group)
  const hex = (colors[0] || group.hex).toUpperCase()
  targetEditor = {i,group,button,request:++projectColorRequest}
  const existing = new Map()
  for (const g of groups) {
    const assigned = selection.colorsForRegion(g)
    if (g.modelObject && !g.sourceColor) continue
    for (const value of assigned.length ? assigned : [g.hex]) {
      const key = value.toUpperCase()
      if (!existing.has(key)) existing.set(key,assigned.length === 1 && g.region ? groupName(g,assigned) : colorName(key,en))
    }
  }
  $('existingTargets').replaceChildren(...Array.from(existing,([color,name]) => targetOption(color,name)))
  if (!mixWorkspace && !extendedPalette && (objectEntry ? sourceID === 'object' : targetID && sourceID === targetID)) {
    showProjectColors(filaments)
  } else {
    $('projectColors').textContent = t('loadingPalette')
    native('targetProjectColors',{request:targetEditor.request})
  }
  $('targetHex').value = $('targetSwatch').value = hex
  $('targetName').textContent = colorName(hex,en)
  targetMenu.setAttribute('aria-label',t('source'))
  targetMenu.hidden = false
  targetMenu.showPopover?.()
  button.setAttribute('aria-expanded','true')
  positionTargetMenu()
  targetMenu.scrollTop = 0
  targetMenu.querySelector('button')?.focus({preventScroll:true})
}
$('targetSwatch').oninput = () => {
  const hex = $('targetSwatch').value.toUpperCase()
  $('targetHex').value = hex
  $('targetName').textContent = colorName(hex,en)
}
$('targetHex').oninput = () => {
  const field = $('targetHex')
  if (!field.validity.valid) { $('targetName').textContent = '—'; return }
  const hex = '#' + field.value.replace(/^#/,'').toUpperCase()
  $('targetSwatch').value = hex
  $('targetName').textContent = colorName(hex,en)
}
$('customColorForm').onsubmit = event => {
  event.preventDefault()
  applyTargetColor('#' + $('targetHex').value.replace(/^#/,'').toUpperCase())
}
targetMenu.onkeydown = event => {
  if (event.key === 'Escape') { event.preventDefault(); closeTargetMenu(true); return }
  if (!event.target.matches('.colorOption') || !['ArrowDown','ArrowUp'].includes(event.key)) return
  event.preventDefault()
  const buttons = Array.from(targetMenu.querySelectorAll('.colorOption'))
  buttons[(buttons.indexOf(event.target) + (event.key === 'ArrowDown' ? 1 : -1) + buttons.length) % buttons.length].focus()
}
function dismissTargetMenu(event) {
  if (targetEditor && !targetMenu.contains(event.target) && !targetEditor.button.contains(event.target)) closeTargetMenu()
}
document.addEventListener('pointerdown',dismissTargetMenu)
document.addEventListener('focusin',dismissTargetMenu)
window.addEventListener('resize',positionTargetMenu)
$('tableArea').addEventListener('scroll',() => closeTargetMenu())
function toggleLock(i) {
  const g = groups[i], slot = filaments.find(f => f.id === choices[i])
  const before = objectState()
  const material = slot && {...slot, identity:materialIdentity(slot,filaments)}
  selection.setLocked(i,!g.locked,material)
  if (!g.locked && slot?.mixed && !$('allowMix').checked) {
    choices[i] = nearestFilament(matchingTargetHex(g))
    manualChoices.delete(g)
  }
  recordObjectChange(before)
  revision++
  rows()
}
function confirmDelete(i) {
  const target = selection.replacement(i)
  if (target == null || target < 0 || groups[i].locked) return
  $('deleteMessage').textContent = t(groups[i].modelObject ? 'deleteModelText' : groups[i].region ? 'deleteRegionText' : 'deleteText').replace('{name}',groupName(groups[i])).replace('{target}',groupName(groups[target]))
  $('deleteObject').onclick = () => {
    $('deleteDialog').close()
    const before = objectState()
    if (step === 1 && !groups[i].region && !groups[i].modelObject) selection.redefineColor(target,groups[target].hex)
    const next = selection.remove(i,target)
    choices.splice(i,1)
    recordObjectChange(before)
    regionChanged(next)
  }
  $('deleteDialog').showModal()
}
$('keepObject').onclick = () => $('deleteDialog').close()
$('undoObject').onclick = () => undoObject(false)
$('redoObject').onclick = () => undoObject(true)
function inheritedFilament(group, parent) {
  const slot = choices[parent] || 0
  if (!$('allowMix').checked && filaments.some(f => f.id === slot && f.mixed)) return nearestFilament(matchingTargetHex(group))
  return slot
}
function nearestFilament(hex, candidates = filaments.filter(f => !f.support && !f.mixed), labs = candidates.map(f => hexLab(f.hex))) {
  let best = 0,
    min = Infinity
  const a = hexLab(hex)
  labs.forEach((b, i) => {
    const d = a.reduce((s, n, j) => s + (n - b[j]) ** 2, 0)
    if (d < min) {
      min = d
      best = candidates[i].id
    }
  })
  return best
}
function suggest() {
  restored = false
  const candidates = filaments.filter((f) => !f.support && !f.mixed),
    labs = candidates.map((f) => hexLab(f.hex))
  choices = groups.map((g) => {
    if (g.locked) {
      const saved = g.lockedMaterial
      if (!saved) return 0
      const same = candidates => candidates.find(f => materialIdentity(f,filaments) === saved.identity)
      return (same(filaments.filter(f => f.id === saved.id)) || same(filaments))?.id || 0
    }
    return nearestFilament(g.hex,candidates,labs)
  })
  result = ''
  rows()
}
function swatch(hex) {
  const el = document.createElement('span')
  el.className = 'swatch'
  el.style.background = hex || 'transparent'
  return el
}
function confirmMaterial(i, apply) {
  if (!groups[i].modelObject || !selection.objectConflict(i)) { apply(); return }
  const dialog = $('replacePaintDialog'), current = selection
  $('replacePaintMessage').textContent = t('replaceMessage').replace('{name}',groups[i].objectName)
  dialog.returnValue = ''
  dialog.onclose = () => { if (selection === current && dialog.returnValue === 'apply') apply() }
  dialog.showModal()
}
function applyMaterialCoverage(i) {
  if (groups[i].modelObject) selection.applyModelMaterial(i)
  else if (!groups[i].region) selection.applyGlobalMaterial(i)
  stage.clearHover(false)
  refreshFaceColors()
  revision++
}
let snapshotStage, snapshotObject
function hideObjectSnapshot() { $('objectSnapshot').hidden = true }
function showObjectSnapshot(badge, obj) {
  const tip = $('objectSnapshot')
  tip.hidden = false
  tip.querySelector('strong').textContent = obj.name
  const faces = new Uint32Array(geometryData.f,obj.start*12,obj.count*3)
  const vertices = new Float32Array(geometryData.v)
  const changed = snapshotObject !== obj
  if (changed) {
    snapshotStage ??= new MeshPreview(tip.querySelector('canvas'),null)
    const bounds = [Infinity,Infinity,Infinity,-Infinity,-Infinity,-Infinity]
    for (const vertex of faces) {
      for (let axis=0; axis<3; axis++) {
        const v = vertices[vertex*3+axis]
        bounds[axis] = Math.min(bounds[axis],v)
        bounds[axis+3] = Math.max(bounds[axis+3],v)
      }
    }
    const rgb = geometryData.rgb.subarray(obj.start*3,(obj.start+obj.count)*3)
    snapshotStage.panes = ['raw']
    snapshotStage.geometry(geometryData.v,faces,new Uint8Array(obj.count),bounds,rgb)
    snapshotStage.colors([{hex:'#FFFFFF'}],[],[])
    snapshotObject = obj
  }
  if (changed || snapshotStage.az !== stage.az || snapshotStage.el !== stage.el ||
      snapshotStage.fitAspect !== snapshotStage.canvas.clientWidth/snapshotStage.canvas.clientHeight) {
    snapshotStage.fitFaces(vertices,faces,stage.az,stage.el)
  }
  snapshotStage.draw()
  positionRowTip(badge,tip)
}
function positionRowTip(badge,tip) {
  const rect = badge.getBoundingClientRect(), gap = 7
  const left = rect.left+(rect.width-tip.offsetWidth)/2
  const top = rect.top > tip.offsetHeight+gap ? rect.top-tip.offsetHeight-gap : rect.bottom+gap
  tip.style.left = Math.max(gap,Math.min(left,innerWidth-tip.offsetWidth-gap))+'px'
  tip.style.top = Math.max(gap,Math.min(top,innerHeight-tip.offsetHeight-gap))+'px'
}
function modelBadge(obj) {
  const badge = document.createElement('button')
  badge.type = 'button'
  badge.className = 'modelBadge'
  badge.setAttribute('aria-label',t('objectSnapshot')+' · '+obj.name)
  badge.setAttribute('aria-describedby','objectSnapshot')
  badge.innerHTML = '<svg viewBox="0 0 24 24" aria-hidden="true"><use href="#modelCube"/></svg>'
  badge.onpointerenter = badge.onfocus = () => showObjectSnapshot(badge,obj)
  badge.onpointerleave = badge.onblur = hideObjectSnapshot
  badge.onkeydown = e => { if (e.key === 'Escape') hideObjectSnapshot() }
  return badge
}
document.addEventListener('scroll',hideObjectSnapshot,true)
window.addEventListener('resize',hideObjectSnapshot)
window.addEventListener('blur',hideObjectSnapshot)
const paletteTip = $('regionPalette')
let paletteHideTimer
function hideRegionPalette() {
  clearTimeout(paletteHideTimer)
  paletteTip.hidden = true
}
function leaveRegionPalette() {
  clearTimeout(paletteHideTimer)
  paletteHideTimer = setTimeout(hideRegionPalette,180)
}
function paletteBadge(colors, name, total = colors.length) {
  const badge = document.createElement('button')
  badge.type = 'button'
  badge.className = 'paletteBadge'
  badge.setAttribute('aria-label',name)
  badge.setAttribute('aria-describedby','regionPalette')
  badge.append(filamentPicker.colorWheel(colors))
  badge.onpointerenter = badge.onfocus = () => {
    clearTimeout(paletteHideTimer)
    paletteTip.querySelector('strong').textContent = (total > colors.length ? t('limitedPalette') : t('regionPaletteTitle')).replace('{n}',total).replace('{k}',colors.length)
    const list = paletteTip.querySelector('ul')
    list.replaceChildren(...colors.map(hex => {
      const item = document.createElement('li'), code = document.createElement('code')
      code.textContent = hex
      item.append(swatch(hex),document.createTextNode(colorName(hex,en)),code)
      return item
    }))
    paletteTip.hidden = false
    list.scrollTop = 0
    positionRowTip(badge,paletteTip)
  }
  badge.onpointerleave = leaveRegionPalette
  badge.onblur = hideRegionPalette
  badge.onkeydown = e => {
    if (paletteTip.hidden) return
    if (e.key === 'Escape') hideRegionPalette()
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault()
      paletteTip.querySelector('ul').scrollBy(0,e.key === 'ArrowDown' ? 32 : -32)
    }
  }
  return badge
}
paletteTip.onpointerenter = () => clearTimeout(paletteHideTimer)
paletteTip.onpointerleave = leaveRegionPalette
document.addEventListener('scroll',e => { if (!paletteTip.contains(e.target)) hideRegionPalette() },true)
window.addEventListener('resize',hideRegionPalette)
window.addEventListener('blur',hideRegionPalette)
function originalColorCell(cell, group, summary, index, selectRow) {
  cell.className = 'originalColor'
  cell.dataset.label = t('raw')
  const line = document.createElement('div')
  line.className = 'originalEntry'
  line.append(index)
  cell.append(line)
  const {colors, count, approximate} = summary
  if (!colors.length) { line.append(group.regionName || '—'); return }
  const hex = colors[0]
  const name = originalColorName(group,summary)
  const label = document.createElement('span')
  label.className = 'named'
  label.textContent = name
  if (count > 1) {
    const badge = paletteBadge(colors,name,count)
    line.append(badge,label)
  } else {
    if (!approximate) {
      const code = document.createElement('span')
      code.className = 'code'
      code.textContent = hex
      label.append(code)
    }
    line.append(swatch(hex),label)
  }
  cell.onclick = selectRow
}
function originalColorName(group, {colors, count, approximate}) {
  if (group.regionName && group.region) return group.regionName
  if (count > 1) return group.region ? t('multiRegionName').replace('{n}',group.region) : t('multipleOriginal')
  if (!colors.length) return groupName(group)
  const hex = colors[0], name = colorName(hex,en)
  if (group.region) return t('originalRegionName').replace('{name}',name).replace('{n}',group.region)
  return approximate ? t('approxColor').replace('{name}',name).replace('{hex}',hex) : name
}
function renameRegion(i) {
  const group = groups[i], dialog = $('renameDialog'), input = $('regionNameInput')
  if (!group?.region || dialog.open) return
  input.value = group.regionName || ''
  input.placeholder = originalColorName({...group,regionName:''},selection.originalColorSummaries()[i])
  dialog.returnValue = ''
  dialog.onclose = () => {
    if (dialog.returnValue !== 'apply' || groups[i] !== group) return
    const before = objectState()
    if (!selection.renameRegion(i,input.value)) return
    recordObjectChange(before)
    regionChanged(i)
  }
  dialog.showModal()
  input.focus()
  input.select()
}
$('cancelRename').onclick = () => $('renameDialog').close('cancel')
function updateExclusions() {
  const ids = new Set()
  if (excludedRowKeys.size) groups.forEach((g,i) => {
    if (excludedRowKeys.has(g[rowIdentity])) ids.add(i)
  })
  $('chooseExclusions').textContent = t('originalList') + ' (' + (ids.size + sampledColors.size) + ')'
  const on = $('excludeColors').checked
  selection?.setExclusions(on ? ids : new Set(),on ? sampledColors : new Set())
}
function refreshExclusionPreview() {
  updateExclusions()
  stage?.clearHover(false)
  pickControls()
  stage?.queueHover()
}
$('excludeColors').onchange = () => {
  samplingExclusions = false
  refreshExclusionPreview()
}
$('sampleExclusion').onclick = () => {
  samplingExclusions = !samplingExclusions
  refreshExclusionPreview()
  if (samplingExclusions) canvas.focus({preventScroll:true})
}
$('chooseExclusions').onclick = () => {
  samplingExclusions = false
  refreshExclusionPreview()
  const list = $('exclusionOptions')
  list.replaceChildren()
  const option = (set,key,name,colors) => {
    const label = document.createElement('label'), check = document.createElement('input')
    check.type = 'checkbox'
    check.checked = set.has(key)
    check.onchange = () => {
      if (check.checked) set.add(key)
      else set.delete(key)
      refreshExclusionPreview()
    }
    label.append(check,swatch(colors[0]))
    label.append(document.createTextNode(name))
    list.append(label)
  }
  const summaries = selection.originalColorSummaries()
  groups.forEach((g,i) => {
    if (g.modelObject || !summaries[i].colors.length) return
    const name = originalColorName(g,summaries[i])
    option(excludedRowKeys,rowKey(i),String(i+1).padStart(2,'0') + ' · ' + name,summaries[i].colors)
  })
  if (sampledColors.size) {
    const heading = document.createElement('strong')
    heading.textContent = t('sampledColors')
    list.append(heading)
    for (const rgb of sampledColors) {
      const hex = '#' + rgb.toString(16).padStart(6,'0').toUpperCase()
      option(sampledColors,rgb,colorName(hex,en) + ' · ' + hex,[hex])
    }
  }
  $('exclusionsDialog').showModal()
}
function rows() {
  updateExclusions()
  closeTargetMenu()
  hideObjectSnapshot()
  hideRegionPalette()
  filamentPicker.close()
  const available = $('allowMix').checked ? filaments : filaments.filter(f=>!f.mixed)
  const body = $('rows')
  body.replaceChildren()
  const rawRows = selection?.originalColorSummaries()
  const mergeableCount = groups.filter(g => !g.modelObject && !g.locked).length
  const kind = g => g.modelObject ? 'modelGroup' : g.region ? 'localGroup' : 'globalGroup'
  for (const group of ['globalGroup','localGroup','modelGroup']) {
    const members = groups.map((g,i) => ({g,i})).filter(({g}) => kind(g) === group)
    if (!members.length) continue
    const header = body.insertRow()
    header.className = 'objectGroup'
    const heading = document.createElement('th')
    heading.colSpan = step === 1 ? 4 : 5
    heading.textContent = t(group)
    header.append(heading)
    for (const {g,i} of members) {
      const tr = body.insertRow()
      tr.dataset.id = i
      const b = document.createElement('button')
      b.className = 'rowbtn'
      const busy = !!phase || pickedModels.size > 0 || !!draft || !!mergeRows || mixBusy || exporting || paletteBusy
      const canSelect = !pickedModels.size && !draft && !(mergeRows && (g.locked || g.modelObject))
      const edit = step === 1 && !mergeRows
      b.disabled = edit ? busy || g.locked : !canSelect
      const selectRow = () => {
        if (!canSelect) return
        b.focus({ preventScroll: true })
        if (mergeRows) toggleMergeRow(i)
        else filterRow(i, false)
      }
      b.onclick = edit ? () => { selectRow(); openTargetMenu(i,b) } : selectRow
      if (edit) {
        b.classList.add('targetTrigger')
        b.setAttribute('aria-haspopup','dialog')
        b.setAttribute('aria-controls','targetColorMenu')
        b.setAttribute('aria-expanded','false')
      }
      const ix = document.createElement('span')
      ix.className = 'index'
      ix.textContent = String(i + 1).padStart(2, '0')
      const colors = selection.colorsForRegion(g)
      const name = groupName(g,colors)
      const original = tr.insertCell()
      originalColorCell(original,g,rawRows[i],ix,selectRow)
      if (g.region) {
        const rename = rowButton('renameRegion',event => { event.stopPropagation(); renameRegion(i) },busy)
        rename.className = 'renameRegion'
        rename.title = rename.textContent
        rename.setAttribute('aria-label',rename.textContent)
        rename.textContent = '✎'
        original.firstElementChild.append(rename)
        original.ondblclick = event => { if (!busy && !event.target.closest('button')) rename.click() }
      }
      const source = tr.insertCell()
      source.className = 'targetColor'
      source.dataset.label = t('source')
      const label = sourceLabel(g,colors)
      if (mergeRows) {
        const check = document.createElement('input')
        check.type = 'checkbox'
        check.setAttribute('aria-label',label)
        check.checked = mergeRows.has(i)
        check.disabled = !!g.locked || !!g.modelObject
        check.onchange = () => toggleMergeRow(i)
        source.append(check)
      }
      if (g.modelObject || colors.length > 1) {
        const wrap = document.createElement('div')
        wrap.className = g.modelObject ? 'modelSource' : 'regionSource'
        const badge = g.modelObject ? modelBadge(selection.modelsById.get(g.modelObject)) : paletteBadge(colors,label)
        badge.onclick = () => b.click()
        if (g.modelObject && g.sourceColor) b.append(swatch(g.hex),namedColor(name,g.hex))
        else b.append(name)
        wrap.append(badge,b)
        source.append(wrap)
      } else {
        const hex = colors[0] || g.hex
        b.append(swatch(hex),namedColor(name,hex))
        source.append(b)
      }
      const area = tr.insertCell()
      area.className = 'area'
      area.textContent = (Math.max(0,g.ratio) * 100).toFixed(g.ratio < 0.01 ? 2 : 1) + '%'
      area.onclick = selectRow
      const target = document.createElement('div')
      target.className = 'target'

      const pick = document.createElement('select')
      pick.filamentActions = {
        addLabel:t('addPhysical'), add:() => physicalFilaments.open(i),
        mixLabel:t('openMix'), regenerateLabel:t('regenerate'), mix:$('allowMix').checked ? () => mixedFilaments.open(i) : null
      }
      pick.setAttribute('aria-label',label + ' · ' + t('filament'))
      pick.add(new Option(t('choose'), '0'))
      const options = g.locked ? filaments : available
      for (const f of options) {
        const label = f.name.replace(/\s*@BBL.*$/, '')
        pick.add(
          new Option(
            f.id +
              '  ·  ' +
              label +
              '  ·  ' +
              filamentPicker.colorLabel(f) +
              (f.support ? '  ·  ' + t('support') : f.mixed ? '  ·  ' + t('mixed') : ''),
            f.id,
          ),
        )
      }
      pick.value = String(choices[i] || 0)
      pick.disabled = !!g.locked || mixBusy || !available.length || exporting || !!draft || !!mergeRows || pickedModels.size > 0
      pick.onfocus = () => filterRow(i, false)
      pick.onchange = () => {
        const value = Number(pick.value)
        pick.value = String(choices[i] || 0)
        filamentPicker.sync(pick,options)
        const apply = () => {
          if (filaments.some(f => f.id === value && f.mixed)) {
            if ($('allowMix').checked) mixedFilaments.plan({assignment:{index:i,slot:value}})
            return
          }
          const before = objectState()
          choices[i] = value
          manualChoices.add(g)
          if (value && objectEntry) applyMaterialCoverage(i)
          recordObjectChange(before)
          selected = i
          err = false
          rows()
        }
        if (value && objectEntry) confirmMaterial(i,apply)
        else apply()
      }
      target.append(pick)
      pick.dataset.clearable = 'true'
      filamentPicker.sync(pick, options)
      if (g.lockedMaterial && !choices[i]) {
        const label = document.createElement('span')
        label.className = 'lockedMaterial'
        label.append(swatch(g.lockedMaterial.hex),document.createTextNode(t('missingLocked')))
        target.replaceChildren(label)
      }
      const material = tr.insertCell()
      material.className = 'material'
      material.append(target)
      const actions = tr.insertCell()
      actions.className = 'rowActions'
      if (g.region) actions.append(rowButton('editArea',() => startDraft(i),busy || g.locked))
      const lock = rowButton(g.locked ? 'unlock' : 'lock',() => toggleLock(i),busy || !g.locked && !choices[i])
      lock.className = 'materialLock'
      actions.append(lock)
      actions.append(rowButton('delete',() => confirmDelete(i),busy || g.locked || (!g.region && !g.modelObject && mergeableCount < 2)))
    }
  }
  select(selected, false)
}
function mergeControls() {
  $('multiRows').hidden = groups.filter(g => !g.modelObject && !g.locked).length < 2 || !!mergeRows
  $('multiRows').disabled = !!phase || pickedModels.size > 0 || !!draft || exporting || mixBusy
  $('mergeTools').hidden = !mergeRows
  if (!mergeRows) return
  const menu = $('mergeColor'), value = menu.value
  menu.replaceChildren(new Option(t('chooseColor'), ''))
  const objects = Array.from(mergeRows, i => {
    const g = groups[i]
    const slot = filaments.find(f => f.id === choices[i])
    const material = slot ? filamentPicker.details(slot,filaments) : {name:t('unassigned')}
    const colors = selection.colorsForRegion(g)
    const title = sourceLabel(g,colors)
    const detail = [material.series, material.name, material.hex].filter(Boolean).join(' · ')
    menu.add(new Option([i+1,title,detail].join(' · '),String(i)))
    return {value:i, source:{id:i+1,hex:colors[0] || g.hex,colors:colors.length > 1 ? colors : null}, slot, title, detail}
  })
  menu.value = value !== '' && mergeRows.has(Number(value)) ? value : ''
  menu.disabled = mergeRows.size < 2
  menu.setAttribute('aria-label',t('adopt'))
  filamentPicker.sync(menu,filaments,objects)
  $('commitMerge').disabled = menu.disabled || menu.value === ''
  $('mergeCount').textContent = t('selectedCount') + ' ' + mergeRows.size
}
function toggleMergeRow(i) {
  if (groups[i].locked || groups[i].modelObject) return
  if (mergeRows.has(i)) mergeRows.delete(i)
  else mergeRows.add(i)
  const tr = $('rows').querySelector('[data-id="'+i+'"]'), checked = mergeRows.has(i)
  tr.querySelector('input').checked = checked
  tr.querySelector('.rowbtn').setAttribute('aria-pressed',String(checked))
  tr.classList.toggle('selected',checked)
  const marked = Uint8Array.from(groups, (_,id) => mergeRows.has(id))
  const mask = new Uint8Array(selection.owner.length)
  let count = 0
  for (let face = 0; face < mask.length; face++) {
    mask[face] = marked[selection.owner[face]]
    count += mask[face]
  }
  stage.markFaces(mask,count)
  mergeControls()
}
function select(id, scroll) {
  const entries = groups
  selected = Number.isInteger(id) && id >= 0 && id < (entries?.length || 0) ? id : -1
  for (const tr of $('rows').querySelectorAll('[data-id]')) {
    const current = mergeRows ? mergeRows.has(Number(tr.dataset.id)) : Number(tr.dataset.id) === selected
    tr.classList.toggle('selected', current)
    const b = tr.querySelector('.rowbtn')
    b.setAttribute('aria-pressed', String(current))
    if (current && scroll) {
      tr.scrollIntoView({ block: 'nearest' })
      b.focus({ preventScroll: true })
    }
  }
  if (stage) {
    if (stage.browseFilter >= 0 && stage.browseFilter !== selected) stage.setBrowseFilter()
    stage.selected = selected
    stage.panes = preferences[step]
    if (groups.length && selection) {
      const displayed = filaments.slice()
      const mapped = choices.map((id,i) => {
        if (id || !groups[i].lockedMaterial) return id
        displayed.push(groups[i].lockedMaterial)
        return displayed.length
      })
      stage.colors(selection.target.colors, mapped, displayed)
    }
    stage.draw()
  }
  state()
}
let phaseStart = 0, phaseTimer
function setPhase(value) {
  clearInterval(phaseTimer)
  phase = value
  phaseStart = performance.now()
  if (phase) phaseTimer = setInterval(updatePreviewStatus, 1000)
}
function updatePreviewStatus() {
  if (!phase) {
    $('empty').textContent = info ? '' : t(objectEntry
      ? projectObjects.length ? 'chooseObject' : 'objectEmpty'
      : 'empty')
    return
  }
  const seconds = Math.floor((performance.now() - phaseStart) / 1000)
  const faces = info?.faces ? ' · ' + info.faces.toLocaleString() + (en ? ' triangles' : ' 个三角面') : ''
  $('empty').textContent = t(phase) + faces + (seconds ? ' · ' + seconds + (en ? ' s' : ' 秒') : '')
}
function state() {
  const hasDraft = !!draft || !!mergeRows || pickedModels.size > 0
  const hasPaused = !!(pausedPick?.draft || pausedPick?.models.size)
  if (hasDraft !== reportedDraft || reportedPaused !== hasPaused) {
    reportedDraft = hasDraft
    reportedPaused = hasPaused
    native('drafting', {value:hasDraft, paused:hasPaused})
  }
  const editingSelection = hasDraft || mixBusy
  $('mixControls').hidden = step !== 2 || !groups.length
  $('regenerateMix').hidden = $('openMix').hidden = !$('allowMix').checked
  $('allowMix').disabled = $('loadKit').disabled = editingSelection || exporting || paletteBusy || !!phase || !paletteID
  $('regenerateMix').disabled = $('addPhysical').disabled = $('openMix').disabled =
    editingSelection || exporting || paletteBusy || !!phase || !paletteID || !groups.some(g => !g.locked)
  $('objectProjectLabel').hidden = !objectEntry
  $('modelName').textContent = objectEntry ? projectFile || t('noCurrentProject') : sourceFileName || info?.name || t('title')
  const headerPath = objectEntry ? projectPath : sourceFilePath
  $('modelName').title = headerPath
  $('modelPath').hidden = !headerPath
  $('modelPath').textContent = $('modelPath').title = headerPath
  const paletteText = library ? t('project') + ' · ' + library : t(paletteUnavailable ? 'unavailable' : 'noPalette')
  const context = []
  if (!objectEntry && mixWorkspace) context.push(t('mixedDestination'))
  if (step === 2) context.push(paletteText)
  const object = projectObjects.find(o => currentObjects.length === 1 && o.id === currentObjects[0])
  if (objectEntry && object?.instances > 1) context.push(object.instances + ' ' + t('sharedInstances'))
  $('projectName').hidden = !context.length
  $('projectName').textContent = $('projectName').title = context.join('　｜　')
  $('destinationField').hidden = objectEntry || mixWorkspace
  $('destination').disabled = exporting || editingSelection || mixBusy || !projects.length
  updatePreviewStatus()
  $('objectPicker').hidden = !objectEntry
  $('objectList').disabled = exporting || editingSelection || !projectObjects.length
  $('objectSource').hidden = !objectEntry || !projectFile
  pickControls()
  mergeControls()
  $('objectHistory').hidden = !groups.length
  $('undoObject').disabled = !!phase || !pastObjects.length || editingSelection || exporting || paletteBusy
  $('redoObject').disabled = !!phase || !futureObjects.length || editingSelection || exporting || paletteBusy
  viewControls()
  $('step1').classList.toggle('active',step === 1)
  $('step2').classList.toggle('active',step === 2)
  $('step2').disabled = !groups.length || !!phase || pendingParams || exporting || editingSelection && step !== 2
  $('step1').disabled = exporting || editingSelection
  $('next').hidden = step === 2
  $('next').disabled = $('step2').disabled
  $('add').hidden = $('back').hidden = $('save').hidden = step === 1
  $('back').disabled = exporting || editingSelection
  $('height').parentNode.hidden = step === 1 || objectEntry
  $('sourcePicker').hidden = step === 1
  $('tableArea').classList.toggle('sourcesOnly',step === 1)
  $('simplifyControls').hidden = step !== 1
  $('reset').hidden = !hasGeometry || !!phase
  const hasLocks = groups.some(g => g.locked)
  $('regroup').disabled = !info || !!phase || exporting || editingSelection || hasLocks || (!pendingParams && !!groups.length)
  $('regroup').classList.toggle('primary', !$('regroup').disabled)
  $('cancelParams').hidden = !pendingParams
  $('cancelParams').disabled = !!phase || exporting || editingSelection
  $('regroup').title = hasLocks ? t('lockHelp') : ''
  for (const id of ['auto','smooth','gap']) $(id).disabled = hasLocks || editingSelection || exporting || !!phase
  updateFilterButtons()
  $('status').classList.toggle('error', err)
  const entry = groups[selected]
  const entryColors = selection?.colorsForRegion(entry) || []
  const sel =
    entry
      ? t('active') +
        ' ' +
        (selected + 1) +
        ' · ' +
        (entry.modelObject || entryColors.length > 1 ? groupName(entry,entryColors) : entryColors[0] || entry.hex) +
        ' · ' +
        entry.faces.toLocaleString() +
        ' ' +
        t('faces')
      : ''
  $('status').textContent =
    msg || (pendingParams ? t('reapply') : '') ||
    (exporting
      ? t(writingToStudio ? 'adding' : 'saving')
      : paletteBusy
        ? t('loadingPalette')
        : result
          ? t('saved') + ' · ' + result
          : sel || (objectEntry && !info ? '' :
            (!filaments.length
              ? t(paletteUnavailable ? 'unavailable' : 'noPalette')
              : info
                ? [t(step === 1 ? 'review' : restored ? 'restored' : 'projected'), info.unitless ? t('unitless') : '']
                    .filter(Boolean)
                    .join(' ')
                : '')))
  $('refine').hidden = !result || objectEntry
  $('openResult').textContent = t(pendingObjectReload ? 'retryObjectReload' : 'studio')
  $('openResult').hidden = !result && !pendingObjectReload
  $('save').disabled =
    exporting || editingSelection ||
    !!phase ||
    paletteBusy ||
    !groups.length ||
    !paletteID ||
    choices.length !== groups.length ||
    choices.some((i) => !i) ||
    (!objectEntry && !($('height').valueAsNumber > 0 && $('height').valueAsNumber <= 10000))
  $('open').textContent = t(objectEntry ? projectFile ? 'changeProject' : 'openProject' : sourceFileName ? 'changeModel' : 'open')
  $('save').textContent = t(objectEntry ? 'saveCopy' : 'save')
  $('add').textContent = t(objectEntry ? 'applyObject' : mixWorkspace ? 'openMixedProject' : 'add')
  $('add').disabled = $('save').disabled || (!objectEntry && !mixWorkspace && (!targetID || insertionKey() === sentKey))
  $('add').title = objectEntry ? projectFile : mixWorkspace ? t('mixHandoff') : targetName || t('noTarget')
  for (const id of ['open', 'projects', 'count', 'height','refine','openResult']) $(id).disabled = exporting || editingSelection
  $('count').disabled = exporting || editingSelection || !!phase || hasLocks || $('auto').checked
  $('countRange').disabled = $('count').disabled
  if ($('count').validity.valid && $('count').value !== '') $('countRange').value = $('count').value
  $('count').setAttribute('aria-label', t('limit'))
  $('count').title = t('regroupHint')
  $('projects').setAttribute('aria-label', t('library'))
  $('model').setAttribute('aria-label', t('mapping'))
}
function insertionKey() {
  return JSON.stringify([targetID,groupID,paletteID,revision,choices,$('height').valueAsNumber])
}
function viewControls() {
  const panes = preferences[step]
  const captions = $('paneLabels')
  const matchedColors = new Set()
  const slots = new Map(filaments.map(f => [f.id,f]))
  groups.forEach((group,i) => {
    if (!group.faces) return
    const material = slots.get(choices[i]) || group.lockedMaterial
    if (material?.hex) matchedColors.add(material.hex.toUpperCase())
  })
  const counts = {
    raw:stats?.source,
    reduced:selection?.target.colors.filter(color => color.faces > 0).length,
    after:selection ? matchedColors.size : null,
  }
  const locale = en ? 'en' : 'zh-CN'
  $('stats').textContent = counts.raw != null && selection
    ? counts.raw.toLocaleString(locale) + ' → ' + counts.reduced + ' ' + t('colors') : ''
  const captionKey = document.documentElement.lang + panes.map(key => key + ':' + counts[key]).join('/')
  if (captions.dataset.key !== captionKey) {
    captions.dataset.key = captionKey
    captions.style.gridTemplateColumns = 'repeat(' + panes.length + ',1fr)'
    captions.replaceChildren(...panes.map(key => {
      const cell = document.createElement('div'), label = document.createElement('span')
      label.className = 'caption'
      label.textContent = t(key)
      const heading = document.createElement('div')
      heading.className = 'paneHeading'
      heading.append(label)
      const count = counts[key]
      if (count != null) {
        const detail = document.createElement('small')
        detail.className = 'paneCount'
        detail.textContent = count.toLocaleString(locale) + (en ? (count === 1 ? ' color' : ' colors') : '种颜色')
        heading.append(detail)
      }
      cell.append(heading)
      return cell
    }))
  }
  $('triple').setAttribute('aria-pressed', String(panes.length === 3))
  for (const input of $('viewChecks').querySelectorAll('input')) {
    input.checked = panes.includes(input.value)
    input.disabled = panes.length === 1 && input.checked
  }
}
function changePanes(panes) {
  if (!panes.length) return
  preferences[step] = panes
  if (panes.length < 3) previousPair[step] = panes
  mirrorPointer(null)
  if (stage) { stage.clearHover(); stage.panes = panes; stage.draw() }
  viewControls()
}
$('triple').onclick = () => changePanes(preferences[step].length === 3 ? previousPair[step] : paneOrder)
$('viewChecks').onchange = () => changePanes([...$('viewChecks').querySelectorAll('input:checked')].map(el => el.value))
document.addEventListener('pointerdown', e => {
  if (!$('viewOptions').contains(e.target)) $('viewOptions').open = false
})
document.addEventListener('keydown', e => { if (e.key === 'Escape') $('viewOptions').open = false })
let printers = [], deviceStatus = '', deviceMessage = '', discovering = false, devicesRequested = false
function positionSources() {
  const panel = $('sourcePanel')
  if (panel.hidden) return
  const anchor = $('projects').getBoundingClientRect()
  panel.style.left = Math.max(6,Math.min(anchor.right-panel.offsetWidth,innerWidth-panel.offsetWidth-6))+'px'
  panel.style.top = (anchor.bottom+6)+'px'
  panel.style.setProperty('--source-room', Math.max(0,innerHeight-anchor.bottom-12)+'px')
}
window.addEventListener('resize',positionSources)
new ResizeObserver(positionSources).observe(document.querySelector('body > header'))
function closeSources() {
  const panel = $('sourcePanel')
  if (panel.hidden) return
  panel.hidePopover?.()
  panel.hidden = true
  $('projects').setAttribute('aria-expanded', 'false')
}
function sourceCommand(action, data) {
  closeSources()
  $('projects').focus()
  native(action, data)
}
function destinationMenu() {
  const picker = $('destination')
  const options = []
  if (!targetID) options.push(new Option(t(projects.length ? 'target' : 'noProjects'), ''))
  for (const p of projects) {
    const name = p.fileName || t('untitledProject')
    const duplicate = projects.some(other => other.id !== p.id && other.fileName === p.fileName)
    const title = [name, t(p.saved ? 'projectSaved' : 'projectUnsaved')]
    if (duplicate) title.push(String(p.pid))
    const option = new Option(title.join(' · '), p.id)
    option.title = p.path || name
    options.push(option)
  }
  const same = options.length === picker.options.length && options.every((option,i) => {
    const existing = picker.options[i]
    return existing.value === option.value && existing.text === option.text && existing.title === option.title
  })
  if (!same) picker.replaceChildren(...options)
  picker.value = targetID
  picker.title = projects.find(p => p.id === targetID)?.path || picker.selectedOptions[0]?.text || ''
}
function projectMenu() {
  function list(id, items, action, empty) {
    const root = $(id)
    root.replaceChildren()
    for (const item of items) {
      const button = document.createElement('button')
      button.className = 'sourceAction'
      button.textContent = item.current ? item.name + ' · ' + t('studioDevice') : item.name
      button.setAttribute('aria-pressed', String(sourceID === (action === 'device' ? 'device-' : '') + item.id))
      button.onclick = () => sourceCommand(action, {id: item.id})
      root.append(button)
    }
    if (!items.length || (id === 'deviceList' && deviceMessage)) {
      const note = document.createElement('p')
      note.textContent = empty
      root.append(note)
    }
  }
  list('runningList', projects, 'live', t('noProjects'))
  list('deviceList', printers, 'device', discovering ? t('searching') : deviceMessage ||
    t(['login','directoryDenied','network'].includes(deviceStatus) ? deviceStatus : 'noDevices'))
  $('refreshDevices').disabled = discovering
  $('sourceObject').setAttribute('aria-pressed', String(sourceID === 'object'))
  $('sourceFile').setAttribute('aria-pressed', String(sourceID === 'file'))
  $('sourceSample').setAttribute('aria-pressed', String(sourceID === 'sample'))
}
$('projects').onclick = () => {
  if (!$('sourcePanel').hidden) { closeSources(); return }
  $('sourcePanel').hidden = false
  $('sourcePanel').showPopover?.()
  positionSources()
  $('projects').setAttribute('aria-expanded', 'true')
  native('listOnly')
  if (!devicesRequested) { devicesRequested = true; native('devices') }
}
$('refreshProjects').onclick = () => native('list')
$('refreshDevices').onclick = () => native('devices')
$('sourceObject').onclick = () => sourceCommand('objectPalette')
$('sourceFile').onclick = () => sourceCommand('project')
$('sourceSample').onclick = () => sourceCommand('default')
document.addEventListener('pointerdown', e => { if (!$('sourcePicker').contains(e.target)) closeSources() })
document.addEventListener('keydown', e => {
  if (e.key === 'Escape' && !$('sourcePanel').hidden) { closeSources(); $('projects').focus() }
})
function chooseObjects(items, initial, title, allowEmpty, apply) {
  const dialog = $('chooseObjectsDialog'), list = $('chooseObjectsList')
  $('chooseObjectsTitle').textContent = t(title)
  if (title === 'chooseProjectObjects') native('choosingProjectObjects')
  const selected = new Set(initial)
  const names = new Map()
  for (const item of items) names.set(item.name,(names.get(item.name) || 0)+1)
  list.replaceChildren()
  for (const [index,item] of items.entries()) {
    const label = document.createElement('label'), check = document.createElement('input')
    check.type = 'checkbox'
    check.checked = selected.has(item.id)
    check.onchange = () => {
      if (check.checked) selected.add(item.id)
      else selected.delete(item.id)
      $('acceptObjects').disabled = !allowEmpty && !selected.size
    }
    label.append(check)
    if (item.thumbnail) {
      const preview = document.createElement('img')
      preview.className = 'projectObjectThumbnail'
      preview.alt = ''
      preview.src = item.thumbnail
      label.append(preview)
    }
    const name = document.createElement('span')
    name.className = 'objectName'
    name.textContent = item.name
    label.append(name)
    if (names.get(item.name) > 1) {
      const suffix = document.createElement('small')
      suffix.textContent = '#' + (title === 'chooseProjectObjects' ? item.id : index+1)
      label.append(suffix)
    }
    list.append(label)
  }
  $('acceptObjects').disabled = !allowEmpty && !selected.size
  dialog.returnValue = ''
  dialog.onclose = () => { if (dialog.returnValue === 'apply') apply([...selected]) }
  dialog.showModal()
}
function objectMenu() {
  const names = projectObjects.filter(o => currentObjects.includes(o.id)).map(o => o.name)
  $('objectList').textContent = names.length ? names.join(en ? ', ' : '、') : t('chooseProjectObjects')
  $('objectList').title = $('objectList').textContent
}
$('objectList').onclick = () => {
  const path = projectPath
  chooseObjects(projectObjects,currentObjects.length ? currentObjects : suggestedObjects,'chooseProjectObjects',false,ids => {
    if (path === projectPath && (ids.length !== currentObjects.length || ids.some(id => !currentObjects.includes(id))))
      native('select',{ids,projectPath:path})
  })
}
$('chooseModels').onclick = () => chooseObjects(info.modelObjects,pickedModels,'chooseModelsTitle',true,ids => {
  pickedModels = new Set(ids)
  setPreviewMode(true)
  showPickedModels()
})
function language() {
  document.documentElement.lang = en ? 'en' : 'zh-CN'
  document.title = t(objectEntry ? 'objectTitle' : 'title')
  objectMenu()
  for (const el of document.querySelectorAll('[data-t]')) el.textContent = t(el.dataset.t)
  $('pickRangeShortcut').textContent = t('pickRangeShortcut').replace('{key}',selectionModifier)
  for (const id of ['precision','boundary']) $(id).title = t(id + 'Tip')
  $('previewModes').setAttribute('aria-label',t('previewModes'))
  $('pickShortcut').textContent = t('modeShortcut')
  $('previewModes').title = t('cameraGestures')
  destinationMenu()
  $('loadKit').title = t('kitHint')
  projectMenu()
  rows()
}
async function read(id, name) {
  const r = await fetch('/data/' + id + '/' + name + '.bin')
  if (!r.ok) throw Error(t('failed'))
  return r.arrayBuffer()
}
async function receive(m) {
  switch (m.type) {
    case 'mixResult':
      if (mixBusy) mixedFilaments.receivePlan(m)
      else if ($('physicalDialog').open) physicalFilaments.receive(m)
      else mixedFilaments.receive(m)
      return
    case 'language':
      en = m.en
      language()
      return
    case 'discovering':
      discovering = true
      printers = []
      deviceMessage = ''
      projectMenu()
      return
    case 'devices':
      discovering = false
      printers = m.items
      deviceMessage = m.message || ''
      deviceStatus = m.status || ''
      projectMenu()
      return
    case 'projects':
      if (targetID !== (m.targetID ?? '')) closeTargetMenu()
      projects = m.items
      targetID = m.targetID ?? ''
      targetName = m.targetName ?? ''
      destinationMenu()
      projectMenu()
      state()
      return
    case 'targetProjectColors':
      if (targetEditor && targetEditor.request === m.request) {
        showProjectColors(m.items)
        positionTargetMenu()
      }
      return
    case 'objectProject':
      projectFile = m.name; projectPath = m.path; projectObjects = []; currentObjects = []; suggestedObjects = []
      filaments = []; library = sourceID = paletteID = ''; paletteBusy = paletteUnavailable = false
      objectMenu()
      return receive({type:'reading'})
    case 'objects':
      projectObjects = m.objects
      setPhase('')
      objectMenu()
      break
    case 'chooseProjectObjects':
      if (Array.isArray(m.ids)) suggestedObjects = projectObjects.filter(o => m.ids.includes(o.id)).map(o => o.id)
      if (!$('chooseObjectsDialog').open && projectObjects.length) $('objectList').click()
      return
    case 'selection':
      currentObjects = m.ids || (m.id ? [m.id] : [])
      objectMenu()
      break
    case 'reading':
      pendingObjectReload = false
      sourceFileName = m.name || ''
      sourceFilePath = m.path || ''
      for (const id of ['chooseObjectsDialog','replacePaintDialog','regionOverlapDialog','deleteDialog','renameDialog','exclusionsDialog']) if ($(id).open) $(id).close('cancel')
      excludedRowKeys.clear(); sampledColors.clear()
      $('excludeColors').checked = samplingExclusions = false
      exporting = false
      $('allowMix').checked = false
      mixedFilaments.close()
      mixedFilaments.invalidate()
      pastObjects = []; futureObjects = []
      pickedModels.clear(); hoveredModel = null
      draft = mergeRows = null
      stage?.clearHover()
      pausedPick = null; appliedParams = null; groupingLimit = groupLimit = 4
      selection = null; picking = false; revision = 0
      for (const n of [1,2]) preferences[n] = previousPair[n] = [...defaultPanes[n]]
      stats = null; step = 1; hasGeometry = false; pendingParams = false; geometryData = null
      $('count').value = 4; $('smooth').value = 5; $('smoothValue').value = 5
      $('gap').value = 0; $('auto').checked = false
      nonce++
      modelID = ''
      groupID = ''
      info = null
      groups = []
      choices = []
      selected = -1
      setPhase('reading')
      msg = ''
      err = false
      result = ''
      stage?.clear()
      $('height').value = ''
      rows()
      break
    case 'mesh': {
      modelID = m.id
      info = m.info
      $('height').value = info.height
      const version = nonce
      meshReady = Promise.all([read(m.id, 'vertices'), read(m.id, 'faces'),read(m.id,'rgb')]).then(([v,f,rgb]) => {
        if (version === nonce) geometryData = {v,f,rgb:new Uint8Array(rgb)}
      })
      meshReady.catch(() => {})
      break
    }
    case 'grouping':
      mixedFilaments.close()
      mixedFilaments.invalidate(true)
      stage?.clearHover()
      result = msg = ''
      setPhase('grouping')
      err = false
      groupingLimit = m.count
      rows()
      break
    case 'groups': {
      const version = nonce
      if (modelID !== m.mesh) return
      groupID = m.id
      if (!hasGeometry) {
        setPhase('preparingPreview')
        updatePreviewStatus()
      }
      try {
        await meshReady
        if (version !== nonce || m.id !== groupID) return
        geometryData.topology ??= Promise.all([read(modelID,'adjacent'),read(modelID,'area'),
          info.splitNeighbors ? read(modelID,'split-neighbors') : null])
        const [labels,[adjacent,area,splitNeighbors],base,target] = await Promise.all([
          read(m.id,'labels'),geometryData.topology,m.hasBase ? read(m.id,'base') : null,
          m.hasTarget ? read(m.id,'target') : null
        ])
        if (version !== nonce || m.id !== groupID) return
        const priorChoices = choices.slice()
        const priorManual = groups.map(g => manualChoices.has(g))
        pastObjects = []; futureObjects = []
        draft = mergeRows = null
        pickedModels.clear(); hoveredModel = null
        selected = -1
        revision = 0
        pendingParams = false
        for (const [next,old] of m.retained || []) {
          if (groups[old]?.[rowIdentity]) m.items[next][rowIdentity] = groups[old][rowIdentity]
        }
        groups = m.items
        const {v, f, rgb} = geometryData
        const ids = groups.length > 256 ? new Uint32Array(labels) : new Uint8Array(labels)
        selection = new LocalSelection(ids,new Int32Array(adjacent),new Float32Array(area),groups,base ? new Uint32Array(base) : null,rgb, new Uint32Array(splitNeighbors),info.modelObjects || [],target ? new Uint8Array(target) : null,geometryData)
        if (!stage) throw Error(previewError)
        stage.geometry(v,f,ids,info.bounds,rgb,hasGeometry,selection.base,groups,selection.target.ids)
        hasGeometry = true
        stats = m.stats
        if (m.recovered) step = 2
        groupLimit = m.limit ?? groupingLimit
        appliedParams = {
          count:Math.min(32,groupLimit || Number($('countRange').value)), auto:groupLimit === 0,
          smooth:stats?.smooth ?? Number($('smooth').value), gap:stats?.gap ?? Number($('gap').value)
        }
        restoreParams()
        setPhase('')
        msg = ''
        err = false
        suggest()
        for (const [newRow,oldRow] of (m.retained || [])) {
          if (priorManual[oldRow]) {
            choices[newRow] = priorChoices[oldRow]
            manualChoices.add(groups[newRow])
          }
        }
        if (m.retained?.length) rows()
        if (
          Array.isArray(m.mapping) &&
          m.mapping.length === groups.length &&
          m.mapping.every((id) => filaments.some((f) => f.id === id))
        ) {
          choices = m.mapping.slice()
          restored = true
          if (m.savedName) { result = m.applied ? '' : m.savedName; msg = t(m.applied ? 'appliedObject' : 'savedObject') }
          if (m.pendingReload) { pendingObjectReload = true; msg = t('pendingObjectReload'); err = true }
          mixedFilaments.restoredMapping()
          rows()
        }
      } catch (e) {
        if (version === nonce && m.id === groupID) {
          selection = null
          setPhase('')
          groups = []
          msg = e.message
          err = true
        }
      }
      break
    }
    case 'paletteUnavailable':
      pastObjects = []; futureObjects = []
      mixedFilaments.close()
      mixedFilaments.invalidate()
      mixWorkspace = extendedPalette = false
      paletteUnavailable = true
      sourceID = ''; projectMenu()
      paletteBusy = false
      paletteID = library = result = ''
      filaments = []
      suggest()
      break
    case 'readingPalette':
      pastObjects = []; futureObjects = []
      mixedFilaments.close()
      mixedFilaments.invalidate()
      mixWorkspace = extendedPalette = false
      paletteUnavailable = false
      sourceID = m.sourceID || ''; projectMenu()
      paletteBusy = true
      paletteID = ''
      filaments = []
      library = m.name
      result = ''
      suggest()
      break
    case 'palette':
      mixedFilaments.close()
      mixedFilaments.invalidate()
      mixWorkspace = extendedPalette = false
      paletteUnavailable = false
      sourceID = m.sourceID || ''; projectMenu()
      paletteBusy = false
      paletteID = m.id
      filaments = m.items
      library = m.name
      msg = ''
      err = false
      suggest()
      break
    case 'adding':
    case 'saving':
      writingToStudio = m.type === 'adding'
      exporting = true
      result = ''
      msg = ''
      err = false
      rows()
      break
    case 'sent':
    case 'checkStudio':
      exporting = false
      writingToStudio = false
      sentKey = pendingInsertion
      msg = t(m.type) + ' · ' + m.target
      err = m.type === 'checkStudio'
      rows()
      break
    case 'appliedObject':
      pendingObjectReload = exporting = err = false
      result = ''
      msg = t('appliedObject')
      break
    case 'saved':
      pendingObjectReload = false
      exporting = false
      result = m.name
      msg = ''
      err = false
      rows()
      break
    case 'error':
      if (m.channel === 'export') exporting = false
      if (m.channel === 'palette') paletteBusy = false
      if (m.channel === 'model' || m.channel === 'group') setPhase('')
      msg = m.message
      err = true
      rows()
      break
  }
  state()
}
$('destination').onfocus = () => native('listOnly')
$('destination').onchange = e => {
  const id = e.target.value
  e.target.value = targetID
  if (id && id !== targetID) native('destination', {id})
}
$('open').onclick = () => native(objectEntry ? 'open' : 'model')
function setStep(n) {
  if (draft || mergeRows || pickedModels.size) return
  stage?.clearHover()
  step = n
  rows()
}
$('back').onclick = $('step1').onclick = () => setStep(1)
$('step2').onclick = $('next').onclick = () => setStep(2)
$('countRange').oninput = () => {
  $('count').value = $('countRange').value
  $('count').oninput()
}
function readParams() {
  return {count:$('count').valueAsNumber, auto:$('auto').checked,
    smooth:$('smooth').valueAsNumber, gap:$('gap').valueAsNumber}
}
function restoreParams() {
  if (!appliedParams) return
  for (const id of ['count','smooth','gap']) $(id).value = appliedParams[id]
  $('auto').checked = appliedParams.auto
  $('countRange').value = appliedParams.count
  $('smoothValue').value = appliedParams.smooth
  pendingParams = false
}
$('cancelParams').onclick = () => { restoreParams(); state() }
for (const id of ['count','auto','smooth','gap']) $(id).oninput = () => {
  $('smoothValue').value = $('smooth').value
  const next = readParams()
  pendingParams = !!appliedParams && Object.keys(next).some(key =>
    !(key === 'count' && next.auto) && next[key] !== appliedParams[key])
  state()
}
$('regroup').onclick = () => {
  const count = $('auto').checked ? 0 : $('count').valueAsNumber
  if (!$('auto').checked && !$('count').reportValidity() || !$('gap').reportValidity()) return
  native('regroup', {group:groupID, regions:selection?.payload() || [], count, smooth: Number($('smooth').value), gap: $('gap').valueAsNumber})
}
function updateFilterButtons() {
  const filtered = picking ? selected >= 0 && !draft && !pickedModels.size : (stage?.browseFilter ?? -1) >= 0
  $('allPreview').hidden = $('all').hidden = !filtered || !!mergeRows
}
$('allPreview').onclick = $('all').onclick = () => { stage?.clearHover(); filterRow(-1,false) }
$('reset').onclick = () => { stage?.clearHover(); stage?.reset() }
$('browseMode').onclick = () => setPreviewMode(false)
$('pickMode').onclick = () => setPreviewMode(true)
$('pickScope').onchange = () => {
  setPreviewMode(true)
  if (modelScope()) select(-1,false)
  state()
}
const sameColorControl = $('sameColorControl'), sameColorTip = $('sameColorTip')
function showSameColorTip() {
  const bounds = sameColorControl.getBoundingClientRect()
  sameColorTip.hidden = false
  sameColorTip.style.left = Math.max(6,Math.min(innerWidth-sameColorTip.offsetWidth-6,
    bounds.left+(bounds.width-sameColorTip.offsetWidth)/2))+'px'
  sameColorTip.style.top = Math.max(4,bounds.top-sameColorTip.offsetHeight-7)+'px'
}
function hideSameColorTip() { $('sameColorTip').hidden = true }
sameColorControl.addEventListener('pointerenter',showSameColorTip)
sameColorControl.addEventListener('pointerleave',hideSameColorTip)
sameColorControl.addEventListener('focusin',showSameColorTip)
sameColorControl.addEventListener('focusout',hideSameColorTip)
sameColorControl.addEventListener('keydown',e => { if (e.key === 'Escape') hideSameColorTip() })
window.addEventListener('blur',hideSameColorTip)
window.addEventListener('resize',hideSameColorTip)
document.addEventListener('scroll',hideSameColorTip,true)
$('sameColor').onchange = () => { selection.last = null; stage?.queueHover() }
$('pickRangeMode').onchange = () => {
  stage?.cancelBrushStroke()
  stage?.clearHover(false)
  pickControls()
  $('wheelValue').hidden = true
  stage?.queueHover()
}
for (const id of ['precision','boundary','brushDiameter']) {
  $(id).oninput = () => {
    $(id + 'Value').value = $(id).value
    stage?.queueHover()
  }
}
function startDraft(target) {
  if (!picking && target >= 0) {
    setPreviewMode(true)
    if (draft || pickedModels.size) return
  }
  const initial = target >= 0 ? Uint8Array.from(selection.owner,id => Number(id === target)) : null
  draft = new RegionDraft(selection.owner.length,initial,target)
  selected = -1
  if (target >= 0) {
    $('pickScope').value = 'local'
    setPreviewMode(true)
  }
  stage.clearHover(false)
  stage.markFaces(draft.covered,draft.size)
  rows()
}
for (const [id,action] of [['undoPick','undo'],['redoPick','redo'],['resetPick','reset']]) $(id).onclick = () => {
  draft[action]()
  stage.markFaces(draft.covered,draft.size)
  pickControls()
  stage.queueHover()
}
$('cancelDraft').onclick = () => {
  const target = draft.target
  draft = null
  stage.clearHover()
  stage.markFaces(null)
  selected = target
  rows()
}
$('commitDraft').onclick = () => {
  if (!draft?.changedFaces) return
  if (groups[draft.target]?.locked || draft.faces().some(face => groups[selection.owner[face]].locked)) {
    msg = t('selectionLocked'); err = true; state(); return
  }
  const overlaps = selection.overlappingRegions(draft)
  if (!overlaps.size) { saveRegionDraft(); return }
  const dialog = $('regionOverlapDialog'), current = draft
  const names = Array.from(overlaps,i => {
    const name = groups[i].regionName || groupName(groups[i])
    return en ? '“'+name+'”' : '「'+name+'」'
  }).join(en ? ', ' : '、')
  $('regionOverlapMessage').textContent = t('regionOverlapMessage').replace('{names}',names)
  dialog.returnValue = ''
  dialog.onclose = () => {
    if (current !== draft) return
    if (dialog.returnValue === 'keep') saveRegionDraft(overlaps)
    else if (dialog.returnValue === 'overwrite') saveRegionDraft()
  }
  dialog.showModal()
}
function saveRegionDraft(preservedRows) {
  const before = objectState()
  const sampleOriginal = !objectEntry && (($('pickRangeMode').value === 'color' && $('sameColor').checked) || draft.parts.length === 1)
  const saved = selection.saveDraft(draft,preservedRows,sampleOriginal)
  selected = draft.target
  draft = null
  stage.clearHover()
  if (!saved) {
    stage.markFaces(null)
    msg = t('keptRegions')
    err = false
    rows()
    return
  }
  if (saved.parent !== undefined) {
    const group = groups[saved.id]
    const slot = group.sourceColor ? nearestFilament(group.hex) : inheritedFilament(group,saved.parent)
    choices.push(slot)
    if (!group.sourceColor && slot === choices[saved.parent] && manualChoices.has(groups[saved.parent])) manualChoices.add(group)
  }
  recordObjectChange(before)
  regionChanged(saved.id)
}
$('multiRows').onclick = () => {
  stage.clearHover()
  $('mergeColor').value = ''
  mergeRows = new Set()
  selected = -1
  rows()
}
$('cancelMerge').onclick = () => {
  mergeRows = null
  stage.markFaces(null)
  rows()
}
$('mergeColor').onchange = mergeControls
$('commitMerge').onclick = () => {
  if (!mergeRows || mergeRows.size < 2 || $('mergeColor').value === '') return
  const before = objectState()
  const destination = Number($('mergeColor').value)
  if (step === 1) selection.redefineColor(destination,groups[destination].hex)
  const {keep, target} = selection.merge([...mergeRows], destination)
  choices = keep.map(i => choices[i])
  mergeRows = null
  recordObjectChange(before)
  regionChanged(target)
}
let wheelTipTimer
function adjustWheel(event, dx, dy) {
  const adjust = mac ? event.metaKey && !event.ctrlKey : event.ctrlKey && !event.metaKey
  if (!localEnabled() || !adjust || event.shiftKey || event.altKey || (!dx && !dy)) return false
  if (!dy || Math.abs(dx) > Math.abs(dy)) return true
  const id = {color:'precision', boundary:'boundary', brush:'brushDiameter'}[$('pickRangeMode').value]
  const slider = $(id)
  const steps = -Math.sign(dy) * Math.max(1,Math.min(5,Math.round(Math.abs(dy)/32)))
  slider.valueAsNumber += steps
  slider.dispatchEvent(new Event('input', {bubbles:true}))
  const tip = $('wheelValue'), box = canvas.getBoundingClientRect()
  tip.value = t(id) + (en ? ': ' : '：') + slider.value + (id === 'brushDiameter' ? '‰' : '')
  tip.hidden = false
  tip.style.left = Math.max(0,Math.min(box.width-tip.offsetWidth,event.clientX-box.left+14)) + 'px'
  tip.style.top = Math.max(0,Math.min(box.height-tip.offsetHeight,event.clientY-box.top+6)) + 'px'
  clearTimeout(wheelTipTimer)
  wheelTipTimer = setTimeout(() => { tip.hidden = true },1000)
  return true
}
window.addEventListener('keydown',e => {
  if (targetEditor || document.querySelector('dialog[open]')) return
  if (samplingExclusions && e.key === 'Escape') {
    e.preventDefault()
    $('sampleExclusion').click()
    return
  }
  if (e.key === 'Tab' && !e.shiftKey && !e.ctrlKey && !e.metaKey && !e.altKey && !e.isComposing) {
    const focus = document.activeElement
    const inPreview = focus === canvas || $('previewModes').contains(focus) ||
      ((canvas.matches(':hover') || $('previewModes').matches(':hover')) &&
       !focus?.matches('input,select,textarea,[contenteditable],:focus-visible'))
    if (inPreview && modeAvailable()) {
      e.preventDefault()
      if (!e.repeat) setPreviewMode(!picking)
    }
    return
  }
  const textInput = e.target.matches?.('textarea,[contenteditable=true],input:not([type=range]):not([type=checkbox])')
  if ((mac ? e.metaKey : e.ctrlKey) && e.key.toLowerCase() === 'z' && !textInput) {
    const button = $(draft ? (e.shiftKey ? 'redoPick' : 'undoPick') : (e.shiftKey ? 'redoObject' : 'undoObject'))
    if (!button.hidden && !button.disabled) { e.preventDefault(); button.click() }
    return
  }
},true)
function clearPreviewHover() {
  stage?.clearHover()
}
window.addEventListener('blur',clearPreviewHover)
document.addEventListener('visibilitychange',() => { if (document.hidden) clearPreviewHover() })
const divider = $('previewDivider')
const workspace = $('workspace'), previewColumn = $('previewColumn')
const proportions = {stack:0.63, side:null}
function sideLayout() { return workspace.dataset.layout === 'side' }
function applySplit() {
  const side = sideLayout(), mode = workspace.dataset.layout
  const total = side ? workspace.clientWidth-divider.offsetWidth : workspace.clientHeight-divider.offsetHeight
  if (total <= 0) return
  const low = Math.min(side ? 260 : 170,total*.37)/total
  const high = 1-Math.min(side ? 285 : 125,total*.37)/total
  const auto = side && proportions.side === null
  const share = auto ? low : Math.max(low,Math.min(high,proportions[mode]))
  workspace.toggleAttribute('data-fit-list',auto)
  // In automatic mode measure against the available room, so changing row layout cannot resize itself in a loop.
  workspace.classList.toggle('compactList',side ? total*(1-share) < 500 : workspace.clientWidth <= 750)
  if (auto) {
    workspace.style.setProperty('--max-list-width',(1-low)*total+'px')
  } else {
    workspace.style.setProperty('--preview-share',share+'fr')
    workspace.style.setProperty('--list-share',(1-share)+'fr')
  }
  divider.setAttribute('aria-valuemin',Math.round(100*low))
  divider.setAttribute('aria-valuemax',Math.round(100*high))
}
function reportSplit() {
  const side = sideLayout()
  const total = side ? workspace.clientWidth-divider.offsetWidth : workspace.clientHeight-divider.offsetHeight
  if (total > 0) divider.setAttribute('aria-valuenow',Math.round(100*(side ? previewColumn.offsetWidth : previewColumn.offsetHeight)/total))
}
function setLayout(mode) {
  workspace.dataset.layout = mode
  const side = sideLayout()
  $('layoutStack').setAttribute('aria-pressed',String(!side))
  $('layoutSide').setAttribute('aria-pressed',String(side))
  divider.setAttribute('aria-orientation',side ? 'vertical' : 'horizontal')
  divider.setAttribute('aria-label',t(side ? 'splitWidth' : 'split'))
  document.body.style.setProperty('--split-cursor',side ? 'col-resize' : 'row-resize')
  stage?.clearHover()
  mirrorPointer(null)
  applySplit()
}
$('layoutStack').onclick = () => setLayout('stack')
$('layoutSide').onclick = () => setLayout('side')
function setPreviewExtent(size) {
  const side = sideLayout()
  const total = side ? workspace.clientWidth-divider.offsetWidth : workspace.clientHeight-divider.offsetHeight
  if (total <= 0) return
  proportions[workspace.dataset.layout] = Math.max(0,Math.min(1,size/total))
  applySplit()
}
let dividerOffset = 0
divider.onpointerdown = e => {
  if (e.button !== 0) return
  e.preventDefault()
  const rect = divider.getBoundingClientRect()
  dividerOffset = sideLayout() ? e.clientX-rect.left : e.clientY-rect.top
  divider.setPointerCapture(e.pointerId)
  document.body.classList.add('resizing')
}
divider.onpointermove = e => {
  if (!divider.hasPointerCapture(e.pointerId)) return
  const rect = workspace.getBoundingClientRect()
  setPreviewExtent((sideLayout() ? e.clientX-rect.left : e.clientY-rect.top)-dividerOffset)
}
divider.onlostpointercapture = () => document.body.classList.remove('resizing')
divider.onpointerup = e => { if (divider.hasPointerCapture(e.pointerId)) divider.releasePointerCapture(e.pointerId) }
divider.onkeydown = e => {
  const keys = sideLayout() ? ['ArrowLeft','ArrowRight'] : ['ArrowUp','ArrowDown']
  if (!keys.includes(e.key)) return
  e.preventDefault()
  const extent = sideLayout() ? previewColumn.offsetWidth : previewColumn.offsetHeight
  setPreviewExtent(extent + (e.key === keys[0] ? -16 : 16))
}
setLayout(workspace.dataset.layout)
new ResizeObserver(applySplit).observe(workspace)
new ResizeObserver(reportSplit).observe(previewColumn)
new ResizeObserver(() => {
  const pointer = stage?.pointer
  if (pointer && document.elementFromPoint(pointer.clientX,pointer.clientY) === canvas) {
    mirrorPointer(pointer)
    stage.queueHover()
  } else {
    stage?.clearHover()
    mirrorPointer(null)
  }
}).observe(canvas)
$('height').oninput = () => {
  native('dirty', {value:true})
  result = ''
  state()
}
$('refine').onclick = () => native('refineResult')
$('openResult').onclick = () => native(pendingObjectReload ? 'retryObjectReload' : 'openResult')
function finish(action) {
  if (action === 'add') pendingInsertion = insertionKey()
  native(action, {
    targetID,
    group: groupID,
    palette: paletteID,
    mapping: choices,
    regions: selection?.payload() || [],
    limit: groupLimit,
    ...(objectEntry ? {projectPath} : {height:$('height').valueAsNumber}),
  })
}
$('add').onclick = () => finish(objectEntry ? 'applyObject' : mixWorkspace ? 'mixProject' : 'add')
$('save').onclick = () => finish(objectEntry ? 'copyObject' : 'export')
mixedFilaments.bind()
physicalFilaments.bind()
language()
native('ready')
