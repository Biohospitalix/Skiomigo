'use strict';
// Pistes jouables. Même découpage que SkiCatalogue.swift, pour que records et Top 10 soient communs.
// Même arrondi que hypot d'Apple : le départ d'une piste entre dans l'identifiant du Top 10.
const hypot=(x,y)=>{
 x=Math.abs(x);y=Math.abs(y);
 const a=Math.max(x,y),c=Math.min(x,y),q=a*a,p=c*c,t=134217729*c,high=t-(t-c),low=c-high,sum=q+p;
 return Math.sqrt(sum+((p-(sum-q))+(((high*high-p)+2*high*low)+low*low)));
};
const geo=(a,b)=>{
 const r=Math.PI/180,x=Math.sin((b[0]-a[0])*r/2),y=Math.sin((b[1]-a[1])*r/2);
 return 12742000*Math.asin(Math.sqrt(Math.min(1,Math.max(0,x*x+Math.cos(a[0]*r)*Math.cos(b[0]*r)*y*y))));
};
const grades={novice:'novice',easy:'easy',intermediate:'intermediate',advanced:'advanced',expert:'advanced'};
const grade=d=>grades[d]||'other';
const gradeColor={novice:'#11a457',easy:'#0678ef',intermediate:'#ec3944',advanced:'#171b20',other:'#e78121'};
const gradeName={novice:'Verte',easy:'Bleue',intermediate:'Rouge',advanced:'Noire',other:'Hors classement'};
const least=(list,f)=>{let best=-1,value=Infinity;list.forEach((v,i)=>{const n=f(v);if(n<value){value=n;best=i}});return best};

