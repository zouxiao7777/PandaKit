const detailPanel = document.createElement('aside');
detailPanel.id = 'filament-details';
detailPanel.setAttribute('role', 'tooltip');
let detailAnchor = null;

function hideFilamentDetails() {
  detailAnchor?.removeAttribute('aria-describedby');
  detailAnchor = null;
  detailPanel.remove();
}

function spoolDetails(assignment) {
  if (!assignment?.tray) return {};
  const option = trayOptions.get(assignment.tray);
  const device = deviceSlots.get(assignment.tray);
  const sameColor = item => item && !diff(item.color, assignment.color);
  return {...(sameColor(option) ? option : {}), ...assignment, ...(sameColor(device) ? device : {})};
}

function describeFilament(anchor) {
  const kind = anchor.dataset.detail;
  const index = Number(anchor.closest('[data-slot]')?.dataset.slot);
  const option = kind === 'option' ? picker?.options.find(o=>o.tray===anchor.dataset.tray) : assignment(index);
  const spool = spoolDetails(option);
  const project = kind === 'project';
  const material = project ? projectMaterials[index] || {} : spool;
  const hex = project ? original[index] : spool.color;
  const registered = material.colorName;
  const label = typeof registered === 'string' ? registered : registered?.[language] || registered?.en || registered?.zh;
  const color = /^#[0-9a-f]{6}$/i.test(hex) ? hex.toUpperCase() : '';
  const title = project ? t('design') : option?.tray ? t('slot',{id:option.tray}) : t('ams');
  const rawName = material.name || material.material || (project ? types[index] : '');
  const name = rawName && !/^[?？]/.test(rawName) ? rawName : t('unknownFilament');
  return {title, name, color, colorName:label || (color ? colorName(color,language==='en') : ''),
          level:spool.remaining, estimated:spool.estimatedRemaining, reel:spool.reelImage, project, nozzle:kind==='option' ? option?.nozzle || t('unknownValue') : '',
          warning:!project && option && !option.tray ? t(option.unreadable?'checkSlot':'chooseSlot') : ''};
}

function showFilamentDetails(anchor) {
  if (!anchor?.isConnected) return hideFilamentDetails();
  hideFilamentDetails();
  const info = describeFilament(anchor);
  const title = document.createElement('strong');
  title.textContent = info.title;
  const swatch = document.createElement('span');
  swatch.className = 'detail-swatch';
  if (info.color) { swatch.style.background = info.color; title.prepend(swatch); }
  const list = document.createElement('dl');
  function field(label, value) {
    const term=document.createElement('dt'), detail=document.createElement('dd');
    term.textContent=t(label); detail.append(value || t('unknownValue')); list.append(term,detail);
  }
  field('materialName',info.name);
  field('colorLabel',info.colorName);
  field('colorCode',info.color);
  if (info.nozzle) field('nozzleSpec',info.nozzle);
  const level = Number.isFinite(info.level) ? info.level+'%' :
    Number.isFinite(info.estimated) ? t('approxLevel',{value:info.estimated}) :
    info.reel ? img(info.reel,'detail-reel') : t('unknownLevel');
  if (level instanceof HTMLImageElement) level.alt=t('reelLevel');
  field(info.project?'selectedLevel':'remaining',level);
  detailPanel.replaceChildren(title,list);
  if(info.warning)detailPanel.append(document.createTextNode(info.warning));
  (anchor.closest('dialog') || document.body).append(detailPanel);
  detailAnchor=anchor;anchor.setAttribute('aria-describedby',detailPanel.id);
  const box=anchor.getBoundingClientRect(), w=detailPanel.offsetWidth, h=detailPanel.offsetHeight;
  detailPanel.style.left=Math.max(6,Math.min(box.left,innerWidth-w-6))+'px';
  const below=box.bottom+6;
  detailPanel.style.top=Math.max(6,Math.min(below+h<=innerHeight-6 ? below : box.top-h-6,innerHeight-h-6))+'px';
}

function hoverTarget(node) { return node?.closest?.('[data-detail]'); }
document.addEventListener('pointerover',e=>{
  const target=hoverTarget(e.target);
  if(target && target!==detailAnchor)showFilamentDetails(target);
});
document.addEventListener('pointerout',e=>{
  if(detailAnchor && !detailAnchor.contains(e.relatedTarget))hideFilamentDetails();
});
document.addEventListener('focusin',e=>{
  if(!e.target.matches(':focus-visible'))return;
  const target=hoverTarget(e.target) || e.target.closest('[data-slot]')?.querySelector('[data-detail]');
  if(target)showFilamentDetails(target);
});
document.addEventListener('focusout',hideFilamentDetails);
document.addEventListener('keydown',e=>{if(e.key==='Escape' && detailAnchor){e.preventDefault();hideFilamentDetails();}});
document.addEventListener('scroll',hideFilamentDetails,true);
window.addEventListener('blur',hideFilamentDetails);
window.addEventListener('resize',hideFilamentDetails);

function printerDetails(data) {
  if(data.token!==token)return;
  if(data.reset)trayOptions.clear();
  deviceSlots=new Map(data.slots.map(item=>[item.tray,item]));
  if(detailAnchor)showFilamentDetails(detailAnchor);
}
