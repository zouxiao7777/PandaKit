const messages = {
  exportPng:['导出核对图…','Export comparison…'], checkCards:['核对耗材卡…','Check filament cards…'],
  allColors:['全部颜色','All colors'],
  changeFilament:['更改耗材 {id} 的匹配','Change match for filament {id}'],
  filterFilament:['筛选预览 · {label}','Filter preview · {label}'],
  materialName:['耗材名称','Filament name'], nozzleSpec:['喷嘴规格','Nozzle'],
  colorCode:['色号','Hex'], colorLabel:['色名','Color name'], remaining:['余量','Remaining'],
  selectedLevel:['所选槽位余量','Selected spool level'], unknownValue:['未提供','Unavailable'],
  readingPicker:['正在读取 Studio 的可选耗材…','Reading available filaments from Studio…'],
  unknownFilament:['未知耗材','Unknown filament'],
  interaction:['预览操作','Preview controls'], browse:['3D 浏览','3D navigation'], inspect:['查看颜色','Inspect color'],
  materials:['耗材匹配','Filament mapping'], commit:['保存','Save'], commitClose:['保存并关闭','Save and close'],
  pickMaterial:['选择要匹配的耗材','Choose a matching filament'], dirty:['有未保存的槽位更改','Unsaved slot changes'],
  saving:['正在更新 Studio 耗材卡…','Updating the filament cards in Studio…'],
  discard:['放弃尚未保存的槽位更改？','Discard the unsaved slot changes?'],
  close: ['关闭', 'Close'],
  closeWithoutSaving: ['关闭并放弃本次更改','Close and discard these changes'],
  colorDifference: ['配色差异','Different color'],
  reelLevel: ['Studio 显示的耗材余量','Remaining filament shown in Studio'],
  approxLevel: ['约 {value}%','About {value}%'],
  unknownLevel: ['余量未知','Level unknown'],
  confirm: ['确定', 'Confirm'],
  refreshFilaments: ['重新读取打印机当前的耗材', 'Read the current printer filaments again'],
  unreadable: ['待核对', 'Check slot'],
  notRead: ['待读取', 'Pending'],
  checkSlot: ['槽号未能确认，请核对并手动选择耗材。', 'The slot could not be read. Check it and select a filament manually.'],
  chooseSlot: ['尚未分配槽位，请核对并手动选择耗材。', 'No slot is assigned. Check and select a filament manually.'],
  unreadableAssignments: ['耗材 {ids} 的槽号待核对。点该卡下方的更改按钮可手动选择耗材。','Check the slot for filament {ids}. Use the edit button below the card to choose a filament.'],
  optionChanged: ['耗材信息已变化，请重新选择。','The filament has changed. Select a slot again.'],
  modeShortcut: ['轻按 {key} 切换','Tap {key} to switch'],
  appName: ['打印配色核对', 'Print Color Check'],
  language: ['界面语言', 'Interface language'],
  pendingJobs: ['待打印任务', 'Pending print jobs'],
  refresh: ['刷新', 'Refresh'],
  refreshTip: ['刷新当前已打开“发送打印任务”窗口的任务列表', 'Refresh the list of jobs in open “Send Print Job” windows'],
  ams: ['耗材配色', 'Filament Colors'],
  design: ['项目配色', 'Project Colors'],
  plate: ['盘面原图', 'Plate Image'],
  screenSettings: ['录屏权限设置…', 'Screen Recording Settings…'],
  unassigned: ['未分配', 'Unassigned'],
  incompleteAssignment: ['耗材 {ids} 未分配槽位，以灰色显示。点该卡下方的更改按钮可手动选择耗材。', 'Filament {ids} has no assigned slot and appears in gray. Use the edit button below the card to choose a filament.'],
  readFilaments: ['读取耗材', 'Read filaments'],
  importShot: ['导入窗口截图…', 'Import Screenshot…'],
  format: ['保存图片格式', 'Export format'],
  compare4K: ['4K 对照图', '4K Comparison'],
  actual4K: ['4K 槽位单图', '4K AMS Only'],
  save: ['保存…', 'Save…'],
  model: ['可旋转的切片模型', 'Rotatable sliced model'],
  plateImage: ['打印盘预览', 'Print plate preview'],
  frameTip: ['放大选中耗材的可见部位', 'Zoom to the selected filament'],
  full: ['全屏', 'Full Screen'],
  out: ['缩小', 'Zoom out'],
  reset: ['复位', 'Reset'],
  resetTip: ['复位视角和大小', 'Reset the view and zoom'],
  in: ['放大', 'Zoom in'],
  all: ['显示全部', 'Show All'],
  noSlices: ['暂无待打印任务', 'No pending print jobs'],
  loading: ['正在读取切片…', 'Reading slice…'],
  start: ['在 Bambu Studio 中完成切片，再点「刷新」。', 'Slice a plate in Bambu Studio, then click Refresh.'],
  readInstructions: ['正在等待读取此盘的耗材槽位。', 'Waiting for the filament assignments for this plate.'],
  noPlate: ['这份切片没有可确认的盘面原图。', 'No plate image is available for this slice.'],
  orbitHint: ['点模型查看该位置的耗材 · 点下方耗材突出其区域 · 拖动旋转 · 滚轮缩放 · 触控板双指平移，捏合缩放 · Shift 拖动平移', 'Click the model to identify a filament or a swatch to highlight its area. Drag to orbit, use the wheel to zoom, or Shift-drag to pan. On a trackpad, slide two fingers to pan or pinch to zoom.'],
  photoHint: ['工程盘面原图 · 双指或拖动平移，捏合缩放', 'Original plate image · Scroll or drag to pan and pinch to zoom'],
  checkingMismatch: ['{slots} 的项目配色与所选耗材配色差异较明显。', 'The project and selected filament colors differ for {slots}.'],
  slotsRead: ['已读槽位颜色', 'Slot colors verified'],
  autoRead: ['窗口打开时自动复查', 'Updates while the print window is open'],
  reread: ['调槽后重新读取', 'Read again after changing slots'],
  live: ['发送窗口 {date}', 'Print window {date}'],
  import: ['导入截图 {date}', 'Imported screenshot {date}'],
  supplied: ['提供的截图 {date}', 'Supplied screenshot {date}'],
  filament: ['耗材 {id}', 'Filament {id}'],
  slot: ['槽 {id}', 'Slot {id}'],
  frame: ['点此放大位置', 'Zoom to region'],
  toAMS: ['工程 → AMS', 'Project → AMS'],
  filaments: ['项目耗材', 'Project filaments'],
  unused: ['（切片外表面未使用）', ' (unused on the exterior)'],
  noMapping: ['当前切片有外表面耗材未取得所选耗材配色，请检查所选切片与截图。', 'Some exterior filaments have no slot color. Check that the screenshot matches the selected slice.'],
  occluded: ['该耗材在此视角被遮挡，请旋转模型再定位。', 'Rotate the model to bring this filament into view.'],
  readFailed: ['路径读取失败', 'Could not read the toolpaths.'],
  webglFailed: ['当前系统无法创建 WebGL 2 视图', 'WebGL 2 could not start on this system.'],
  incomplete: ['路径数据不完整', 'Incomplete toolpath data.'],
  noPaths: ['当前盘没有可显示的外表面', 'This plate has no visible exterior paths.'],
  focusedTitle: ['局部配色核对 · {mapping}', 'Detail color check · {mapping}'],
  exportTitle: ['打印前配色核对', 'Pre-print Color Check'],
  actualTitle: ['AMS 槽位配色', 'AMS Slot Colors'],
  designTitle: ['工程预期配色', 'Expected Project Colors'],
  legend: ['项目耗材编号 / 项目配色 → 所选耗材配色', 'Filament ID / project color → slot color']
};

let language = window.initialLanguage === 'en' ? 'en' : 'zh';

function t(key, values = {}) {
  const text = messages[key][language === 'en' ? 1 : 0];
  return text.replace(/\{(\w+)\}/g, (_, name) => String(values[name]));
}

function displayText(value) {
  if (value && typeof value === 'object') return value[language];
  return Object.hasOwn(messages, value) ? t(value) : (value || '');
}

function localizeControls() {
  document.documentElement.lang = language === 'en' ? 'en' : 'zh-CN';
  document.title = t('appName');
  for (const control of document.querySelectorAll('[data-text]')) {
    control.textContent = t(control.dataset.text);
  }
  for (const [selector, field, attribute] of [
    ['[data-title]', 'title', 'title'],
    ['[data-label]', 'label', 'aria-label'],
    ['[data-alt]', 'alt', 'alt']
  ]) {
    for (const control of document.querySelectorAll(selector)) {
      control.setAttribute(attribute, t(control.dataset[field]));
    }
  }
  document.querySelector('#browseMode span').textContent = t('browse');
  document.getElementById('pickLabel').textContent = t('inspect');
  document.getElementById('pickShortcut').textContent = t('modeShortcut', {key: modeShortcut.keyLabel});
}
