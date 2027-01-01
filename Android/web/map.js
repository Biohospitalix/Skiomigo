'use strict';
function mapPanel(){
 return `<canvas></canvas><div class="controls">${button('plus','+',icon('plus'))}${button('minus','−',icon('minus'))}${button('center','GPS',icon('gps'))}</div><div id="label"></div><div id="feature"></div><div class="credit">© OpenStreetMap contributors (ODbL) · OpenSkiData / OpenSkiMap.org<br>Skimap.org · Who’s On First · © Mapterhorn</div>`;
}
function makeMap(resort,track){
 const colors={novice:'#11a457',easy:'#0678ef',intermediate:'#ec3944',advanced:'#171b20',expert:'#171b20'};
 const data=resort?planOf(resort):{runs:[],lifts:[]};
 const state=!track&&explored?.id===resort?.id?explored?.states:null;
 const lines=data.lifts.map((l,i)=>({...l,lift:true,i})).concat(data.runs.map((l,i)=>({...l,lift:false,i})));
 // Gris à découvrir, pointillés pour un passage partiel, trait plein dès 80 %.
 const seen=l=>state?state.get((l.lift?'L':'R')+l.n.trim())??0:1;
 return outingMap($('canvas'),track,resort,fix,()=>Device.start(false),drawLayer,pick);
 function drawLayer({ctx,X,Y,w,h,zoom}){
  let labels=[];
  if(chosen&&!track){
   ctx.beginPath();
   for(let j=0;j<chosen.c.length;j+=2)ctx.lineTo(X(chosen.c[j+1]),Y(chosen.c[j]));
   ctx.setLineDash([]);ctx.strokeStyle='#003723';ctx.lineWidth=11;ctx.stroke();ctx.strokeStyle='#e6ff29';ctx.lineWidth=7;ctx.stroke();
  }
  for(const l of lines){
   let p=l.c;
   let out=true;
   for(let j=0;j<p.length&&out;j+=2){const x=X(p[j+1]),y=Y(p[j]);if(x>-60&&x<w+60&&y>-60&&y<h+60)out=false}
   if(out&&zoom>3)continue;
   ctx.beginPath();
   for(let j=0;j<p.length;j+=2)ctx.lineTo(X(p[j+1]),Y(p[j]));
   const part=seen(l);
   ctx.strokeStyle=part===0?'#b9c4cb':l.lift?(state?'#8e44c7':'#83939e'):colors[l.d]||'#e78121';
   ctx.lineWidth=l.lift?2:Math.min(4,1.7+zoom*.28);ctx.setLineDash(l.lift&&!state?[4,4]:state&&part<.8&&part>0?[7,6]:[]);ctx.stroke();
   if(!l.n || zoom<1.6 && lines.length>100)continue;
   let k=Math.floor(p.length/4)*2,x=X(p[k+1]),y=Y(p[k]);
   if(x<0||x>w||y<0||y>h||labels.some(q=>Math.abs(q[0]-x)<108&&Math.abs(q[1]-y)<28))continue;
   labels.push([x,y,(l.lift?'↑ ':'')+l.n,ctx.strokeStyle]);
  }
  ctx.setLineDash([]);ctx.font='bold 11px sans-serif';ctx.textAlign='center';
  for(let [x,y,n,col] of labels){
   ctx.strokeStyle='white';ctx.lineWidth=4;ctx.strokeText(n,x,y);ctx.fillStyle=col;ctx.fillText(n,x,y);
  }
 }
 function pick(x,y,X,Y){
  const near=l=>{
   const p=l.c;
   let best=Infinity;
   for(let j=2;j<p.length;j+=2){
    let ax=X(p[j-1])-x,ay=Y(p[j-2])-y,dx=X(p[j+1])-x-ax,dy=Y(p[j])-y-ay;
    let t=Math.max(0,Math.min(1,-(ax*dx+ay*dy)/(dx*dx+dy*dy||1)));
    best=Math.min(best,Math.hypot(ax+t*dx,ay+t*dy));
   }
   return best;
  };
  // Dix-huit points autour du doigt, entre 8 et 160 m sur le terrain.
  const metre=Math.abs(Y(45)-Y(45.001))/110.54,reach=Math.max(8*metre,Math.min(160*metre,18)),seen=new Set();
  // Aux croisements, un raccord sans nom ne doit pas masquer une remontée.
  const found=lines.map(l=>[l,near(l)]).filter(f=>f[1]<=reach).map(([l,d])=>[l,d+(l.n?0:Math.min(6*metre,reach*.25))]).sort((a,b)=>a[1]-b[1]).map(f=>f[0])
   .filter(l=>!l.n||!seen.has(l.lift+l.n)&&seen.add(l.lift+l.n));
  if(track){$('#label').textContent=found[0]?[found[0].n,featureKind(found[0])].filter(Boolean).join(' · '):'';return}
  showFeature(found[0]||null,found);
 }
}
// Piste ou remontée choisie sur le plan, et ses voisines.
let chosen=null,around=[];
const featureName=l=>l.lift?liftTitle(l):l.n||tr('Piste sans nom'),featureKind=l=>l.lift?liftType(l):tr(gradeName[grade(l.d)]);
function showFeature(l,near=[l]){
 chosen=l;around=near;
 map?.draw();
 const box=$('#feature');
 if(!l){box.innerHTML='';return}
 const state=explored?.id===resort?.id&&l.n?explored.states.get((l.lift?'L':'R')+l.n.trim()):undefined;
 box.innerHTML=`<div class="row"><span class="tag" style="background:${l.lift?'#003723':gradeColor[grade(l.d)]}">${icon(l.lift?'lift':'ski')}</span><div class="grow"><b>${esc(featureName(l))}</b><small>${esc(featureKind(l))} · ${l.lift?'':esc(tr('Tronçon'))+' '}${liftLength(l)} m${state===undefined?'':' · '+percent(state)}</small></div>${button('featureClose','Fermer','✕')}</div>
 <div class="row">${button('featureFrame','Recentrer',icon('gps'))}${near.length>1?`<select id="around" aria-label="${esc(tr('À proximité'))}">${near.map((o,i)=>`<option value="${i}" ${o===l?'selected':''}>${esc(featureName(o)+' · '+featureKind(o))}</option>`).join('')}</select>`:'<span class="grow"></span>'}${l.lift?button('featureOpen','Voir la fiche',undefined,'lime'):button('featureOpen','Jouer',icon('play')+esc(tr('Jouer')),'lime')}</div>`;
 if($('#around'))$('#around').oninput=e=>{showFeature(near[+e.target.value],near);frameFeature()};
}
function frameFeature(){
 const c=chosen.c,lat=c.filter((_,i)=>i%2===0),lon=c.filter((_,i)=>i%2);
 map.action({minLat:Math.min(...lat),maxLat:Math.max(...lat),minLon:Math.min(...lon),maxLon:Math.max(...lon)});
}
// Chercher une piste ou une remontée par son nom.
let planRows=[],planFilter=0;
function showPlan(){
 const plan=planOf(resort),names=new Set();
 planRows=plan.runs.map((l,i)=>({...l,lift:false,i})).concat(plan.lifts.map((l,i)=>({...l,lift:true,i})))
  .filter(l=>l.n&&(l.lift||!names.has(l.n+grade(l.d))&&names.add(l.n+grade(l.d)))).sort((a,b)=>a.n.localeCompare(b.n,undefined,{numeric:true,sensitivity:'base'}));
 sheet('Pistes et remontées',`<input type="search" id="find" placeholder="${esc(tr('Pistes et remontées'))}"><div class="segments">${['Tout','Pistes','Remontées'].map((n,i)=>button('plan-'+i,n,undefined,i===planFilter?'on':'')).join('')}</div><div id="list"></div>`);
 const input=$('#overlay #find');
 (input.oninput=()=>{
  const words=searchKey(input.value).split(' ').filter(Boolean);
  $('#overlay #list').innerHTML=planRows.map((l,i)=>(!planFilter||l.lift===(planFilter===2))&&words.every(w=>searchKey(featureName(l)+' '+featureKind(l)).includes(w))?button('feature'+i,featureName(l),`<i class="dot" style="background:${l.lift?'#003723':gradeColor[grade(l.d)]}"></i><span><b>${esc(featureName(l))}</b><small>${l.lift?'↑ ':''}${esc(featureKind(l))}</small></span>›`,'line'):'').join('')||nothing(input.value);
 })();
}