// Un polygone représente une surface : garder l'axe médian entre point haut et point bas.
function courseAxis(ring){
 const p=ring.slice(0,-1),n=p.length;
 if(n<2)return [];
 const top=least(p,v=>-v[2]);let bottom=least(p,v=>v[2]);
 if(p[bottom][2]===p[top][2])bottom=least(p,v=>-geo(p[top],v));
 const edge=step=>{let i=top;const out=[p[i]];while(i!==bottom){i=(i+step+n)%n;out.push(p[i])}return out};
 const left=edge(1),right=edge(-1),count=Math.max(left.length,right.length)-1;
 if(count<1)return [];
 const at=(line,j)=>{
  const pos=j*(line.length-1)/count,i=Math.floor(pos),t=pos-i,a=line[i],b=line[Math.min(i+1,line.length-1)];
  return [0,1,2].map(k=>a[k]+t*(b[k]-a[k]));
 };
 return Array.from({length:count+1},(_,j)=>{const a=at(left,j),b=at(right,j);return [0,1,2].map(k=>(a[k]+b[k])/2)});
}
// Longueur à plat, comme SkiCourse. Nul si le tracé ne peut pas être joué.
function courseLength(points,named=true){
 const start=points[0],scale=111320*Math.cos(start[0]*Math.PI/180);
 let east=0,north=0,total=0;
 for(const p of points.slice(1)){
  const x=(p[1]-start[1])*scale,y=(p[0]-start[0])*110540,d=hypot(x-east,y-north);
  if(!named&&d>=220)return 0;
  if(d<(named?.1:3))continue;
  total+=d;east=x;north=y;
 }
 return total>=(named?.5:45)?total:0;
}
// Profils fins de ski-detail.bin : seules les altitudes sont stockées, en écarts d'un octet.
function detailIndex(text){
 const bytes=Uint8Array.from(atob(text),c=>c.charCodeAt(0)),view=new DataView(bytes.buffer),index=new Map();
 if(String.fromCharCode(...bytes.slice(0,4))!=='SD01')return {view,index};
 for(let i=4;i+12<=bytes.length;){
  const end=i+12+Math.max(0,view.getUint16(i+8,true)-1);
  if(end>bytes.length)break;
  index.set(view.getBigUint64(i,true),[i+8,end]);i=end;
 }
 return {view,index};
}
// Empreinte du tracé source. S'il change, le profil fin est ignoré.
const signature=c=>c.reduce((key,v)=>BigInt.asUintN(64,(key^BigInt.asUintN(64,BigInt(Math.sign(v)*Math.round(Math.abs(v*100000)))))*1099511628211n),14695981039346656037n);
function fineProfile({view,index},c){
 const range=index.get(signature(c));
 if(!range)return null;
 return measured(view,range,c);
}
function measured(view,range,c){
 let [next,end]=range,z=view.getUint16(next+2,true);
 const count=view.getUint16(next,true),points=[[c[0],c[1],z/10]];
 next+=4;
 for(let k=0;k<c.length-3;k+=2){
  const x=c[k],y=c[k+1],a=c[k+2],b=c[k+3],n=Math.ceil(hypot((x-a)*110540,(y-b)*111320*Math.cos(x*Math.PI/180))/5);
  for(let i=1;i<=n;i++){
   if(next>=end)return null;
   z+=view.getInt8(next++);
   const t=i/n;
   points.push([x+(a-x)*t,y+(b-y)*t,z/10]);
  }
 }
 return next===end&&points.length===count?points:null;
}
// Itinéraires jamais damés. Le plan ne signale que le « freeride ».
const deep=(name,raw,p)=>raw==='freeride'||(name==='Perrons Haut'||name==='Perrons Bas')&&p[0]>=45.2&&p[0]<=45.23&&p[1]>=6.17&&p[1]<=6.23;
// Un crochet final de quelques mètres ferait finir la course contre un filet. Terminer juste avant.
function unhooked(points){
 if(points.length<=3)return points;
 const last=points[points.length-1],bearing=(a,b)=>Math.atan2((b[1]-a[1])*Math.cos(a[0]*Math.PI/180)*111320,(b[0]-a[0])*110540);
 for(let tail=0,j=points.length-2;j>1;j--){
  tail+=geo(points[j],points[j+1]);
  if(!(tail<=70))break;
  let i=j-1,back=geo(points[j],points[i]);
  while(i>0&&back<30){back+=geo(points[i],points[i-1]);i--}
  const turn=bearing(points[j],last)-bearing(points[i],points[j]);
  if(Math.abs(Math.atan2(Math.sin(turn),Math.cos(turn)))>1.05)return points.slice(0,j+1);
 }
 return points;
}
// Partir là où la pente s'installe, sans pousser sur les bâtons.
function launched(points){
 if(points.length<=2)return points;
 const marks=[0];
 for(let i=1;i<points.length;i++)marks.push(marks[i-1]+geo(points[i-1],points[i]));
 const total=marks[marks.length-1];
 if(!(total>400))return points;
 const at=d=>{
  let low=0,high=marks.length-1;
  while(high-low>1){const m=(low+high)>>1;if(marks[m]<=d)low=m;else high=m}
  const t=Math.max(0,Math.min(1,(d-marks[low])/Math.max(.01,marks[high]-marks[low]))),a=points[low],b=points[high];
  return [high,[0,1,2].map(k=>a[k]+t*(b[k]-a[k]))];
 };
 const ease=Math.min(1,Math.max(0,points[0][2]-points[points.length-1][2])/total*.8/.12);
 for(let d=0;d<=Math.min(total/2,total-300);d+=10){
  const here=at(d)[1][2];
  if(!((here-at(d+60)[1][2])/60>=.12*ease&&(here-at(d+240)[1][2])/240>=.1*ease))continue;
  if(!d)return points;
  const [next,start]=at(d);
  let i=next;
  while(i<points.length&&geo(start,points[i])<.5)i++;
  return [start,...points.slice(i)];
 }
 return points;
}
// Altitude le long du tracé, à plat, comme SkiCourse.point(at:).
function courseProfile(points){
 const start=points[0],scale=111320*Math.cos(start[0]*Math.PI/180),marks=[0],heights=[start[2]];
 let east=0,north=0,total=0;
 for(const p of points.slice(1)){
  const x=(p[1]-start[1])*scale,y=(p[0]-start[0])*110540,d=hypot(x-east,y-north);
  if(d<.1)continue;
  total+=d;east=x;north=y;marks.push(total);heights.push(p[2]);
 }
 return d=>{
  d=Math.min(total,Math.max(0,d));
  let low=0,high=marks.length-1;
  while(low<high){const m=(low+high+1)>>1;if(marks[m]<=d)low=m;else high=m-1}
  return low+1<marks.length?heights[low]+(heights[low+1]-heights[low])*(d-marks[low])/(marks[low+1]-marks[low]):heights[low];
 };
}
const iconic=new Set(['sarenne','face de bellevarde','aiguille rouge','grand couloir','eclipse','combe de caron','roc de fer','kandahar superieur la cassure','chavanette (le mur suisse), schweizer wand','emile allais','luc alphand','tunnel','plan corbe']);
const circuits=['sellaronda','runde','the challenge','giro delle','grande guerra','skitour','ski tour','ski safari'];
const courseKey=name=>{const plain=norm(name).replaceAll('’',"'");for(const a of ['les ','le ','la ',"l'"])if(plain.startsWith(a))return plain.slice(a.length);return plain};
const appeal=e=>e.drop*Math.min(1.6,e.drop/Math.max(1,e.length)/.2)*(e.detailed?1.3:1);
// Une piste vaut la descente si elle plonge sans replat ni remontée et dure plus de 45 s.
function worthy(e,lasting){
 if(!e.named||circuits.some(c=>courseKey(e.name).includes(c))||e.length<450||e.drop<120||e.drop/e.length<(e.detailed?.18:.2))return false;
 const at=courseProfile(e.points);
 if(at(0)-at(240)<240*.09)return false;
 for(let i=0,run=0;i<Math.trunc(e.length/40);i++){
  const d=i*40,slope=(at(d)-at(d+40))/40;
  run=slope<.08?run+40:0;
  if(e.detailed){if(slope<-.02||run>120)return false;continue}
  const inside=d>=120&&d+40<=e.length-120;
  if(inside&&(run>40||slope<.02)||run>120)return false;
 }
 // Au-delà, même à 30 m/s la descente dure plus de 37,5 s.
 return e.length>1126||lasting(e);
}
// Les pistes qui valent le plus une course, mythiques d'abord, la meilleure en premier.
function mainCourses(all,lasting){
 const names=new Set(all.filter(e=>e.named).map(e=>courseKey(e.name))).size,most=names>=110?Math.min(32,Math.floor(names/5)):names>=45?6:names>=20?3:2;
 const taken=new Set(),result=[],better=(a,b)=>appeal(b)-appeal(a)||a.id-b.id;
 const legends=all.filter(e=>{const k=courseKey(e.name);return iconic.has(k)&&(k!=='tunnel'||e.d==='advanced')&&e.length>=600&&e.drop>=150}).sort((a,b)=>b.length-a.length);
 for(const e of legends){const k=courseKey(e.name);if(result.length<most&&!taken.has(k)){taken.add(k);result.push(e)}}
 for(const e of [...all].sort(better)){
  if(result.length>=most)break;
  const k=courseKey(e.name);
  if(!taken.has(k)&&worthy(e,lasting)){taken.add(k);result.push(e)}
 }
 return result.sort(better);
}
// `others` donne le profil fin d'une piste nommée que le jeu ne propose pas, sans effet sur la sélection.
function courseEntries(plan,heights,details,others=()=>null){
 const profiled=!!plan.runs[0]?.z,pieces=[],junctions=[];
 plan.runs.forEach((run,i)=>{
  const c=run.c,count=c.length>>1;
  if(count<2)return;
  const z=heights.length===plan.runs.length&&heights[i].length===count?heights[i]:run.z?.length===count?run.z:[];
  let points=Array.from({length:count},(_,j)=>[c[2*j],c[2*j+1],z.length?(z[j]??0)/10:0]);
  const estimated=!z.length||z.includes(null);
  if(estimated){
   const known=z.map((v,j)=>v===null?-1:j).filter(j=>j>=0);
   points.forEach((p,j)=>{if(!z.length||z[j]===null){const k=least(known,v=>Math.abs(v-j));if(k>=0)p[2]=points[known[k]][2]}});
  }
  // Mesures fines, seulement si le tracé source est inchangé.
  const fine=fineProfile(details,c);
  if(fine)points=fine;
  // Une surface fermée garde son contour : son axe en est déduit.
  else if(c[0]!==c[c.length-2]||c[1]!==c[c.length-1])points=others(c)||points;
  const closed=geo(points[0],points[points.length-1])<.5;
  if(closed&&count===2){junctions.push(i);return}
  if(closed)points=courseAxis(points);
  if(points.length<2)return;
  if(points[0][2]<points[points.length-1][2])points.reverse();
  const name=run.n.trim();
  pieces.push({ids:[i],name,d:grade(run.d),points,estimated:estimated||closed,detailed:!!fine,powder:deep(name,run.d,points[0])});
 });
 for(const i of junctions){
  const item=plan.runs[i],names=item.n.split(', ');
  pieces.find(p=>names.includes(p.name)&&p.points.some(q=>Math.abs(q[0]-item.c[0])<1e-7&&Math.abs(q[1]-item.c[1])<1e-7))?.ids.push(i);
 }
 // Réunir les tronçons contigus dans le sens de la descente.
 const groups=new Map(),result=[];
 for(const p of pieces){if(!groups.has(p.name))groups.set(p.name,[]);groups.get(p.name).push(p)}
 for(const [name,group] of groups){
  const pending=group.sort((a,b)=>a.points[0][2]-b.points[0][2]);
  while(pending.length){
   const piece=pending.pop();
   while(name){
    const end=piece.points[piece.points.length-1];
    const j=least(pending,q=>{const d=geo(end,q.points[0]);return q.points[0][2]<=end[2]+6&&d<=16?d:Infinity});
    if(j<0)break;
    const [next]=pending.splice(j,1);
    piece.ids.push(...next.ids);piece.points=piece.points.concat(next.points);piece.estimated||=next.estimated;
   }
   piece.points=launched(unhooked(piece.points));
   const length=courseLength(piece.points);
   if(!length)continue;
   const id=piece.ids[0];
   result.push({id,name:name||tr('Tronçon %lld').replace('%lld',id+1),named:!!name,d:piece.d,length,profiled,
    drop:Math.max(0,piece.points[0][2]-piece.points[piece.points.length-1][2]),points:piece.points,estimated:piece.estimated,detailed:piece.detailed,powder:piece.powder,sections:piece.ids});
  }
 }
 return result.sort((a,b)=>b.named-a.named||a.name.localeCompare(b.name,undefined,{numeric:true,sensitivity:'base'})||b.length-a.length);
}
const featured=[['a6e33a705cdc20bf','Tignes · Val d’Isère'],['91c44085267ba327','La Plagne · Les Arcs (Paradiski)'],['68b126bc3175516c','Les Trois Vallées'],['f5fcc0e543cfb0e4','Le Grand Domaine · Valmorel · Saint-François-Longchamp'],['775634f8f5f5b072','Les Sybelles']];
// Lu à la demande : ski-profiles.bin est trop gros pour passer entier dans la page.
function otherProfile(c){
 const text=Device.profile(signature(c).toString());
 if(!text)return null;
 const bytes=Uint8Array.from(atob(text),v=>v.charCodeAt(0));
 return measured(new DataView(bytes.buffer),[0,bytes.length],c);
}
let reliefs,details,entries=[],entriesOf='';
function coursesOf(r){
 if(entriesOf===r.id)return entries;
 const plan=planOf(r);
 if(r.offset===undefined)reliefs??=asset('ski-relief');
 details??=detailIndex(Device.details());
 entries=courseEntries(plan,r.offset===undefined?reliefs[r.id]||[]:[],details,otherProfile);
 entriesOf=r.id;
 return entries;
}
// Remontées de la station, avec leur fiche, pour les dessiner autour de la piste.
function courseLifts(r){
 if(!r)return [];
 facts??=asset('lift-facts');
 return planOf(r).lifts.map(l=>({n:l.n,t:l.t||'',c:l.c,f:facts[liftKey(l)],m:liftLength(l)}));
}
// Autres pistes à moins de 6 km, pour la mini-carte.
function courseAround(r,at){
 if(!r)return [];
 const wide=.055/Math.cos(at[0]*Math.PI/180);
 return planOf(r).runs.filter(l=>l.c.some((v,i)=>!(i&1)&&Math.abs(v-at[0])<.055&&Math.abs(l.c[i+1]-at[1])<wide)).map(l=>({d:grade(l.d),c:l.c}));
}
function playCourse(r,entry){
 Device.play(JSON.stringify({lang,runs:[{name:entry.name,difficulty:entry.d,profiled:entry.profiled,powder:entry.powder,named:true,points:entry.points}],lifts:courseLifts(r),around:courseAround(r,entry.points[entry.points.length>>1])}));
}
// Mode dameuse : toutes les pistes du domaine, et l'état de la neige au début du travail.
const groomScenes=[['powder','Après la chute de neige','55 cm de neige fraîche sur tout le domaine.','❄'],['bumps','Fin de journée','Les skieurs ont creusé des bosses partout.','☀']];
function groomResort(r,scene){
 Device.play(JSON.stringify({lang,groom:{scene,id:r.id,name:r.name},runs:planOf(r).runs.map(l=>({n:l.n,d:l.d,c:l.c})),lifts:courseLifts(r)}));
}
// Ses propres descentes. Sans nom, donc jamais proposées au Top 10.
function playTracks(tracks){
 const runs=[];
 for(const t of tracks)for(const [a,b,k] of t.segments){
  const points=t.points.slice(a,b+1).map(p=>p.slice(0,3));
  if(k<0&&points.length>1&&courseLength(points,false))runs.push({name:runNear(t.points[(a+b)>>1])?.n||'',difficulty:grade(runNear(t.points[(a+b)>>1])?.d),profiled:false,named:false,points});
 }
 if(!runs.length){sheet('Jouer','<p>'+esc(tr('Tracé GPS insuffisant'))+'</p>');return}
 const start=runs[0].points[0],r=locate(start);
 Device.play(JSON.stringify({lang,runs,lifts:courseLifts(r),around:courseAround(r,start)}));
}
// Descentes enregistrées, rejouées dans le décor du jeu. La trace GPS donne la vitesse et la trajectoire.
const descents=tracks=>tracks.flatMap(t=>t.segments.filter(([,,k])=>k<0).map(([a,b])=>({points:t.points.slice(a,b+1)}))).filter(d=>d.points.length>1);
const fastest=d=>Math.max(...d.points.map(p=>p[3]));
const vertical=d=>Math.max(0,d.points[0][2]-d.points[d.points.length-1][2]);
// Piste la plus souvent proche de la trace.
function descentRun(d){
 const votes=new Map(),step=Math.max(1,Math.floor(d.points.length/15));
 for(let i=0;i<d.points.length;i+=step){const run=runNear(d.points[i]);if(run)votes.set(run.n,{run,count:(votes.get(run.n)?.count||0)+1})}
 return [...votes.values()].sort((a,b)=>b.count-a.count)[0]?.run;
}
function reliveOrder(list,film){
 const middle=list[0].points[list[0].points.length>>1],r=locate(middle);
 return JSON.stringify({lang,relive:{name:r?.name||'Skiomigo',film,clips:list},runs:r?planOf(r).runs.map(l=>({n:l.n,d:l.d,c:l.c})):[],lifts:courseLifts(r),around:courseAround(r,middle)});
}
let revived=[];
async function relivePicker(tracks){
 revived=descents(tracks);
 const list=revived;
 sheet('Revivre une descente',(list.map((d,i)=>button('relive'+i,'Revivre une descente',`<span><b id="run${i}">${esc(format('Descente %lld',i+1))}</b><small>${new Date(d.points[0][4]).toLocaleTimeString([],{hour:'2-digit',minute:'2-digit'})} · ↓ ${round(vertical(d))} m · ${speed(fastest(d))}</small></span>${icon('play')}`,'line')).join('')||`<p>${esc(tr('Aucune descente'))}</p>`)+`<small>${esc(tr('Votre vitesse et votre trajectoire viennent du GPS. Le décor est celui du jeu.'))}</small>`);
 // Chercher la piste de chaque descente sans bloquer la liste.
 for(let i=0;i<list.length;i++){
  await new Promise(resolve=>setTimeout(resolve,0));
  if(revived!==list||overlay.hidden)return;
  const run=descentRun(list[i]),name=$('#run'+i);
  if(run&&name)name.innerHTML=`<i class="dot" style="display:inline-block;background:${gradeColor[grade(run.d)]}"></i> ${esc(run.n)}`;
 }
}
// Affiche du jeu : la scène de départ à droite, le texte à gauche.
const banner=(key,name,switching)=>button(key,name,`<b>${esc(name)}</b><span class="go">${icon('play')}${esc(tr(switching?'Changer de station':'Jouer en 3D'))}</span>`,'banner');
const legalRelief='© IGN · BD TOPO® · RGE ALTI® · Masque forêt 2021–2023 · Licence Ouverte 2.0<br>Relief / Terrain : © Mapterhorn · © BEV · © swisstopo · © Kartverket · © Lantmäteriet · © National Land Survey of Finland · © ČÚZK · © ÚGKK SR · © ARSO · GUGiK · geoportal.gov.ro · © Instituto Geográfico Nacional de España · © Bayerische Vermessungsverwaltung · GeoSN, LGL (dl-de/by-2-0) · Autonome Provinz Bozen – Südtirol · Provincia autonoma di Trento · Regione Autonoma Valle d’Aosta · Regione Lombardia · Regione Piemonte (CC BY 4.0)<br>Forêts / Forests : © ESA WorldCover project 2021 / Contains modified Copernicus Sentinel data (2021) processed by ESA WorldCover consortium (CC BY 4.0)<br>Bâtiments / Buildings : © OpenStreetMap contributors, Overture Maps Foundation (ODbL) · Microsoft Global ML Building Footprints · Esri Community Maps contributors · Google Open Buildings<br>';
// Piste touchée sur le plan (son numéro) et niveau choisi.
let picked=-1,level='',chosenMain=[],mainOf='';
const lasting=e=>Device.lasting(e.d,e.profiled,e.powder,e.points.flat().join(','));
function showGames(){
 if(!game){
  const top=byId(localStorage.station)||byId('775634f8f5f5b072');
  main.innerHTML=`<h1>${tr('Jouer')}</h1><input type="search" id="find" placeholder="${esc(tr('Station, région ou pays'))}"><div id="top">${banner('area'+top.id,top.name)}</div><div id="list"></div>`;
  browse('area',false,null);
  return;
 }
 main.innerHTML=`<div class="row">${button('areas','Stations',icon('back'))}<h2 class="grow">${esc(tr('Choisir une piste'))}</h2></div><div id="top">${banner('areas',game.name,true)}</div><div id="list">…</div>`;
 const token=version,tapped=picked;
 picked=-1;
 setTimeout(()=>{
  if(token!==version)return;
  const all=coursesOf(game);
  if(mainOf!==game.id){chosenMain=mainCourses(all,lasting);mainOf=game.id}
  const own=tapped<0?null:all.find(e=>e.sections.includes(tapped)),number=new Map(all.map((e,i)=>[e,i]));
  $('#list').innerHTML=`<input type="search" id="find" placeholder="${esc(tr('Rechercher une piste'))}"><div id="rows"></div><p class="legal">${legalRelief}${esc(attribution)}<br>Mapzen Terrain Tiles · SRTM / NASA · Produced using Copernicus data and information funded by the European Union - EU-DEM layers.</p>`;
  const row=e=>button('course'+number.get(e),e.name,`<i class="dot" style="background:${gradeColor[e.d]}"></i><span><b>${esc(e.name)}</b><small>${round(e.length)} m · ↓ ${round(e.drop)} m</small>${e.powder?`<small class="powder">❄ ${esc(tr('Poudreuse'))}</small>`:''}${e.estimated?`<small>${esc(tr('Relief estimé'))}</small>`:''}</span><em>▶</em>`,'line');
  const input=$('#find');
  (redraw=input.oninput=()=>{
   const words=searchKey(input.value).split(' ').filter(Boolean),pool=words.length?all.filter(e=>e.named):chosenMain;
   const shown=pool.filter(e=>(!level||e.d===level)&&words.every(w=>searchKey(e.name).includes(w)));
   const first=!words.length&&!level?own:null,rows=shown.filter(e=>e!==first);
   $('#top').hidden=!!input.value;
   const grades=Object.keys(gradeName).filter(d=>d===level||pool.some(e=>e.d===d));
   const groom=words.length||level?'':`<div class="row head"><b>${tr('Conduire la dameuse')}</b></div><div class="card">${groomScenes.map(s=>button('groom'+s[0],s[1],`<i class="mark">${s[3]}</i><span><b>${esc(tr(s[1]))}</b><small>${esc(tr(s[2]))}</small></span><em>▶</em>`,'line')).join('')}</div>`;
   $('#rows').innerHTML=groom+`<div class="strip">${button('level-','Tout',undefined,level?'':'on')}${grades.map(d=>button('level-'+d,gradeName[d],`<i class="dot" style="background:${gradeColor[d]}"></i>${esc(tr(gradeName[d]))}`,d===level?'on':'')).join('')}</div>`+
    (first?`<small>${tr('Carte')}</small><div class="card">${row(first)}</div>`:tapped>=0&&!words.length&&!level?`<p class="muted">${tr('Cette piste ne peut pas être jouée.')}</p>`:'')+
    `<div class="row head"><b>${tr(words.length?'Pistes':'Sélection')}</b>${rows.length}</div><div class="card">${rows.map(row).join('')||(shown.length?'':words.length||level?nothing(input.value):`<p class="muted">${tr('Pas de piste assez longue et pentue pour une course ici.')}</p>`)}</div>`;
  })();
 },30);
}
let redraw=()=>{};
