'use strict';
// Exploration estimée, calculée sur le téléphone. Même méthode que Exploration.swift :
// échantillons de tracé tous les 12 m, trois positions distinctes au minimum par passage.
function trailGrid(r,plan){
 const lat=(r.minLat+r.maxLat)/2,lon=(r.minLon+r.maxLon)/2,scale=111320*Math.cos(lat*Math.PI/180);
 const cells=new Map(),trails=new Map();
 const add=(line,lift)=>{
  const key=(lift?'L':'R')+line.n.trim(),c=line.c;
  if(c.length<4)return;
  if(!trails.has(key))trails.set(key,{name:line.n.trim(),lift,count:0,lengths:{},hits:new Set()});
  const trail=trails.get(key);
  let next=6;
  for(let i=2;i<c.length-1;i+=2){
   const x=(c[i-1]-lon)*scale,y=(c[i-2]-lat)*110540,dx=(c[i+1]-c[i-1])*scale,dy=(c[i]-c[i-2])*110540,length=Math.hypot(dx,dy);
   const d=grade(line.d);trail.lengths[d]=(trail.lengths[d]||0)+length;
   while(next<length){
    const a=x+dx*next/length,b=y+dy*next/length,cell=Math.floor(a/24)*1e6+Math.floor(b/24);
    if(!cells.has(cell))cells.set(cell,[]);
    cells.get(cell).push([a,b,trail,trail.count++]);next+=12;
   }
   next-=length;
  }
 };
 plan.runs.forEach(l=>add(l,false));plan.lifts.forEach(l=>add(l,true));
 function nearest(x,y,lift){
  const cx=Math.floor(x/24),cy=Math.floor(y/24);
  let best=null,distance=Infinity,second=Infinity;
  for(let i=cx-1;i<=cx+1;i++)for(let j=cy-1;j<=cy+1;j++)for(const p of cells.get(i*1e6+j)||[]){
   if(p[2].lift!==lift)continue;
   const d=Math.hypot(x-p[0],y-p[1]);
   if(d<distance){if(best?.[2]!==p[2])second=distance;best=p;distance=d}
   else if(best?.[2]!==p[2])second=Math.min(second,d);
  }
  return distance<=20&&second-distance>=4?best:null;
 }
 function match(points,from,to,lift){
  let pending=new Set(),current=null;
  for(let i=from+1;i<=to;i++){
   const a=points[i-1],b=points[i],dt=(b[4]-a[4])/1000,dx=(b[1]-a[1])*scale,dy=(b[0]-a[0])*110540,length=Math.hypot(dx,dy);
   if(!(dt>0&&dt<=15&&length<=Math.min(150,dt*50+10))){pending.clear();continue}
   const steps=Math.max(1,Math.ceil(length/6));
   for(let j=0;j<steps;j++){
    const t=(j+.5)/steps,p=nearest((a[1]-lon)*scale+dx*t,(a[0]-lat)*110540+dy*t,lift);
    if(!p||!p[2].name)continue;
    if(current!==p[2]){pending.clear();current=p[2]}
    pending.add(p[3]);
    if(pending.size===3)for(const k of pending)p[2].hits.add(k);
    if(pending.size>3)p[2].hits.add(p[3]);
   }
  }
 }
 const result=()=>[...trails.values()].filter(t=>t.name&&t.count>=3).map(t=>({name:t.name,lift:t.lift,
  d:Object.entries(t.lengths).sort((a,b)=>b[1]-a[1])[0]?.[0]||'other',fraction:t.hits.size/t.count}))
  .sort((a,b)=>a.name.localeCompare(b.name,undefined,{numeric:true}));
 return {match,result};
}
const percent=v=>(v*100).toLocaleString(undefined,{maximumFractionDigits:1})+' %';
let period='all',scanning=0;
const periods=[['today','Aujourd’hui'],['season','Cette saison'],['all','Toutes les saisons']];
async function explore(){
 const r=resort,token=++scanning,now=Date.now();
 sheet(r.name,`<div class="segments">${periods.map(([k,n])=>button('period-'+k,n,undefined,k===period?'on':'')).join('')}</div><div id="explored">${tr('Analyse des sorties…')}</div>`);
 const grid=trailGrid(r,planOf(r));
 const ids=JSON.parse(Device.ids()).filter(id=>period==='all'||(period==='today'?day(id)===day(now):year(id)===year(now)));
 let unreadable=0;
 for(const id of ids){
  await new Promise(done=>setTimeout(done,0));
  if(token!==scanning||overlay.hidden)return;
  const s=JSON.parse(Device.track(id,true));
  if(!s?.points){unreadable++;continue}
  for(const [a,b,k] of s.segments)if(s.points.slice(a,b+1).some(p=>inside(r,p)))grid.match(s.points,a,b,k>0);
 }
 const trails=grid.result(),runs=trails.filter(t=>!t.lift),lifts=trails.filter(t=>t.lift),done=l=>l.filter(t=>t.fraction>=.8).length;
 const group=(list,title,color)=>list.length?`<details><summary><div class="row"><span>${esc(tr(title))}</span><b>${done(list)} / ${list.length}</b></div><progress style="accent-color:${color}" max="${list.length}" value="${done(list)}"></progress></summary>${list.map(t=>`<div class="line"><i class="dot" style="${t.fraction>=.8?'background:'+color:t.fraction>0?`background:linear-gradient(90deg,${color} 50%,#ccd5d0 50%)`:'background:#ccd5d0'}"></i><span>${esc(t.name)}</span><b>${percent(t.fraction)}</b></div>`).join('')}</details>`:'';
 $('#explored').innerHTML=(unreadable?`<p class="danger">${tr('Lecture impossible')}</p>`:'')+
  (runs.length?`<div class="row"><h2>${tr('Pistes')}</h2>${done(runs)} / ${runs.length}<b class="big">${percent(done(runs)/runs.length)}</b></div>`:`<p>${tr('Aucune piste nommée')}</p>`)+
  button('exploredMap','Carte',undefined,'primary')+
  Object.keys(gradeName).map(d=>group(runs.filter(t=>t.d===d),gradeName[d],gradeColor[d])).join('')+group(lifts,'Remontées','#8e44c7')+
  `<p><small>${tr('Gris : à découvrir. Pointillés : passage partiel. Trait plein dès 80 % du tracé. Estimation GPS par nom, hors tronçons anonymes.')}</small></p>`;
 explored={id:r.id,states:new Map(trails.map(t=>[(t.lift?'L':'R')+t.name,t.fraction]))};
}
let explored=null;
