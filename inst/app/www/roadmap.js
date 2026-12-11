/* Roadmap canvas v3: chronogram, value chain, delivery, value and acceleration.
   Investment builds enablers; enablers and the process's target maturity
   make milestones possible; milestones move metrics up their impact curve;
   metrics create value. Runs in the browser: R sends a payload
   ("roadmap-data") and receives the selection as input "<ns>selection". */
(function(){
'use strict';
const S={p:null,sel:null,view:'chrono'};
const esc=s=>String(s==null?'':s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
const arr=x=>x==null?[]:Array.isArray(x)?x:[x];
const fmtM=(v,d=1)=>(v<0?'−':'')+'$'+Math.abs(v).toFixed(d)+'M';
const qlab=t=>{const e=Math.ceil(t*4-1e-9)/4-0.25,y=Math.floor(e+1e-9);return y+' Q'+(Math.round((e-y)*4)+1)};
const cut=(s,n)=>s.length>n?s.slice(0,n-1)+'…':s;
const root=()=>document.querySelector('.rm-root');
const q=s=>root()&&root().querySelector(s);
const LV=l=>'M'+l;

let EN={},MS={},MT={},PR={},DEP={},PRE={};
function index(p){
  EN={};MS={};MT={};PR={};DEP={};PRE={};
  p.enablers.forEach(e=>{EN[e.id]=e;PRE[e.id]=arr(p.prereq[e.id]);DEP[e.id]=[]});
  p.enablers.forEach(e=>PRE[e.id].forEach(x=>DEP[x]&&DEP[x].push(e.id)));
  p.milestones.forEach(m=>{m.metrics=arr(m.metrics);MS[m.id]=m});
  p.metrics.forEach(k=>{k.milestones=p.mlinks.filter(l=>l.metric===k.id).map(l=>l.milestone);MT[k.id]=k});
  p.processes.forEach(x=>{x.path=arr(x.path);x.hist=arr(x.hist);PR[x.id]=x});
  p.links=arr(p.links);p.mlinks=arr(p.mlinks);
}
function walk(ids,next){const out=new Set(),st=[...ids];while(st.length){const id=st.pop();(next[id]||[]).forEach(n=>{if(!out.has(n)){out.add(n);st.push(n)}})}return out}
const ensOf=ms=>{const d=new Set(S.p.links.filter(l=>ms.has(l.milestone)).map(l=>l.enabler));return{direct:d,all:new Set([...d,...walk(d,PRE)])}};

function highlight(){
  const s=S.sel,p=S.p;if(!s||!p)return null;let ms,mt,proc,E;
  if(s.type==='milestone'){ms=new Set([s.id]);mt=new Set(MS[s.id].metrics);E=ensOf(ms);proc=new Set([MS[s.id].process,...[...mt].map(k=>MT[k]&&MT[k].process)])}
  else if(s.type==='enabler'){const down=walk([s.id],DEP);ms=new Set(p.links.filter(l=>l.enabler===s.id||down.has(l.enabler)).map(l=>l.milestone));
    E={direct:new Set([s.id]),all:new Set([s.id,...walk([s.id],PRE),...down])};mt=new Set([...ms].flatMap(m=>MS[m]?MS[m].metrics:[]));
    proc=new Set([...[...ms].map(m=>MS[m]&&MS[m].process),...[...mt].map(k=>MT[k]&&MT[k].process)])}
  else if(s.type==='metric'){mt=new Set([s.id]);ms=new Set(MT[s.id].milestones);E=ensOf(ms);proc=new Set([MT[s.id].process])}
  else{ms=new Set(p.milestones.filter(m=>m.process===s.id).map(m=>m.id));mt=new Set(p.metrics.filter(k=>k.process===s.id).map(k=>k.id));E=ensOf(ms);proc=new Set([s.id])}
  return{direct:E.direct,en:E.all,ms,mt,proc}}

const tipM=m=>{const pr=PR[m.process],mts=m.metrics.map(k=>MT[k]).filter(Boolean);
  return `<b>${esc(m.name)}</b><br>${esc(pr?pr.name:m.process)} · ${LV(m.level)}<br>due ${esc(m.due)} · ready ${qlab(m.t_ready)}${m.late?' · <b>late</b>':''}${mts.length?'<br>moves '+mts.map(k=>esc(k.name)).join(', '):'<br>moves no metric'}`};
const lvlTxt=pr=>pr.tgt>pr.cur?`${LV(pr.cur)} → ${LV(pr.tgt)}`:`${LV(pr.cur)} · stays`;

/* ---------- chronogram ---------- */
function renderChrono(H){
  const p=S.p,box=q('.rm-viz'),W=Math.max(720,box.parentElement.clientWidth),L=230,R=24;
  const ens=p.enablers.filter(e=>e.show),ms=p.milestones.filter(m=>m.show);
  const T0=Math.floor(Math.min(...p.enablers.map(e=>e.t0))),T1=Math.max(T0+4,Math.ceil(Math.max(...p.enablers.map(e=>Math.max(e.t1,e.t1_plan)),...ms.map(m=>Math.max(m.t_due,m.t_ready)))));
  const x=t=>L+(t-T0)/(T1-T0)*(W-L-R);
  let y=34;const body=[],pos={};
  const band=(title)=>{body.push(`<text class="c-band" x="0" y="${y+10}">${title}</text>`);y+=24};
  // processes: maturity strip + milestones
  band('Processes · maturity and milestones');
  p.processes.filter(pr=>pr.show).forEach(pr=>{
    const pm=ms.filter(m=>m.process===pr.id);if(!pm.length&&pr.tgt<=pr.cur)return;
    const cy=y+9,off=H&&!H.proc.has(pr.id);
    const tip=`<b>${esc(pr.name)}</b><br>${esc(pr.owner)}<br>${lvlTxt(pr)}${pr.tgt!==pr.base?' (base '+LV(pr.base)+')':''}${pr.value>0?'<br>'+fmtM(pr.value)+' / yr at full adoption':''}`;
    body.push(`<text class="c-lane${off?' off':''}" x="0" y="${cy+1}" data-sel="process:${pr.id}" data-tip="${esc(tip)}">${esc(cut(pr.name,30))}</text><text class="c-lvl${off?' off':''}" x="0" y="${cy+14}">${lvlTxt(pr)}</text>`);
    // strip: level segments over time
    const seg=[{l:pr.cur,t:T0}];pr.path.forEach(s=>seg.push({l:s.level,t:s.t==null?T0:Math.max(T0,s.t)}));
    const sy=cy+9;
    seg.forEach((s,i)=>{const t2=i<seg.length-1?seg[i+1].t:T1;if(t2<=s.t+1e-6)return;const x1=x(s.t),x2=x(t2);
      body.push(`<rect class="c-mat l${s.l}${off?' off':''}" x="${x1}" y="${sy-3}" width="${Math.max(1,x2-x1)}" height="6" rx="1"><title>${LV(s.l)} from ${s.t<=T0?'today':qlab(s.t)}</title></rect>`);
      if(x2-x1>26)body.push(`<text class="c-matl${off?' off':''}" x="${x1+4}" y="${sy+14}">${LV(s.l)}</text>`)});
    body.push(`<line class="c-lane-l" x1="${L}" x2="${W-R}" y1="${cy}" y2="${cy}"/>`);
    pm.forEach(m=>{const xd=x(m.t_due),rad=7;
      let cls=H?(H.ms.has(m.id)?'on':'off'):'';if(S.sel&&S.sel.type==='milestone'&&S.sel.id===m.id)cls+=' sel';
      if(m.late)cls+=' late';if(!m.metrics.length)cls+=' novalue';
      const late=m.late?`<line class="c-late" x1="${xd}" x2="${x(m.t_ready)}" y1="${cy}" y2="${cy}"/><circle class="c-late-dot" cx="${x(m.t_ready)}" cy="${cy}" r="2"/>`:'';
      const anc=xd>W-R-130?'end':xd<L+130?'start':'middle',lab=H&&H.ms.has(m.id)?`<text class="c-rlab" x="${anc==='end'?xd+rad:anc==='start'?xd-rad:xd}" y="${cy-rad-4}" text-anchor="${anc}">${esc(cut(m.name,38))}</text>`:'';
      body.push(`<g class="c-res ${cls}" data-sel="milestone:${m.id}" data-tip="${esc(tipM(m))}">${late}<circle cx="${xd}" cy="${cy}" r="${rad}"/><text class="c-mlv" x="${xd}" y="${cy+3}">${m.level}</text>${lab}</g>`)});
    y+=40});
  y+=6;
  // enablers: group > concept > enabler
  band('Enablers');
  p.groups.forEach(g=>{const ge=ens.filter(e=>e.grp===g.id);if(!ge.length)return;
    body.push(`<circle cx="4" cy="${y+5}" r="3.5" class="c-gdot ${g.id}"/><text class="c-group" x="14" y="${y+9}">${esc(g.name)}</text>`);y+=20;
    [...new Set(ge.map(e=>e.concept))].forEach(cn=>{
      const ce=ge.filter(e=>e.concept===cn);
      const conOff=H&&!ce.some(e=>H.en.has(e.id));
      body.push(`<text class="c-concept${conOff?' off':''}" x="14" y="${y+9}">${esc(cut(cn,34))}</text>`);y+=16;
      ce.forEach(e=>{const cy=y+7,x1=x(e.t0),x2=x(e.t1);pos[e.id]={cy,x1,x2};
        let cls='';if(H)cls=H.direct.has(e.id)?'on':H.en.has(e.id)?'found':'off';
        if(S.sel&&S.sel.type==='enabler'&&S.sel.id===e.id)cls+=' sel';if(e.issue)cls+=' issue';
        const moved=e.compression>0.005||e.t0_plan-e.t0>0.01;
        const ghost=moved?`<rect class="c-ghost" x="${x(e.t0_plan)}" y="${cy-3}" width="${Math.max(2,x(e.t1_plan)-x(e.t0_plan))}" height="6" rx="3"/>`:'';
        const tip=`<b>${esc(e.name)}</b><br>${LV(e.level)} · ${esc(e.concept)} · ${esc(e.sub)}<br>${e.start} – ${e.end}${moved?'<br>scenario '+qlab(e.t0+0.001)+' – '+qlab(e.t1)+(e.t0_plan-e.t0>0.01?' · starts earlier':'')+(e.compression>0.005?' · '+Math.round(e.compression*100)+'% shorter':''):''}<br>${fmtM(e.cost)} to horizon${e.basis==='per_process'?' · per process ('+e.n+' of '+e.N+')':''}${e.issue?'<br><b>'+esc(e.issue)+'</b>':''}`;
        body.push(`<g class="c-bar ${cls}" data-sel="enabler:${e.id}" data-tip="${esc(tip)}"><text class="c-elab" x="26" y="${cy+3.5}">${esc(cut(e.name,28))}</text><text class="c-elv" x="${L-8}" y="${cy+3.5}">${LV(e.level)}</text>${ghost}<rect class="b ${e.grp}" x="${x1}" y="${cy-3}" width="${Math.max(3,x2-x1)}" height="6" rx="3"/></g>`);
        y+=16});
      y+=4});
    y+=8});
  const Ht=y+8,grid=[];
  for(let t=T0;t<=T1+1e-9;t+=.25){const yr=Math.abs(t-Math.round(t))<1e-6;
    grid.push(`<line class="c-grid${yr?' yr':''}" x1="${x(t)}" x2="${x(t)}" y1="${yr?8:20}" y2="${Ht}"/>`);
    if(yr&&t<T1-1e-9)grid.push(`<text class="c-axis" x="${x(t)+5}" y="16">${Math.round(t)}</text>`)}
  if(p.today>T0&&p.today<T1)grid.push(`<line class="c-today" x1="${x(p.today)}" x2="${x(p.today)}" y1="8" y2="${Ht}"/><text class="c-today-t" x="${x(p.today)+4}" y="28">today</text>`);
  const pairs=new Set(arr(p.issues).filter(i=>i.related_id).map(i=>i.related_id+'>'+i.enabler_id));
  const edges=[];ens.forEach(d=>PRE[d.id].forEach(pr=>{const a=pos[pr],b=pos[d.id];if(!a||!b)return;
    if(!pairs.has(pr+'>'+d.id))return;          // only late dependencies: the value chain shows structure
    const xs=a.x2;
    edges.push(xs<=b.x1+1?`<path class="c-edge bad" d="M${xs},${a.cy}C${xs+14},${a.cy} ${b.x1-14},${b.cy} ${b.x1},${b.cy}"/>`
      :`<path class="c-edge bad" d="M${xs},${a.cy}L${xs},${b.cy}"/>`)}));
  box.innerHTML=`<svg width="${W}" height="${Ht}" viewBox="0 0 ${W} ${Ht}" role="img" aria-label="Chronogram">${grid.join('')}${edges.join('')}${body.join('')}</svg>`;
  q('.rm-legend').innerHTML='<span><i class="lg mstrip"></i>process maturity over time (M1 light → M5 dark)</span><span><i class="lg dot lvl">3</i>milestone and its level</span><span><i class="lg hollow"></i>moves no metric</span><span><i class="lg late"></i>late: ready after due</span><span><i class="lg ghost"></i>plan dates, when brought forward or shortened</span>'}

/* ---------- value chain ---------- */
function renderChain(H){
  const p=S.p,box=q('.rm-viz'),W=Math.max(760,box.parentElement.clientWidth);
  const ms=p.milestones.filter(m=>m.show),ens=p.enablers.filter(e=>e.show),mts=p.metrics.filter(k=>k.show);
  const msIds=new Set(ms.map(m=>m.id));
  const directIds=new Set(p.links.filter(l=>msIds.has(l.milestone)).map(l=>l.enabler));
  const gi=g=>p.groups.findIndex(x=>x.id===g);
  const byG=(a,b)=>gi(a.grp)-gi(b.grp)||a.concept.localeCompare(b.concept)||a.name.localeCompare(b.name);
  const procs=p.processes.filter(x=>x.show&&(ms.some(m=>m.process===x.id)||mts.some(k=>k.process===x.id)));
  const order=procs.map(x=>x.id);
  const cols=[
    {t:'Foundations',items:ens.filter(e=>!directIds.has(e.id)).sort(byG).map(e=>({id:e.id,type:'enabler',name:e.name,g:e.grp,tag:LV(e.level)}))},
    {t:'Enablers',items:ens.filter(e=>directIds.has(e.id)).sort(byG).map(e=>({id:e.id,type:'enabler',name:e.name,g:e.grp,tag:LV(e.level)}))},
    {t:'Milestones',items:ms.slice().sort((a,b)=>order.indexOf(a.process)-order.indexOf(b.process)||a.level-b.level||a.t_due-b.t_due).map(m=>({id:m.id,type:'milestone',name:m.name,tag:LV(m.level),late:m.late}))},
    {t:'Metrics',items:mts.slice().sort((a,b)=>order.indexOf(a.process)-order.indexOf(b.process)||b.run-a.run).map(k=>({id:k.id,type:'metric',name:k.name,v:k.run}))},
    {t:'Processes',items:procs.map(x=>({id:x.id,type:'process',name:x.name,v:x.value,tag:LV(x.tgt)}))}];
  const NH=22,GAP=6,TOP=30,wts=[.9,.9,1.2,1.1,1.25],ws=wts.reduce((a,b)=>a+b,0),gap=30;
  const cws=wts.map(w=>w/ws*(W-gap*4)),cx0=[];cws.reduce((a,w,i)=>(cx0[i]=a,a+w+gap),0);
  const maxN=Math.max(1,...cols.map(c=>c.items.length)),Ht=TOP+maxN*(NH+GAP)+8,P={},nodes=[],links=[];
  cols.forEach((c,ci)=>{const x0=cx0[ci],nw=cws[ci],off=TOP+(maxN-c.items.length)*(NH+GAP)/2;
    nodes.push(`<text class="c-band" x="${x0}" y="12">${c.t}</text>`);
    c.items.forEach((it,i)=>{const y0=off+i*(NH+GAP);P[it.type+it.id]={x0,x1:x0+nw,cy:y0+NH/2};
      let cls='';if(H){const on=it.type==='enabler'?H.en.has(it.id):it.type==='milestone'?H.ms.has(it.id):it.type==='metric'?H.mt.has(it.id):H.proc.has(it.id);
        cls=on?'on':'off';if(on&&it.type==='enabler'&&!H.direct.has(it.id))cls+=' found'}
      if(S.sel&&S.sel.type===it.type&&S.sel.id===it.id)cls+=' sel';if(it.late||(it.type==='enabler'&&EN[it.id].issue))cls+=' bad';
      const hasV=it.v!=null&&it.v>0,tagW=it.tag?it.tag.length*6+8:0,maxc=Math.floor((nw-(hasV?48:14)-(it.g?8:0)-tagW)/6.3);
      const right=hasV?`<text class="n-val" x="${x0+nw-8}" y="${y0+NH/2+3.5}" text-anchor="end">${fmtM(it.v,it.v<10?1:0)}</text>`:'';
      const mark=it.g?`<circle class="c-gdot ${it.g}" cx="${x0+9}" cy="${y0+NH/2}" r="3"/>`:'';
      const tx=x0+(it.g?18:10);
      const tag=it.tag?`<text class="n-tag" x="${tx}" y="${y0+NH/2+3.5}">${esc(it.tag)}</text>`:'';
      nodes.push(`<g class="n ${it.type} ${cls}" data-sel="${it.type}:${it.id}" data-tip="<b>${esc(it.name)}</b>"><rect x="${x0}" y="${y0}" width="${nw}" height="${NH}" rx="11"/>${mark}${tag}<text class="n-t" x="${tx+tagW}" y="${y0+NH/2+3.5}">${esc(cut(it.name,Math.max(4,maxc)))}</text>${right}</g>`)})});
  const curve=(a,b,c)=>`<path class="l ${c}" d="M${a.x1},${a.cy}C${(a.x1+b.x0)/2},${a.cy} ${(a.x1+b.x0)/2},${b.cy} ${b.x0},${b.cy}"/>`;
  const st=on=>H?(on?'on':'off'):'';
  // dependencies: foundation -> enabler across columns as curves; within a column (a prerequisite that
  // another milestone also requires directly, or a foundation of a foundation) as arcs on the right,
  // drawn for the selected chain only to keep the chart readable
  const gapR=gap*.9,arc=(a,b,c)=>{const bl=Math.min(gapR,10+Math.abs(b.cy-a.cy)*.25);
    return `<path class="l ${c}" d="M${a.x1},${a.cy}C${a.x1+bl},${a.cy} ${b.x1+bl},${b.cy} ${b.x1},${b.cy}"/>`};
  const back=(a,b,c)=>`<path class="l ${c}" d="M${a.x0},${a.cy}C${a.x0-22},${a.cy} ${b.x1+22},${b.cy} ${b.x1},${b.cy}"/>`;
  ens.forEach(d=>PRE[d.id].forEach(pr=>{const a=P['enabler'+pr],b=P['enabler'+d.id];if(!a||!b)return;
    const on=H&&H.en.has(pr)&&H.en.has(d.id);
    if(!directIds.has(pr)&&directIds.has(d.id))links.push(curve(a,b,'dep '+st(on)));
    else if(on)links.push(directIds.has(pr)===directIds.has(d.id)?arc(a,b,'dep on'):back(a,b,'dep on'))}));
  p.links.forEach(l=>{const a=P['enabler'+l.enabler],b=P['milestone'+l.milestone];if(a&&b)links.push(curve(a,b,st(H&&H.ms.has(l.milestone)&&H.en.has(l.enabler))))});
  p.mlinks.forEach(l=>{const a=P['milestone'+l.milestone],b=P['metric'+l.metric];if(a&&b)links.push(curve(a,b,st(H&&H.ms.has(l.milestone)&&H.mt.has(l.metric))))});
  mts.forEach(k=>{const a=P['metric'+k.id],b=P['process'+k.process];if(a&&b)links.push(curve(a,b,st(H&&H.mt.has(k.id))))});
  box.innerHTML=`<svg width="${W}" height="${Ht}" viewBox="0 0 ${W} ${Ht}" role="img" aria-label="Value chain">${links.join('')}${nodes.join('')}</svg>`;
  q('.rm-legend').innerHTML='<span>Foundations are needed by enablers · enablers make milestones possible · milestones move metrics up their curve · metrics create value for processes</span><span>M = maturity level · $ = value per year at full adoption · dashed = prerequisite · on a selection, lighter enablers are foundations (needed by the enablers it requires)</span>'}

/* ---------- delivery ---------- */
// year of a go-live / ready time (end-of-quarter decimal, e.g. 2027.0 = end of 2026 Q4)
const yearOf=t=>Math.floor(Math.ceil(t*4-1e-9)/4-0.25+1e-9);
// a process's level at time t: start level, then history steps, then the scenario path
function levelAt(pr,t){let l=pr.start==null?pr.cur:pr.start;
  pr.hist.forEach(s=>{if(s.t!=null&&s.t<=t+1e-9)l=Math.max(l,s.level)});
  if(t>=S.p.today||!pr.hist.length)l=Math.max(l,pr.cur);
  pr.path.forEach(s=>{if(s.t==null||s.t<=t+1e-9)l=Math.max(l,s.level)});return l}
function deliveryData(){
  const p=S.p,ens=p.enablers.filter(e=>e.show),ms=p.milestones.filter(m=>m.show),prs=p.processes.filter(x=>x.show);
  const ys=[...ens.map(e=>yearOf(e.t1)),...ms.map(m=>yearOf(m.t_ready))];
  if(!ys.length)return null;
  const y0=Math.min(...ys),y1=Math.max(...ys),rows=[];
  for(let y=y0;y<=y1;y++){
    const e=ens.filter(x=>yearOf(x.t1)===y),m=ms.filter(x=>yearOf(x.t_ready)===y),lv=[0,0,0,0,0];
    prs.forEach(pr=>lv[levelAt(pr,y+1)-1]++);
    rows.push({y,e,m,late:m.filter(x=>x.late).length,lv,avg:prs.length?lv.reduce((a,n,i)=>a+n*(i+1),0)/prs.length:NaN})}
  return{rows,n:prs.length}}
function renderDelivery(){
  const p=S.p,box=q('.rm-viz'),W=Math.max(720,box.parentElement.clientWidth),D=deliveryData();
  if(!D){box.innerHTML='<p class="hint">No milestone in scope.</p>';q('.rm-legend').innerHTML='';return}
  const R=D.rows,L=44,Rm=16,H=210,T=18,B=26,n=R.length,cw=(W-L-Rm)/n;
  const today=p.today,past=y=>y+1<=today+1e-9;
  const ticks=(mx)=>{const st=mx<=5?1:mx<=10?2:mx<=25?5:10;const o=[];for(let v=0;v<=mx;v+=st)o.push(v);return o};
  const frame=(mx,title,fmt)=>{const sy=v=>T+(1-v/mx)*(H-T-B);let o='';
    ticks(mx).forEach(v=>{o+=`<line class="ch-grid" x1="${L}" x2="${W-Rm}" y1="${sy(v)}" y2="${sy(v)}"/><text class="c-axis" x="${L-8}" y="${sy(v)+3.5}" text-anchor="end">${fmt?fmt(v):v}</text>`});
    R.forEach((r,i)=>{o+=`<text class="c-axis${past(r.y)?' d-past':''}" x="${L+cw*(i+.5)}" y="${H-8}" text-anchor="middle">${r.y}</text>`});
    const tx=L+cw*(today-R[0].y);
    if(today>R[0].y&&today<R[R.length-1].y+1)o+=`<line class="c-today" x1="${tx}" x2="${tx}" y1="${T-6}" y2="${H-B}"/><text class="c-today-t" x="${tx+4}" y="${T-2}">today</text>`;
    return{o,sy}};
  // 1. enablers live and milestones achieved per year
  const mx1=Math.max(1,...R.map(r=>Math.max(r.e.length,r.m.length)));const top1=ticks(Math.ceil(mx1*1.1)).slice(-1)[0]<mx1?mx1:Math.ceil(mx1*1.1);
  const f1=frame(top1);let b1=f1.o;const bw=Math.min(26,cw*.32);
  const list=(xs,f)=>xs.slice(0,12).map(f).join('<br>')+(xs.length>12?`<br>… and ${xs.length-12} more`:'');
  R.forEach((r,i)=>{const cx=L+cw*(i+.5),sy=f1.sy,base=sy(0);
    if(r.e.length){const tip=`<b>${r.y}: ${r.e.length} enabler${r.e.length>1?'s':''} live</b><br>`+list(r.e,e=>esc(e.name));
      b1+=`<rect class="d-en" x="${cx-bw-1}" y="${sy(r.e.length)}" width="${bw}" height="${base-sy(r.e.length)}" data-tip="${esc(tip)}"/><text class="d-n" x="${cx-bw/2-1}" y="${sy(r.e.length)-4}" text-anchor="middle">${r.e.length}</text>`}
    if(r.m.length){const ok=r.m.length-r.late,tip=`<b>${r.y}: ${r.m.length} milestone${r.m.length>1?'s':''} achieved</b>${r.late?` (${r.late} late)`:''}<br>`+list(r.m,m=>esc(m.name)+(m.late?' · <b>late</b>':''));
      b1+=`<g data-tip="${esc(tip)}"><rect class="d-ms" x="${cx+1}" y="${sy(ok)}" width="${bw}" height="${base-sy(ok)}"/>`+
        (r.late?`<rect class="d-late" x="${cx+1.5}" y="${sy(r.m.length)+.5}" width="${bw-1}" height="${sy(ok)-sy(r.m.length)-1}"/>`:'')+
        `<text class="d-n" x="${cx+1+bw/2}" y="${sy(r.m.length)-4}" text-anchor="middle">${r.m.length}</text></g>`}});
  // 2. processes per maturity level at the end of each year
  const f2=frame(Math.max(1,D.n));let b2=f2.o;const bw2=Math.min(44,cw*.6);
  R.forEach((r,i)=>{const cx=L+cw*(i+.5),sy=f2.sy;let acc=0;
    const tip=`<b>End of ${r.y}</b><br>`+r.lv.map((k,j)=>k?`${LV(j+1)} ${p.levels[j]?esc(p.levels[j].name):''}: ${k}`:'').filter(Boolean).join('<br>')+`<br>average ${r.avg.toFixed(2)}`;
    let g=`<g data-tip="${esc(tip)}">`;
    r.lv.forEach((k,j)=>{if(!k)return;const y1=sy(acc+k),y2=sy(acc);g+=`<rect class="c-mat l${j+1}" x="${cx-bw2/2}" y="${y1}" width="${bw2}" height="${y2-y1-.5}"/>`+(y2-y1>13?`<text class="d-lv${j>=3?' inv':''}" x="${cx}" y="${(y1+y2)/2+3.5}" text-anchor="middle">${k}</text>`:'');acc+=k});
    b2+=g+'</g>'});
  const svg=(b,label)=>`<svg width="${W}" height="${H}" viewBox="0 0 ${W} ${H}" role="img" aria-label="${label}">${b}</svg>`;
  const head=(t,h)=>`<div class="d-h"><span>${t}</span><span class="hint">${h}</span></div>`;
  const lg=`<span class="d-key"><i class="d-en"></i>enablers live</span><span class="d-key"><i class="d-ms"></i>milestones achieved</span><span class="d-key"><i class="d-late"></i>of which late</span>`;
  const lg2=[1,2,3,4,5].map(l=>`<span class="d-key"><i class="c-mat l${l}"></i>${LV(l)}${p.levels[l-1]?' '+esc(p.levels[l-1].name):''}</span>`).join('');
  const th=`<tr><th>Year</th><th class="r">Enablers live</th><th class="r">Milestones achieved</th><th class="r">of which late</th>${[1,2,3,4,5].map(l=>`<th class="r">${LV(l)}</th>`).join('')}<th class="r">Average level</th></tr>`;
  const tr=R.map(r=>`<tr class="${past(r.y)?'d-past':''}"><td>${r.y}</td><td class="r">${r.e.length||'–'}</td><td class="r">${r.m.length||'–'}</td><td class="r">${r.late||'–'}</td>${r.lv.map(k=>`<td class="r">${k||'–'}</td>`).join('')}<td class="r">${r.avg.toFixed(2)}</td></tr>`).join('');
  const tot=`<tr class="d-tot"><td>Total</td><td class="r">${R.reduce((a,r)=>a+r.e.length,0)}</td><td class="r">${R.reduce((a,r)=>a+r.m.length,0)}</td><td class="r">${R.reduce((a,r)=>a+r.late,0)}</td><td colspan="6" class="r hint">processes at the end of the last year: ${D.n}</td></tr>`;
  box.innerHTML=`<div class="dlv">`+
    head('Enablers live and milestones achieved, per year','a maturing programme builds fewer enablers and achieves more milestones each year')+`<div class="d-keys">${lg}</div>`+svg(b1,'Enablers and milestones per year')+
    head('Processes by maturity level, at the end of each year',`${D.n} process${D.n===1?'':'es'} in scope`)+`<div class="d-keys">${lg2}</div>`+svg(b2,'Processes by maturity level')+
    head('By year','')+`<table class="tt d-tbl"><thead>${th}</thead><tbody>${tr}${tot}</tbody></table></div>`;
  q('.rm-legend').innerHTML='<span>Enablers by scenario go-live year, milestones by the year they are ready (enablers needed by the milestones shown; follows the scope and search) · maturity from the start level through history and the scenario targets · greyed years are before today</span>'}

/* ---------- value ---------- */
// value generated to the horizon, metrics of the same kind summed across processes (metric_group, else name)
const VCOL=['#257de0','#f47230','#00b894','#f2a600','#ee7fac'],VOTHER='#d5dadd';
function valueData(){
  const p=S.p,ys=arr(p.years),mts=p.metrics.filter(k=>PR[k.process]&&PR[k.process].show);
  const G={};
  mts.forEach(k=>{const v=arr(k.vals),tot=v.reduce((a,x)=>a+x,0);if(tot<=1e-9&&k.run<=1e-9)return;
    const g=G[k.group]||(G[k.group]={name:k.group,ms:[],vals:ys.map(()=>0),tot:0,run:0,pv:0,procs:new Set()});
    const lo=k.low==null?1:Math.min(k.low,1),hi=k.high==null?1:Math.max(k.high,1);
    g.ms.push({k,tot,lo:tot*lo,hi:tot*hi});v.forEach((x,i)=>g.vals[i]+=x);g.tot+=tot;g.lo=(g.lo||0)+tot*lo;g.hi=(g.hi||0)+tot*hi;g.run+=k.run;g.pv+=k.pv;g.procs.add(k.process)});
  const gs=Object.values(G).sort((a,b)=>b.tot-a.tot);gs.forEach(g=>g.ms.sort((a,b)=>b.tot-a.tot));
  return{ys,gs,unc:gs.some(g=>g.hi-g.lo>1e-6),tot:gs.reduce((a,g)=>a+g.tot,0),pv:gs.reduce((a,g)=>a+g.pv,0),run:gs.reduce((a,g)=>a+g.run,0)}}
function renderValue(){
  const p=S.p,box=q('.rm-viz'),W=Math.max(720,box.parentElement.clientWidth),D=valueData();
  if(!D.gs.length){box.innerHTML='<p class="hint">No value in scope.</p>';q('.rm-legend').innerHTML='';return}
  const head=(t,h)=>`<div class="d-h"><span>${t}</span><span class="hint">${h}</span></div>`;
  const pn=id=>PR[id]?esc(PR[id].name):esc(id);
  const tipG=g=>`<b>${esc(g.name)}</b><br>${fmtM(g.tot)} to ${D.ys[D.ys.length-1]} · ${fmtM(g.run)} / yr at the horizon<br>`+
    (D.unc?`P90 ${fmtM(g.lo)} · P10 ${fmtM(g.hi)}<br>`:'')+
    g.ms.slice(0,10).map(m=>`${pn(m.k.process)}: ${fmtM(m.tot)}`).join('<br>')+(g.ms.length>10?`<br>… and ${g.ms.length-10} more`:'');
  // 1. ranked bars: value to the horizon per group
  const LW=Math.min(260,Math.max(150,W*.26)),RW=150,bh=14,rh=24,T=6,H1=T+rh*D.gs.length+4,mx=Math.max(...D.gs.map(g=>Math.max(g.tot,g.hi||0)),1e-9);
  const bx=v=>LW+(W-LW-RW)*v/mx;
  let b1='';
  D.gs.forEach((g,i)=>{const y=T+i*rh,w=Math.max(bx(g.tot)-LW,1);
    b1+=`<g class="v-row" data-tip="${esc(tipG(g))}"><rect class="v-hit" x="0" y="${y}" width="${W}" height="${rh}"/>`+
      `<text class="v-lab" x="${LW-10}" y="${y+rh/2+4}" text-anchor="end">${esc(cut(g.name,Math.floor((LW-14)/6.9)))}</text>`+
      `<path class="v-bar" d="M${LW},${y+(rh-bh)/2}h${Math.max(w-4,0)}a4,4 0 0 1 4,4v${bh-8}a4,4 0 0 1 -4,4h${-Math.max(w-4,0)}z"/>`+
      (D.unc&&g.hi-g.lo>1e-6?`<line class="v-rng" x1="${bx(g.lo)}" x2="${bx(g.hi)}" y1="${y+rh/2}" y2="${y+rh/2}"/><line class="v-rng" x1="${bx(g.lo)}" x2="${bx(g.lo)}" y1="${y+rh/2-4}" y2="${y+rh/2+4}"/><line class="v-rng" x1="${bx(g.hi)}" x2="${bx(g.hi)}" y1="${y+rh/2-4}" y2="${y+rh/2+4}"/>`:'')+
      `<text class="v-val" x="${Math.max(LW+w,D.unc?bx(g.hi):0)+6}" y="${y+rh/2+4}">${fmtM(g.tot)}</text>`+
      `<text class="v-run" x="${W-4}" y="${y+rh/2+4}" text-anchor="end">${fmtM(g.run)} / yr</text></g>`});
  b1+=`<line class="v-base" x1="${LW}" x2="${LW}" y1="${T-2}" y2="${H1-2}"/>`;
  // 2. value per year, top five groups stacked + other
  const top=D.gs.slice(0,5),rest=D.gs.slice(5),ser=top.map((g,i)=>({name:g.name,vals:g.vals,c:VCOL[i]}));
  if(rest.length)ser.push({name:`Other (${rest.length})`,vals:D.ys.map((_,j)=>rest.reduce((a,g)=>a+g.vals[j],0)),c:VOTHER,other:true});
  const ys=D.ys,n=ys.length,L=52,Rm=16,H2=220,T2=16,B2=26,cw=(W-L-Rm)/n;
  const tots=ys.map((_,j)=>ser.reduce((a,s)=>a+s.vals[j],0)),mx2=Math.max(...tots,1e-9);
  const st=[1,2,5,10,20,25,50,100,200,500].find(x=>mx2/x<=6)||1000,top2=Math.ceil(mx2/st)*st,sy=v=>T2+(1-v/top2)*(H2-T2-B2);
  let b2='';for(let v=0;v<=top2+1e-9;v+=st)b2+=`<line class="ch-grid" x1="${L}" x2="${W-Rm}" y1="${sy(v)}" y2="${sy(v)}"/><text class="c-axis" x="${L-8}" y="${sy(v)+3.5}" text-anchor="end">${v}</text>`;
  const bw=Math.min(40,cw*.6);
  ys.forEach((y,j)=>{const cx=L+cw*(j+.5);let acc=0;
    b2+=`<text class="c-axis" x="${cx}" y="${H2-8}" text-anchor="middle">${y}</text>`;
    const segs=ser.map(s=>({s,v:s.vals[j]})).filter(x=>x.v>1e-6);
    segs.forEach((x,i)=>{const y1=sy(acc+x.v),y2=sy(acc),last=i===segs.length-1,h=Math.max(y2-y1,0);
      const tip=`<b>${y}: ${esc(x.s.name)}</b><br>${fmtM(x.v,2)} · ${(100*x.v/tots[j]).toFixed(0)}% of ${fmtM(tots[j])}`;
      b2+=last&&h>4?`<path class="v-seg" fill="${x.s.c}" d="M${cx-bw/2},${y2}v${-(h-4)}a4,4 0 0 1 4,-4h${bw-8}a4,4 0 0 1 4,4v${h-4}z" data-tip="${esc(tip)}"/>`:
        `<rect class="v-seg" fill="${x.s.c}" x="${cx-bw/2}" y="${y1}" width="${bw}" height="${h}" data-tip="${esc(tip)}"/>`;acc+=x.v});
    if(tots[j]>1e-6)b2+=`<text class="d-n" x="${cx}" y="${sy(tots[j])-5}" text-anchor="middle">${tots[j]>=10?tots[j].toFixed(0):tots[j].toFixed(1)}</text>`});
  const keys=ser.map(s=>`<span class="d-key"><i style="background:${s.c}"></i>${esc(cut(s.name,40))}</span>`).join('');
  // 3. table: groups, with their metrics
  const pct=v=>D.tot>0?(100*v/D.tot).toFixed(0)+'%':'–';
  const open=S.vopen||(S.vopen=new Set());
  const rows=D.gs.map((g,i)=>`<tr class="v-g${open.has(g.name)?' on':''}" data-vg="${esc(g.name)}" title="show or hide its metrics"><td><span class="v-tog">${open.has(g.name)?'▾':'▸'}</span><i class="v-sw" style="background:${i<5?VCOL[i]:VOTHER}"></i>${esc(g.name)}</td><td class="r">${g.ms.length}</td><td class="r">${g.procs.size}</td><td class="r">${fmtM(g.run)}</td><td class="r">${fmtM(g.tot)}</td>${D.unc?`<td class="r hint">${fmtM(g.lo)} – ${fmtM(g.hi)}</td>`:''}<td class="r">${fmtM(g.pv)}</td><td class="r">${pct(g.tot)}</td></tr>`+
    (open.has(g.name)?g.ms:[]).map(m=>`<tr class="v-m" data-sel="metric:${esc(m.k.id)}"><td>${pn(m.k.process)} · ${esc(m.k.name)}</td><td class="r"></td><td class="r"></td><td class="r">${fmtM(m.k.run)}</td><td class="r">${fmtM(m.tot)}</td>${D.unc?`<td class="r hint">${fmtM(m.lo)} – ${fmtM(m.hi)}</td>`:''}<td class="r">${fmtM(m.k.pv)}</td><td class="r">${pct(m.tot)}</td></tr>`).join('')).join('');
  const tot=`<tr class="d-tot"><td>Total</td><td class="r">${D.gs.reduce((a,g)=>a+g.ms.length,0)}</td><td class="r"></td><td class="r">${fmtM(D.run)}</td><td class="r">${fmtM(D.tot)}</td>${D.unc?'<td class="r hint" title="kinds are partly independent: the total range is narrower than the sum; see the NPV range in the headline">–</td>':''}<td class="r">${fmtM(D.pv)}</td><td class="r">100%</td></tr>`;
  const y1=ys[0],yN=ys[ys.length-1];
  box.innerHTML=`<div class="dlv val">`+
    head(`Value generated ${y1}–${yN}, by kind of metric`,`${D.gs.length} kinds · ${fmtM(D.tot)} in total${D.unc?' · whiskers = P90–P10':''} · right: yearly run rate at the horizon`)+
    `<svg width="${W}" height="${H1}" viewBox="0 0 ${W} ${H1}" role="img" aria-label="Value by kind of metric">${b1}</svg>`+
    head('Value per year',ser.length>5&&rest.length?'the five largest kinds, the others together':'')+`<div class="d-keys">${keys}</div>`+
    `<svg width="${W}" height="${H2}" viewBox="0 0 ${W} ${H2}" role="img" aria-label="Value per year by kind of metric">${b2}</svg>`+
    head('By kind of metric','click a kind to list its metrics, a metric for its detail')+
    `<table class="tt d-tbl v-tbl"><thead><tr><th>Kind of metric / process · metric</th><th class="r">Metrics</th><th class="r">Processes</th><th class="r">Run rate / yr</th><th class="r">Value to ${yN}</th>${D.unc?'<th class="r" title="P90–P10 of the value to the horizon; metrics of the same kind move together">P90–P10</th>':''}<th class="r">Discounted</th><th class="r">Share</th></tr></thead><tbody>${rows}${tot}</tbody></table></div>`;
  q('.rm-legend').innerHTML=`<span>Value per year as in the cash flow ($M, not discounted; discounted to January ${p.valuation_year}) for the processes in scope · metrics with the same metric_group (or the same name) are summed · run rate = yearly value at the horizon, at the adoption reached</span>`}

/* ---------- acceleration ---------- */
// cost of bringing the delivery of everything in scope forward, one quarter at a time
// (curve from R: acceleration_curve(); computed on demand, message "roadmap-accel")
function renderAccel(){
  const r=document.querySelector('.ac-root');if(!r)return;
  const box=r.querySelector('.ac-viz'),leg=r.querySelector('.ac-legend'),A=S.acc,W=Math.max(720,box.parentElement.clientWidth);
  if(!A){box.innerHTML='<p class="hint">Calculating the cost of each quarter of acceleration…</p>';leg.innerHTML='';return}
  if(A.plan==null||!A.steps.length){box.innerHTML='<p class="hint">No milestone in scope.</p>';leg.innerHTML='';return}
  const st=A.steps,lim=A.limit,K=lim?lim.k:st[st.length-1].k,n=K+1,L=56,Rm=24,H=320,T=26,B=46,cw=(W-L-Rm)/n;
  st.forEach((s,i)=>{s.dnpv=i?s.npv-st[i-1].npv:0});            // NPV gained by this quarter (net of its cost)
  const best=st.reduce((a,s)=>s.npv>a.npv+1e-9?s:a,st[0]);
  const cx=k=>L+cw*(K-k+.5),mx=Math.max(.1,...st.map(s=>Math.max(s.marginal,s.npv)))*1.18,mn=Math.min(0,...st.map(s=>s.npv));
  const nice=v=>{const p=Math.pow(10,Math.floor(Math.log10(v))),m=v/p;return(m<=1?1:m<=2?2:m<=5?5:10)*p};
  const step=nice((mx-mn)/4),top=Math.ceil(mx/step)*step,bot=mn<-1e-9?Math.floor(mn/step)*step:0,sy=v=>T+(top-v)/(top-bot)*(H-T-B);
  const dg=step<1?1:0;let o='';
  for(let v=bot;v<=top+1e-9;v+=step)o+=`<line class="${Math.abs(v)<1e-9?'ch-zero':'ch-grid'}" x1="${L}" x2="${W-Rm}" y1="${sy(v)}" y2="${sy(v)}"/><text class="c-axis" x="${L-8}" y="${sy(v)+3.5}" text-anchor="end">${fmtM(v,dg)}</text>`;
  const every=cw<46?2:1,short=cw<104;                     // many quarters: shorter labels, every other one
  for(let k=0;k<=K;k++){if(k%every&&k!==K)continue;const t=k===0?qlab(A.plan):qlab(st[k]?st[k].target:lim.target);
    const top=k===0?(short?'Plan':'Planned date'):short?'−'+k+' q':k+' qtr'+(k>1?'s':'')+' earlier';
    o+=`<text class="c-axis${k===0?' a-plan':''}" x="${cx(k)}" y="${H-B+18}" text-anchor="middle">${top}</text><text class="c-axis" x="${cx(k)}" y="${H-B+32}" text-anchor="middle">${short?t.replace(' ',''):t}</text>`}
  if(lim){const x0=L+cw*(K-lim.k),y0=T-14;
    o+=`<g data-tip="${esc(`<b>${lim.k} quarter${lim.k>1?'s':''} earlier (${qlab(lim.target)}): out of reach</b><br>best possible: ${qlab(lim.best)}, even at ×${A.r_max} resources<br>limited by: ${lim.blockers.map(esc).join(', ')}`)}">`+
      `<rect class="a-out" x="${x0+2}" y="${y0}" width="${cw-4}" height="${H-B-y0}"/><text class="a-out-t" x="${x0+cw/2}" y="${T+8}" text-anchor="middle">out of reach</text>`+
      `<text class="a-out-s" x="${x0+cw/2}" y="${T+22}" text-anchor="middle">best ${qlab(lim.best)}</text></g>`}
  o+=`<polyline class="a-line npv" points="${st.map(s=>cx(s.k)+','+sy(s.npv)).join(' ')}"/>`;
  st.forEach(s=>{if(s.k)o+=`<rect class="a-sq" x="${cx(s.k)-4}" y="${sy(s.npv)-4}" width="8" height="8"/>`});
  if(best.k>0)o+=`<circle class="a-best" cx="${cx(best.k)}" cy="${sy(best.npv)}" r="9"/><text class="a-lbl b halo" x="${cx(best.k)}" y="${sy(best.npv)-16}" text-anchor="middle">optimum +${fmtM(best.npv,1)}</text>`;
  o+=`<polyline class="a-line" points="${st.map(s=>cx(s.k)+','+sy(s.marginal)).join(' ')}"/>`;
  const tipOf=s=>s.k===0?`<b>Planned delivery: ${qlab(A.plan)}</b><br>${A.n} milestone${A.n>1?'s':''} in scope, plan resources`:
    `<b>${s.k} quarter${s.k>1?'s':''} earlier: all ${A.n} milestones by ${qlab(s.target)}</b><br>investment this quarter: ${fmtM(s.marginal,2)}<br>NPV gained this quarter: ${s.dnpv>=0?'+':''}${fmtM(s.dnpv,2)}<br>total additional investment: ${fmtM(s.extra,2)}<br>opex starting earlier: ${fmtM(s.opex,2)}<br>NPV change vs plan: ${s.npv>=0?'+':''}${fmtM(s.npv,2)}<br>${s.moved} enabler${s.moved===1?'':'s'} start earlier · ${s.sped} with more resources`;
  st.forEach(s=>{o+=`<g data-tip="${esc(tipOf(s))}"><rect x="${cx(s.k)-cw/2}" y="${T}" width="${cw}" height="${H-B-T}" fill="transparent"/><circle class="a-pt${s.k===0?' plan':''}" cx="${cx(s.k)}" cy="${sy(s.marginal)}" r="${s.k===K&&!lim?6:4.5}"/></g>`});
  const lbl=(s,anchor)=>`<text class="a-lbl halo" x="${cx(s.k)+(anchor==='start'?9:-9)}" y="${sy(s.marginal)-9}" text-anchor="${anchor}">${fmtM(s.marginal,s.marginal<10?1:0)}</text>`;
  const last=st[st.length-1];if(last.k>0)o+=lbl(last,'start');if(st.length>2)o+=lbl(st[1],'end');
  // reading guide, as on the slide: cheap first quarters, steep once blockers bind
  const cheap=st.filter(s=>s.k>0&&s.marginal<=.35*Math.max(...st.map(x=>x.marginal)));
  if(cheap.length&&cheap.length<st.length-1){const r=cheap[0];o+=`<text class="a-note" x="${W-Rm}" y="${T+4}" text-anchor="end">early quarters: low cost</text>`}
  const tr=st.map(s=>`<tr${s.k===0?' class="d-past"':''}><td>${s.k===0?'Plan':s.k+' earlier'}</td><td>${qlab(s.k===0?A.plan:s.target)}</td><td class="r">${s.k?fmtM(s.marginal,2):'–'}</td><td class="r">${s.k?fmtM(s.extra,2):'–'}</td><td class="r">${s.k?fmtM(s.opex,2):'–'}</td><td class="r${s.dnpv<0?' neg':''}">${s.k?(s.dnpv>=0?'+':'')+fmtM(s.dnpv,2):'–'}</td><td class="r${s.npv<0?' neg':''}">${s.k?(s.npv>=0?'+':'')+fmtM(s.npv,2):'–'}</td><td class="r">${s.k?s.moved:'–'}</td><td class="r">${s.k?s.sped:'–'}</td></tr>`).join('')+
    (lim?`<tr class="a-out-r"><td>${lim.k} earlier</td><td>${qlab(lim.target)}</td><td colspan="7">out of reach: best ${qlab(lim.best)} at ×${A.r_max} · limited by ${lim.blockers.map(esc).join(', ')}</td></tr>`:'');
  box.innerHTML=`<div class="dlv">`+
    `<div class="d-h"><span>Additional investment to accelerate one more quarter</span><span class="hint">all ${A.n} milestones in scope · planned delivery ${qlab(A.plan)} · resources up to ×${A.r_max}${best.k>0?` · best NPV: ${best.k} quarter${best.k>1?'s':''} earlier (${qlab(best.target)}), +${fmtM(best.npv,1)} vs plan`:' · accelerating does not raise the NPV'}</span></div>`+
    `<div class="d-keys"><span class="d-key"><i class="a-k"></i>additional investment for this quarter (capex + people)</span><span class="d-key"><i class="a-k npv"></i>NPV vs plan, cumulative (net of all costs, discounted): the highest point is the optimum</span></div>`+
    `<svg width="${W}" height="${H}" viewBox="0 0 ${W} ${H}" role="img" aria-label="Additional investment and NPV gained per quarter of acceleration">${o}</svg>`+
    (lim?'':`<p class="hint">Every step up to ${K} quarters earlier is reachable at ×${A.r_max}; the curve stops there.</p>`)+`<div class="d-h"><span>Quarter by quarter</span><span class="hint">enablers that start earlier / get more resources</span></div><table class="tt d-tbl a-tbl"><thead><tr><th>Delivery</th><th>By</th><th class="r">This quarter</th><th class="r">Total extra</th><th class="r">Opex earlier</th><th class="r">NPV this quarter</th><th class="r">NPV vs plan</th><th class="r" title="enablers that start earlier">Earlier</th><th class="r" title="enablers with more resources">Resourced</th></tr></thead><tbody>${tr}</tbody></table></div>`;
  leg.innerHTML='<span>For each quarter earlier, the cheapest way to have every milestone in scope ready by then: '+(A.free?'start enablers earlier first (free), then ':'enablers start earlier only when what they need finishes earlier (the plan\'s start dates reflect capacity); ')+'the least extra resources, up to the resource-multiplier maximum; shortening an enabler to a share c of its duration multiplies the cost of that part by c^(−1/scalability) (half the time: ×4 at 0.5); no enabler can be made more than '+Math.round(100*(A.cmax??0.25))+'% shorter than its plan, and extra people are partners at the partner premium who arrive '+(A.mob??0.25)+' years after the valuation date · investment = capex + people against the plan, before discounting · NPV vs plan = total NPV change against the plan, net of all costs, same horizon and discounting; the optimum (highest point) is circled; NPV this quarter in the table = the step from the quarter before · follows the scenario levers and maturity targets (all processes); the scenario\'s own acceleration setting is not applied</span>'}

function render(){
  if(!S.p||!root())return;const H=highlight();
  root().querySelectorAll('[data-view]').forEach(b=>b.setAttribute('aria-pressed',b.dataset.view===S.view));
  const r=root();r.classList.toggle('show-res',S.view==='resources');
  if(S.view==='resources'){if(window.jQuery)jQuery(r.querySelector('.rm-res')).trigger('shown');return}
  const vt=r.querySelector('.rm-vt');if(vt)vt.textContent={chrono:'Chronogram',chain:'Value chain',delivery:'Delivery',value:'Value'}[S.view]||'';
  ({chrono:renderChrono,chain:renderChain,delivery:renderDelivery,value:renderValue}[S.view]||renderChrono)(H)}

function setSel(sel){
  S.sel=sel;render();
  if(window.Shiny&&S.p)Shiny.setInputValue(S.p.ns+'selection',sel?sel.type+':'+sel.id:'',{priority:'event'})}

const gone=s=>(s.type==='milestone'&&!(MS[s.id]&&MS[s.id].show))||(s.type==='enabler'&&!(EN[s.id]&&EN[s.id].show))||(s.type==='metric'&&!MT[s.id]);
if(window.Shiny)Shiny.addCustomMessageHandler('roadmap-data',msg=>{
  S.p=typeof msg==='string'?JSON.parse(msg):msg;index(S.p);
  if(S.sel&&gone(S.sel))setSel(null);else render()});

document.addEventListener('click',ev=>{
  const r=root();if(!r||!r.contains(ev.target))return;
  const vg=ev.target.closest('[data-vg]');
  if(vg){const o=S.vopen||(S.vopen=new Set()),k=vg.dataset.vg;o.has(k)?o.delete(k):o.add(k);render();return}
  const t=ev.target.closest('[data-sel],[data-view],.rm-clear');
  if(!t){if(ev.target.closest('.rm-viz svg')&&S.sel)setSel(null);return}
  if(t.dataset.sel){const[type,id]=t.dataset.sel.split(':');setSel(S.sel&&S.sel.type===type&&S.sel.id===id?null:{type,id});return}
  if(t.dataset.view){S.view=t.dataset.view;render();
    if(window.Shiny&&S.p)Shiny.setInputValue(S.p.ns+'view',S.view);return}
  if(t.classList.contains('rm-clear'))setSel(null)});

if(window.Shiny)Shiny.addCustomMessageHandler('accel-data',msg=>{
  S.acc=typeof msg==='string'?JSON.parse(msg):msg;renderAccel()});

let tip;document.addEventListener('mousemove',ev=>{
  if(!tip){tip=document.createElement('div');tip.id='tip';tip.hidden=true;document.body.appendChild(tip)}
  const t=ev.target.closest&&ev.target.closest('[data-tip]');if(!t||!t.closest('.rm-root,.fr-root,.rs-root,.ac-root')){tip.hidden=true;return}
  tip.innerHTML=t.dataset.tip;tip.hidden=false;const w=tip.offsetWidth,h=tip.offsetHeight;
  tip.style.left=Math.min(ev.clientX+14,innerWidth-w-8)+'px';tip.style.top=Math.min(ev.clientY+14,innerHeight-h-8)+'px'});
let rz;window.addEventListener('resize',()=>{clearTimeout(rz);rz=setTimeout(()=>{render();renderAccel()},120)});
$(document).on('shown.bs.tab',()=>setTimeout(()=>{render();renderAccel()},0));
})();
