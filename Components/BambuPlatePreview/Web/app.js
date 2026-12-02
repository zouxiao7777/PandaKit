const by=id=>document.getElementById(id);
const post=(name,data={})=>window.webkit.messageHandlers.host.postMessage({name,token,...data});
let token='', cards=new Map(), drafts=new Map(), sources=[], active='', used=[], original=[], types=[], details='', stamp='', mapMessage='', error='';
let viewer, glError='', busy=false, pathOK=false, working=false, mode='browse', selection=-1;
let projectMaterials=[], trayOptions=new Map(), deviceSlots=new Map();
let picker=null, nextRequest=0;
try {viewer=new PathViewer(by('gl'));} catch(e){glError=e.message;}
function setSources({list,id}){
  sources=list;active=id;const sel=by('sources');sel.replaceChildren();
  for(const item of list)sel.add(new Option(displayText(item.label),item.id));
  if(!list.length)sel.add(new Option(t('noSlices'),''));
  sel.value=id;
}
function loading(key){
  token=key; projectMaterials=[]; trayOptions.clear(); deviceSlots.clear(); hideFilamentDetails(); cards.clear();drafts.clear();selection=-1;working=false;picker=null;by('picker').close();
  hideCursor();
  busy=true;error='';used=[];original=[];types=[];details='';pathOK=false;mapMessage='';stamp='';
  by('screenSettings').hidden=true;
  if(viewer){viewer.count=0;viewer.selected=-1;viewer.draw();}show();
}
async function loaded(data){
  if(data.token!==token)return;
  projectMaterials=data.materials||[]; details=data.detail||''; original=data.colors||[]; types=data.types||[];error=data.error||'';
  if(data.paths&&viewer){
    try{
      const r=await fetch(data.paths);if(!r.ok)throw Error('readFailed');
      const b=await r.arrayBuffer();if(data.token!==token)return;
      used=viewer.load(b);pathOK=true;
    }catch(e){if(data.token!==token)return;error=e.message;}
  }
  if(data.token!==token)return;
  busy=false;show();if(pathOK)post('rendered');else post('failed',{error:displayText(glError||error)});
}
function notice(text){mapMessage=text;show();}
function mapPending(text){by('screenSettings').hidden=true;notice(text);}
function mapFailed(text){cards.clear();trayOptions.clear();deviceSlots.clear();stamp='';notice(text);}
function captureDenied(text){mapFailed(text);by('screenSettings').hidden=false;}
function mapped(data){
  if(data.token!==token)return;
  cards=new Map(data.cards.map(c=>[c.slot,c]));
  if(used.some(i=>!cards.has(i))){mapFailed('noMapping');return;}
  stamp=data.stamp;mapMessage='';by('screenSettings').hidden=true;show();
}
function stampText(){return stamp?t(stamp.source,{date:stamp.date}):'';}
function diff(a,b){return a&&b&&[1,3,5].some(i=>Math.abs(parseInt(a.slice(i,i+2),16)-parseInt(b.slice(i,i+2),16))>15);}
function differsFromProject(i){
  const a=assignment(i);
  return Boolean(a?.tray && diff(original[i],a.color));
}
function completeMapping(){return cards.size>0&&[...cards.values()].every(c=>c.tray&&c.color);}
function assignment(i){return drafts.get(i)||cards.get(i);}
function actualColors(){return original.map((_,i)=>assignment(i)?.color||'#a5afa8');}
function filamentLabel(i,card){return t('filament',{id:i+1})+(card?' → '+(card.tray?t('slot',{id:card.tray}):t(card.unreadable?'unreadable':'unassigned')):'');}
function img(data,cls=''){const el=document.createElement('img');el.alt='';el.className=cls;el.src='data:image/png;base64,'+data;return el;}
function cardButton(i){
  const card=cards.get(i),a=assignment(i),b=document.createElement('button');
  const group=document.createElement('div');group.className='filament-card';
  b.dataset.slot=i;
  b.className='material'+(a&&!a.tray?' missing':'')+(drafts.has(i)?' draft':'');
  b.disabled=!pathOK;
  b.setAttribute('aria-pressed',String(selection===i));
  const warning=a && !a.tray ? t(a.unreadable?'checkSlot':'chooseSlot') : '';
  b.setAttribute('aria-label',t('filterFilament',{label:filamentLabel(i,a)}));
  const name=document.createElement('span');name.className='name';
  name.style.backgroundColor=original[i];
  if(card?.materialImage)name.append(img(card.materialImage));else name.textContent=types[i]||t('filament',{id:i+1});
  const row=document.createElement('span');row.className='assignment';
  const icon=document.createElement('span');
  icon.setAttribute('aria-hidden','true');
  if(a?.tray){
    icon.className='spool';icon.style.setProperty('--filament',a.color);
  }else if(a){
    icon.className='slot-warning';icon.textContent='!';icon.title=warning;
  }
  row.append(icon,document.createTextNode(a?.tray?t('slot',{id:a.tray}):t(!a?'notRead':a.unreadable?'unreadable':'unassigned')));
  name.dataset.detail='project';row.dataset.detail='slot';
  b.append(name,row);
  if(drafts.has(i)&&a.nozzle&&card?.nozzleImage){const nozzle=document.createElement('span');nozzle.className='nozzle draft-nozzle';nozzle.textContent=a.nozzle; b.append(nozzle);}
  else if(card?.nozzleImage)b.append(img(card.nozzleImage,'nozzle'));
  if(differsFromProject(i)){
    const badge=document.createElement('span');badge.className='color-difference';badge.textContent=t('colorDifference');b.append(badge);
  }
  b.onclick=()=>{
    selection=selection===i?-1:i;
    show();
    by('swatches').querySelector(`[data-slot="${i}"]`)?.focus({preventScroll:true});
  };
  const edit=document.createElement('button');edit.className='edit-match';edit.dataset.edit=i;
  edit.title=t('changeFilament',{id:i+1});edit.setAttribute('aria-label',edit.title);
  edit.disabled=working||!card||stamp.source!=='live';
  edit.innerHTML='<svg viewBox="0 0 24 24" aria-hidden="true"><path d="m14 5 5 5M4 20l4-1 12-12a2 2 0 0 0-4-4L4 15z"/></svg>';
  edit.onclick=()=>openPicker(i);
  group.append(b,edit);return group;
}
function inspectFilament(i){
  const info=by('pointInfo');info.replaceChildren();
  if(i<0)return;
  const a=assignment(i);
  info.append(document.createTextNode(filamentLabel(i,a)));
  for(const color of [original[i],a?.color]){
    if(!color)continue;
    const swatch=document.createElement('i');swatch.className='ink';swatch.style.background=color;
    info.append(swatch,document.createTextNode(color));
  }
}
function show(){
  by('gl').hidden=!pathOK;
  by('empty').textContent=busy?t('loading'):pathOK?'':displayText(glError||error)||t('start');
  by('waiting').textContent=pathOK&&!cards.size?t('readInstructions'):'';
  by('summary').textContent=displayText(details);
  by('actions').hidden=!pathOK;
  by('allColors').hidden=!pathOK||selection<0;
  previewModes.hidden=!pathOK;
  by('browseMode').setAttribute('aria-pressed',String(mode==='browse'));
  by('pickMode').setAttribute('aria-pressed',String(mode==='inspect'));
  const unreadable=[...cards.keys()].filter(i=>assignment(i)?.unreadable);
  const missing=[...cards.keys()].filter(i=>!assignment(i)?.tray&&!assignment(i)?.unreadable);
  const trays=[...new Set([...cards.keys()].filter(differsFromProject).map(i=>assignment(i).tray))];
  const reports=[];
  if(unreadable.length)reports.push(t('unreadableAssignments',{ids:unreadable.map(i=>i+1).join(', ')}));
  if(missing.length)reports.push(t('incompleteAssignment',{ids:missing.map(i=>i+1).join(', ')}));
  const status=by('status');
  status.textContent=displayText(mapMessage) || (stamp ? reports.join(' ') || (trays.length?'':t('slotsRead')) : '');
  if(stamp && trays.length){
    const difference=document.createElement('span');difference.className='difference-summary';
    difference.textContent=t('checkingMismatch',{slots:trays.map(id=>t('slot',{id})).join(language==='en'?', ':'、')});
    status.append(status.textContent?' · ':'',difference);
  }
  if(drafts.size)status.append(status.textContent?' · ':'',t('dirty'));
  inspectFilament(selection);
  if(!picker)hideFilamentDetails();
  by('swatches').replaceChildren(...[...new Set([...used,...cards.keys()])].sort((a,b)=>a-b).map(cardButton));
  by('close').disabled=working;
  if(location.protocol==='panda:'){
    by('save').textContent=t('exportPng');by('save').title=t('exportPng');
    by('save').disabled=working||!completeMapping();
    by('refresh').title=t('refresh');by('capture').textContent=t('checkCards');
  }else by('save').disabled=working||!cards.size||stamp.source!=='live';
  by('capture').disabled=busy||working||!pathOK;
  for(const id of ['refresh','sources'])by(id).disabled=working;
  if(pathOK){viewer.selected=selection;viewer.compare(original,cards.size?actualColors():null);}
}
function openPicker(slot){
  hideCursor();
  hideFilamentDetails();
  picker={slot, options:[], selected:null, status:'', request:0, reading:false};
  by('picker').showModal();
  readPicker();
}
function readPicker(){
  picker.request=++nextRequest;
  picker.reading=true;
  picker.status='readingPicker';
  picker.options=[];
  renderPicker();
  post('picker',{slot:picker.slot,request:picker.request});
}
function pickerReady(data){
  if(!picker || data.token!==token || data.request!==picker.request || data.slot!==picker.slot)return;
  const previous=picker.selected;
  const current=assignment(picker.slot);
  picker.options=data.options;
  trayOptions=new Map(data.options.map(option=>[option.tray,option]));
  picker.selected=data.options.find(o=>o.enabled && (previous
    ? o.tray===previous.tray && o.material===previous.material && o.color===previous.color && o.nozzle===previous.nozzle
    : o.tray===current?.tray && (!drafts.has(picker.slot) || o.color===current.color && o.nozzle===current.nozzle)))||null;
  picker.status=previous&&!picker.selected?'optionChanged':'';
  picker.reading=false;
  renderPicker();
}
function pickerFailed(data){
  if(!picker || data.token!==token || data.request!==picker.request)return;
  picker.status=data.message;picker.reading=false;picker.options=[];
  renderPicker();
}
function renderPicker(){
  hideFilamentDetails();
  const opts=by('options');opts.replaceChildren();
  by('pickerStatus').textContent=displayText(picker.status);
  by('pickerRefresh').disabled=picker.reading;
  by('pickerConfirm').disabled=!picker.selected || !picker.options.includes(picker.selected);
  const rows=new Map();
  for(const option of picker.options){
    if(!rows.has(option.row)){
      const row=document.createElement('div');row.className='option-row';rows.set(option.row,row);opts.append(row);
    }
    const button=document.createElement('button');button.className='option';button.disabled=!option.enabled;
    const slotLabel=t('slot',{id:option.tray});
    const materialName=/^[?？](?:\s|$)/.test(option.material)?t('unknownFilament'):option.material;
    button.setAttribute('aria-label',[slotLabel,materialName,option.nozzle,option.color].filter(Boolean).join(' · '));
    button.setAttribute('aria-pressed',String(option===picker.selected));
    const slot=document.createElement('strong');slot.className='option-slot';slot.textContent=slotLabel;
    const reel=option.reelImage?img(option.reelImage,'option-reel'):document.createElement('span');
    if(option.reelImage){reel.alt=t('reelLevel');}
    else {reel.className='unknown-level';reel.textContent=t('unknownLevel');}
    const material=document.createElement('span');material.className='option-material';material.textContent=materialName;
    button.append(slot,reel,material);
    if(option.nozzle){
      const nozzle=document.createElement('span');nozzle.className='option-nozzle';nozzle.textContent=option.nozzle;button.append(nozzle);
    }
    button.onclick=()=>{
      picker.selected=option;picker.status='';by('pickerStatus').textContent='';
      for(const tile of opts.querySelectorAll('button'))tile.setAttribute('aria-pressed',String(tile===button));
      by('pickerConfirm').disabled=false;
    };
    const target=document.createElement('div');target.className='option-target';target.dataset.detail='option';target.dataset.tray=option.tray;
    if(button.disabled){target.tabIndex=0;target.setAttribute('aria-label',button.getAttribute('aria-label'));}
    target.append(button);rows.get(option.row).append(target);
  }
}
function finishPicker(confirm){
  if(!picker)return;
  if(confirm){
    if(!picker.options.includes(picker.selected))return;
    post('chooseTray',{slot:picker.slot,tray:picker.selected.tray,request:picker.request});
  }else post('pickerClosed',{request:picker.request});
  const slot=picker.slot;
  hideFilamentDetails();picker=null;by('picker').close();show();
  by('swatches').querySelector(`[data-edit="${slot}"]`)?.focus();
}
by('pickerConfirm').onclick=()=>finishPicker(true);
by('pickerClose').onclick=()=>finishPicker(false);
by('picker').oncancel=e=>{e.preventDefault();finishPicker(false);};
by('pickerRefresh').onclick=readPicker;
function editState(data){
  if(data.token!==token)return;
  working=false;drafts=new Map(data.drafts.map(c=>[c.slot,c]));mapMessage=data.message?.zh?data.message:'';show();
}
by('save').onclick=()=>{if(location.protocol==='panda:'){saveImage();return;}working=true;mapMessage='saving';show();post('commit');};
by('close').onclick=()=>post('closeWithoutSaving');
by('refresh').onclick=()=>post('refresh');
by('capture').onclick=()=>post('ams');by('screenSettings').onclick=()=>post('screenSettings');
by('sources').onchange=e=>{post('select',{id:e.target.value});e.target.value=active;};
function setLanguage(value){language=value;localizeControls();setSources({list:sources,id:active});if(picker)renderPicker();show();}
function setMode(value){mode=value;modeShortcut.reset();selection=-1;hideCursor();show();}
const modeShortcut=bindPreviewModes(by('gl'),()=>pathOK&&!working&&!picker,()=>setMode(mode==='browse'?'inspect':'browse'));
by('browseMode').onclick=()=>setMode('browse');
by('pickMode').onclick=()=>setMode('inspect');
const stage=by('stage');
by('allColors').onclick=()=>{selection=-1;show();};
let hoverFrame=0;
const peerCursor=by('peerCursor');
function hideCursor(){cancelAnimationFrame(hoverFrame);peerCursor.hidden=true;inspectFilament(selection);}
function cursor(e){
  const rect=stage.getBoundingClientRect();
  const x=e.clientX-rect.left,y=e.clientY-rect.top,half=rect.width/2;
  if(!pathOK||picker||e.pointerType==='touch'||x<0||x>=rect.width||y<0||y>=rect.height||
     e.target.closest('#previewTools,#actions')){hideCursor();return;}
  peerCursor.style.left=(x<half ? x+half : x-half)+'px';
  peerCursor.style.top=y+'px';
  peerCursor.hidden=false;
  cancelAnimationFrame(hoverFrame);
  if(mode==='inspect'&&!drag){
    hoverFrame=requestAnimationFrame(()=>inspectFilament(viewer.pick(e.clientX,e.clientY)));
  }
}
function zoom(factor){if(viewer){viewer.zoom=Math.min(30,Math.max(.15,viewer.zoom*factor));viewer.draw();}}
function pan(dx,dy){
  const unit=1.76*viewer.radius/(viewer.zoom*Math.max(1,Math.min(stage.clientHeight,stage.clientWidth/2)));
  viewer.pan[0]-=dx*unit;viewer.pan[1]+=dy*unit;viewer.draw();
}
by('full').onclick=()=>post('fullscreen');by('minus').onclick=()=>zoom(.8);by('plus').onclick=()=>zoom(1.25);
by('home').onclick=()=>{selection=-1;viewer?.reset();show();};
let drag,pinch=null;
stage.onpointerdown=e=>{if(e.target.closest('button,#previewTools')||!pathOK)return;drag={ox:e.clientX,oy:e.clientY,x:e.clientX,y:e.clientY,pan:e.shiftKey||e.button!==0};stage.setPointerCapture(e.pointerId);};
stage.onpointermove=e=>{cursor(e);if(!drag)return;const dx=e.clientX-drag.x,dy=e.clientY-drag.y;drag.x=e.clientX;drag.y=e.clientY;
  if(drag.pan)pan(dx,dy);else if(mode==='browse'){viewer.az-=dx*.009;viewer.el=Math.max(-1.565,Math.min(1.565,viewer.el+dy*.009));viewer.draw();}
};
stage.onpointerup=e=>{if(drag&&!drag.pan&&mode==='inspect'&&Math.hypot(e.clientX-drag.ox,e.clientY-drag.oy)<4){selection=viewer.pick(e.clientX,e.clientY);show();}drag=null;};
stage.onpointercancel=()=>{drag=null;hideCursor();};stage.onpointerleave=hideCursor;stage.oncontextmenu=e=>e.preventDefault();
bindPreviewScroll(stage, (event, shouldPan, dx, dy) => {
  if (pinch !== null || !pathOK) return;
  if (shouldPan) pan(-dx, -dy);
  else zoom(Math.exp(-Math.max(-100, Math.min(100, dy)) * 0.008));
});
stage.addEventListener('gesturestart',e=>{e.preventDefault();pinch=1;},{passive:false});
stage.addEventListener('gesturechange',e=>{e.preventDefault();if(pinch!==null&&e.scale>0){zoom(e.scale/pinch);pinch=e.scale;}},{passive:false});
stage.addEventListener('gestureend',e=>{e.preventDefault();pinch=null;},{passive:false});
window.addEventListener('blur',hideCursor);
new ResizeObserver(()=>{hideCursor();viewer?.draw();}).observe(stage);
function saveImage(options={}){
  const focus=options.focus??-1,single=options.single??false;
  if(!completeMapping()||!pathOK)return;
  const sel=selection;by('gl').hidden=false;
  const previousZoom=viewer.zoom,previousPan=[...viewer.pan];
  if(focus>=0){viewer.frameTool(focus);viewer.selected=-1;}else if(single&&viewer.zoom===1){viewer.zoom=1.30;}
  const out=document.createElement('canvas');out.width=single?2160:3840;out.height=single?3840:2160;
  const ctx=out.getContext('2d');ctx.fillStyle='#f3f5f1';ctx.fillRect(0,0,out.width,out.height);
  function text(str,x,y,size,color='#273c31',weight=450,maxWidth=out.width-x-60){ctx.fillStyle=color;ctx.font=weight+' '+size+'px -apple-system,BlinkMacSystemFont,sans-serif';ctx.fillText(str,x,y,maxWidth);}
  text(focus>=0?t('focusedTitle',{mapping:filamentLabel(focus,cards.get(focus))}):t('exportTitle'),80,104,68,'#233b2d',650);text(displayText(details),82,170,33);
  for(let i=single?1:0;i<2;i++){
    const x=single?60:60+i*1870,pw=single?2040:1840,ph=single?3030:1530;
    ctx.fillStyle=i?'#e5ede6':'#e9ede8';ctx.fillRect(x,208,pw,ph);
    text(t(i?'actualTitle':'designTitle'),x+48,304,55,'#273c31',650);
    viewer.colors(i?actualColors():original);viewer.paint(pw-40,ph-100);ctx.drawImage(viewer.canvas,x+20,308,pw-40,ph-100);
  }
  const legendY=single?3320:1818;
  text(stampText()+'    ·    '+t('legend'),80,legendY,39);
  const list=[...cards.values()].sort((a,b)=>a.slot-b.slot);
  const columns=single?Math.max(2,Math.ceil(list.length/4)):Math.max(4,Math.ceil(list.length/2)),col=(out.width-150)/columns;
  list.forEach((c,j)=>{
    const x=80+(j%columns)*col,y=legendY+42+Math.floor(j/columns)*100;
    const box=(xx,color)=>{ctx.fillStyle=color;ctx.fillRect(xx,y,56,48);ctx.strokeStyle='#819087';ctx.strokeRect(xx,y,56,48);};
    const font=Math.min(38,col*.075);
    text(t('filament',{id:c.slot+1}),x,y+40,font,'#273c31',450,col*.20);box(x+col*.22,original[c.slot]);text('→',x+col*.34,y+40,font);box(x+col*.44,c.color);
    text(t('slot',{id:c.tray}),x+col*.57,y+40,font,diff(original[c.slot],c.color)?'#894313':'#33483a',600);
  });
  viewer.zoom=previousZoom;viewer.pan=previousPan;viewer.selected=sel;selection=sel;show();
  post('save',{png:out.toDataURL('image/png').split(',')[1]});
}
localizeControls();show();post('ready');
