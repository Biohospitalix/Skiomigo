'use strict';
const $=q=>document.querySelector(q), main=$('main'),nav=$('nav'),overlay=$('#overlay');
const lang=navigator.language.slice(0,2);
document.documentElement.lang=lang;
const tr=s=>languages[lang]?.[s]||s;
// Textes à trous du catalogue iPhone : %@, %lld, %1$@, %2$lld.
const format=(s,...values)=>{let n=0;return tr(s).replace(/%(?:(\d)\$)?(?:@|lld)/g,(_,i)=>values[i?i-1:n++])};
// BEGIN alpsmigo/core/android/html.js
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
// END alpsmigo/core/android/html.js
const asset=name=>JSON.parse(Device.asset(name+'.json'));
const europe=asset('europe-index'),cams=asset('webcams');
const resorts=asset('resorts-index').resorts.concat(europe).sort((a,b)=>a.name.localeCompare(b.name,undefined,{sensitivity:'base'}));
const attribution='Data from OpenSkiData / OpenSkiMap.org, © OpenStreetMap contributors (ODbL), Skimap.org, Who’s On First, © Mapterhorn';
const norm=s=>s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g,'');
// Les mêmes règles de recherche que sur iPhone : « St », « Ste » et « Trois » trouvent leur forme écrite.
const searchKey=s=>norm(s).split(/[^\p{L}\p{N}]+/u).filter(Boolean).map(w=>({st:'saint',ste:'sainte',trois:'3'})[w]||w).join(' ');
const regions=new Intl.DisplayNames([navigator.language,'fr'],{type:'region'});
const country=r=>regions.of(r.country||'FR'),place=r=>[country(r),r.region].filter(Boolean).join(' · ');
const englishRegions=new Intl.DisplayNames(['en'],{type:'region'});
const nothing=q=>`<p class="muted">${esc(q?tr('Aucun résultat')+' : '+q:tr('Aucun résultat'))}</p>${button('clear','Effacer la sélection')}`;
// Stations, filtre par pays et classement, communs à Plans et à Jouer.
let nation='',directory;
function browse(action,cabins,position){
 const names={...Object.fromEntries(featured),'775634f8f5f5b072':"Les Sybelles Saint Sorlin d'Arves Le Corbier La Toussuire",'68b126bc3175516c':'Les Trois Vallées Méribel Courchevel Val Thorens Les Menuires'};
 directory??=resorts.map(r=>({r,name:searchKey(r.name),text:searchKey([r.name,r.region,country(r),englishRegions.of(r.country||'FR'),r.country||'FR',names[r.id]].filter(Boolean).join(' '))}));
 const code=r=>r.country||'FR',totals={};
 for(const r of resorts)totals[code(r)]=(totals[code(r)]||0)+1;
 const codes=Object.keys(totals).sort((a,b)=>regions.of(a).localeCompare(regions.of(b)));
 const far=r=>geo(position,[(r.minLat+r.maxLat)/2,(r.minLon+r.maxLon)/2]),star=r=>r.id===localStorage.favorite;
 const input=$('#find');
 (redraw=input.oninput=()=>{
  const q=searchKey(input.value),words=q.split(' ').filter(Boolean);
  const rank=({r,name})=>{
   if(q)return name===q?0:name.startsWith(q)?1:words.every(w=>name.includes(w))?2:3;
   const i=position?-1:featured.findIndex(([id])=>id===r.id);
   return star(r)?-1:i<0?99:i;
  };
  const found=directory.filter(d=>(!nation||code(d.r)===nation)&&words.every(w=>d.text.includes(w))).map(d=>[d,rank(d),position?far(d.r):-d.r.runCount])
   .sort((a,b)=>a[1]-b[1]||a[2]-b[2]||(a[0].name<b[0].name?-1:1)).map(v=>v[0].r);
  $('#top').hidden=!!(input.value||nation);
  $('#list').innerHTML=`<div class="strip"><select id="nation" aria-label="${esc(tr('Pays'))}"><option value="">${esc(tr(nation?'Tous les pays':'Pays'))}</option>${codes.map(c=>`<option value="${c}" ${c===nation?'selected':''}>${esc(regions.of(c))} · ${totals[c]}</option>`).join('')}</select>${nation?button('nation-','Tout','✕ '+esc(tr('Tout'))):''}${['FR','CH','IT','AT','DE','ES','NO'].filter(c=>c!==nation&&totals[c]).map(c=>button('nation-'+c,regions.of(c))).join('')}</div>
  <div class="row head"><b>${tr('Stations')}</b>${found.length}</div><div class="card">${found.slice(0,q||nation?200:80).map(r=>`<div class="row station">${button(action+r.id,r.name,`<span>${star(r)?'★ ':''}<b>${esc(r.name)}</b><small>${esc(place(r))}</small></span>${cabins&&r.liftCount?'':'›'}`,'line')}${cabins&&r.liftCount?button('cabins'+r.id,'Remontées mécaniques',icon('lift')+`<small>${r.liftCount}</small>`):''}</div>`).join('')||nothing(input.value)}</div><p class="legal">${esc(attribution)}</p>`;
  $('#nation').oninput=e=>{nation=e.target.value;redraw()};
 })();
}
// Les domaines européens sont compressés dans un seul fichier. En garder quelques-uns décodés.
const plans=new Map();
function planOf(r){
 if(!plans.has(r.id)){
  if(plans.size>=8)plans.delete(plans.keys().next().value);
  plans.set(r.id,r.offset===undefined?asset('resort-'+r.id):JSON.parse(Device.plan(r.offset,r.size,r.rawSize)));
 }
 return plans.get(r.id);
}
function lineDistance(c,lat,lon){
 const scale=Math.cos(lat*Math.PI/180)*111320;let best=Infinity;
 for(let i=0;i<c.length-3;i+=2){
  const ax=(c[i+1]-lon)*scale,ay=(c[i]-lat)*110540,dx=(c[i+3]-lon)*scale-ax,dy=(c[i+2]-lat)*110540-ay,norme=dx*dx+dy*dy;
  const t=norme>0?Math.max(0,Math.min(1,-(ax*dx+ay*dy)/norme)):0;
  best=Math.min(best,Math.hypot(ax+t*dx,ay+t*dy));
 }
 return best;
}
function runNear(p){
 const r=locate(p);if(!r)return null;
 let best=35,found=null;
 for(const l of planOf(r).runs)if(l.n){const d=lineDistance(l.c,p[0],p[1]);if(d<best){best=d;found=l}}
 return found;
}
const paths={
 ski:'M5 5l8 3 2 5 5 1M9 7l-4 5 6 3-3 5M2 16l15 6q4 1 5-2M3 3l14 17M15 4a1.6 1.6 0 1 0 .1 0',
 sign:'M12 2v20M3 5h15l3 3-3 3H3zM21 14H6l-3 3 3 3h15z',
 book:'M6 3h13v18H6q-3-2 0-4h13M4 19V5q0-2 2-2M8 7h7',
 people:'M9 8a3 3 0 1 0 6 0 3 3 0 1 0-6 0M6 20v-2a6 6 0 0 1 12 0v2zM5 7a2 2 0 1 0 0 4M19 7a2 2 0 1 1 0 4M2 19v-2q0-3 3-3M22 19v-2q0-3-3-3',
 gps:'M3 11l18-8-8 18-2-8z',plus:'M4 12h16M12 4v16',minus:'M4 12h16',
 cam:'M3 9a9 7 0 1 0 18 0 9 7 0 1 0-18 0M9 9a3 3 0 1 0 6 0 3 3 0 1 0-6 0M12 16v5M6 21h12',
 play:'M7 7h10a5 5 0 0 1 5 6l-1 4a2.6 2.6 0 0 1-4.6 1L15 16H9l-1.4 2A2.6 2.6 0 0 1 3 17l-1-4a5 5 0 0 1 5-6zM7 10v4M5 12h4M16 11h.1M18 13h.1',
 lift:'M2 5l20-3M12 3.5v5M5 8.5h14v10q0 2-2 2H7q-2 0-2-2zM5 14h14M12 8.5V14',
 flag:'M5 22V3h14l-3 4.5 3 4.5H5',
 find:'M4 10.5a6.5 6.5 0 1 0 13 0 6.5 6.5 0 1 0-13 0M15.5 15.5L21 21',down:'M5 5l13 13M18 8v10H8',road:'M6 21a2.5 2.5 0 1 0 .1 0M18 3a2.5 2.5 0 1 0 .1 0M8 19c9-1 0-12 8-13',
 back:'M15 4l-8 8 8 8',settings:'M4 6h16M4 12h16M4 18h16M8 4v4M16 10v4M10 16v4'
};
const icon=k=>`<svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="${paths[k]}"/></svg>`;
const brand='<div class="brand"><img alt="" src="mark.png">Skiomigo</div>';
const button=(key,title,html=esc(tr(title)),cls='')=>`<button data-key="${esc(key)}" aria-label="${esc(tr(title))}" class="${cls}">${html}</button>`;
const line=(key,title,end='›')=>button(key,title,`<span>${esc(tr(title))}</span>${esc(end)}`,'line');
const flag=k=>localStorage[k]==='1';
// Numéro de page, titre et icône, dans l'ordre de la barre.
const tabs=[[1,'Plans','sign'],[4,'Jouer','play'],[0,'Suivi','ski'],[2,'Journal','book'],[3,'Communauté','people']];
let game=null;
let page=1,fix=JSON.parse(Device.fix()),live=JSON.parse(Device.live()),resort,map,detail,season,frame,version=0,links=[];
const inside=(r,p)=>r&&p&&p[0]>=r.minLat-.01&&p[0]<=r.maxLat+.01&&p[1]>=r.minLon-.01&&p[1]<=r.maxLon+.01;
function locate(p){
 const fav=resorts.find(r=>r.id===localStorage.favorite);
 return (inside(fav,p)&&fav)||resorts.filter(r=>inside(r,p)).sort((a,b)=>b.runCount-a.runCount)[0];
}
function automatic(){return locate(fix)||resorts.find(r=>r.id===localStorage.favorite)||resorts.find(r=>r.id===localStorage.station)}
const station=s=>locate([s.lat,s.lon]);
const round=Math.round,km=m=>(m/1000).toLocaleString(undefined,{maximumFractionDigits:1})+' km',speed=v=>round(v*3.6)+' km/h';
const clock=t=>[Math.floor(t/3600),Math.floor(t/60)%60,Math.floor(t)%60].map(n=>String(n).padStart(2,'0')).join(':');
function closeSheet(){overlay.hidden=true;overlay.innerHTML=''}
function sheet(title,content){
 overlay.innerHTML=`<div class="sheet"><header class="row"><h2>${esc(tr(title))}</h2>${button('close','OK')}</header>${content}</div>`;
 overlay.hidden=false;
}
function back(){
 if(rendering){cancelStory();return true}
 if(!overlay.hidden)closeSheet();
 else if(detail)go(2);
 else if(page===4&&game){game=null;go(4)}
 else if(page===1&&map){resort=null;go(1)}
 else if(page!==1){resort=null;go(1)}
 else return false;
 return true;
}
window.back=back;
function go(p){
 if(rendering)return;
 closeSheet();cancelAnimationFrame(frame);version++;map=detail=null;page=p;
 main.className='';main.scrollTop=0;nav.hidden=false;
 nav.innerHTML=tabs.map(([i,s,k])=>button('tab'+i,s,icon(k)+esc(tr(s)),i===p?'active':'')).join('');
 nav.classList.toggle('dark-nav',p===0);
 if(p===0)home();
 if(p===1)showMap();
 if(p===2)journal(version);
 if(p===3)community();
 if(p===4)showGames();
}
const weatherText='Si activée, la météo envoie les dates, la position et l’altitude arrondies à Open-Meteo. Ses journaux peuvent garder l’adresse IP et les coordonnées pendant 90 jours.';
function weatherSetting(){return `<label class="line"><span>${tr('Météo')}</span><input type="checkbox" id="weather" ${flag('weather')?'checked':''}></label><p>${esc(tr(weatherText))}</p>`}
function welcome(){
 main.className='welcome';nav.hidden=true;
 main.innerHTML=`<div class="spacer"></div>${brand}<h1>${tr('Le ski appartient à tout le monde.')}</h1>
 <p>${tr('Activez la position précise et attendez le signal GPS. Vos sorties restent sur ce téléphone.')}</p>
 <p>${tr('Explorez les stations et les remontées, puis rejouez les pistes en 3D.')}</p>
 <p>${tr('Skiomigo est gratuite pour les particuliers, sans abonnement. Le tracker GPS restera sans publicité.')}</p>${weatherSetting()}
 ${button('enter','Découvrir Skiomigo',undefined,'primary lime')}`;
}
function grid(items){
 return '<div class="grid">'+items.map(([k,v])=>`<div><small>${esc(tr(k))}</small><b>${esc(v)}</b></div>`).join('')+'</div>';
}
const basic=s=>[['Descentes',s.runs],['Dénivelé skié',round(s.drop)+' m'],['Distance à ski',km(s.distance)]];
const tiles=s=>`<div class="tiles">${[['down',round(s.drop)+' m','Dénivelé skié'],['road',km(s.distance),'Distance à ski'],['flag',s.runs,'Descentes']].map(([i,v,t])=>`<div>${icon(i)}<b>${esc(v)}</b><small>${esc(tr(t))}</small></div>`).join('')}</div>`;
function home(){
 forecastKey="";
 main.className='ski'+(live?' on':'');
 main.innerHTML=`${brand}<div class="spacer"></div><div class="track"><b class="gps">${icon('ski')}${esc(tr('Suivi GPS'))}</b><h1 id="title"></h1><div><button class="pill" data-key="weather" id="temp" hidden></button> <button class="pill" data-key="gps" id="signal"></button></div><p id="precise" hidden>${esc(tr('Activez « Position exacte » dans les réglages Android pour enregistrer vos descentes.'))}</p>
 <div id="stats"></div>${live?button('stop','Terminer','■ &nbsp;'+tr('Terminer'),'primary'):button('start','Démarrer','▶ &nbsp;'+tr('Démarrer'),'primary lime')}</div>`;
 updateHome();
}
let forecastKey='';
async function weather(r){
 if(!flag('weather'))return;
 const p=fix||(r&&[(r.minLat+r.maxLat)/2,(r.minLon+r.maxLon)/2]);
 if(!p)return;
 const key=p[0].toFixed(2)+','+p[1].toFixed(2);
 if(forecastKey===key)return;
 forecastKey=key;
 try{
  const resp=await fetch(`https://api.open-meteo.com/v1/forecast?latitude=${p[0].toFixed(2)}&longitude=${p[1].toFixed(2)}&current=temperature_2m,apparent_temperature,wind_speed_10m,snowfall`);
  const c=(await resp.json()).current;
  if(!c||!flag('weather')||!$('#temp')||forecastKey!==key)return;
  $('#temp').hidden=false;$('#temp').textContent=round(c.temperature_2m)+' °C';
  $('#temp').onclick=()=>sheet('Météo',grid([['Température',round(c.temperature_2m)+' °C'],['Ressenti',round(c.apparent_temperature)+' °C'],['Vent',round(c.wind_speed_10m)+' km/h']])+'Open-Meteo');
 }catch(e){if($('#temp')){$('#temp').textContent=tr('Météo indisponible');$('#temp').hidden=false}}
}
function updateHome(){
 const r=automatic();
 $('#title').textContent=r?.name||tr('Prêt à skier ?');
 const vague=Device.approximate();
 $('#signal').textContent='➤  '+tr(vague?'Position approximative':fix?'GPS prêt':'Recherche GPS…')+(fix&&fix[2]?' · '+round(fix[2])+' m':'');
 $('#signal').classList.toggle('warn',!fix);
 $('#precise').hidden=!vague;
 if(!live){$('[data-key=start],[data-key=permissions]').dataset.key=vague?'permissions':'start';$('.track .primary').innerHTML=vague?esc(tr('Réglages')):'▶ &nbsp;'+esc(tr('Démarrer'))}
 weather(r);
 if(!live)return;
 const s=live,lift=s.phase===1;
 $('#stats').innerHTML=`<div class="live"><div class="row"><b>${tr(s.paused?'Pause automatique':lift?'Remontée':s.phase===-1?'Descente':'Ski')}</b>${clock(s.duration)}</div>
 <span class="speed">${!fix||s.alt==null?'–':round(lift?s.alt:s.paused?0:s.speed*3.6)}</span> ${lift?'m':'km/h'}
 <div>${s.alt==null?'':tr('Altitude')+' '+round(s.alt)+' m'}</div>${tiles(s)}</div>`;
}
// À moins de 900 m d'une piste ou d'une remontée. Le rectangle seul couvre aussi la vallée.
function stationNear(p){
 if(!p)return null;
 const rank=r=>r.id===localStorage.favorite?-1:r.runCount;
 return resorts.filter(r=>p[0]>=r.minLat-.025&&p[0]<=r.maxLat+.025&&p[1]>=r.minLon-.025&&p[1]<=r.maxLon+.025).sort((a,b)=>rank(a)-rank(b))
  .find(r=>{const plan=planOf(r);return plan.runs.concat(plan.lifts).some(l=>lineDistance(l.c,p[0],p[1])<900)})||null;
}
let here=null,checked=null;
// Réévaluer la proximité après 250 m. Vrai si la station sur place a changé.
function nearby(){
 if(fix&&checked&&geo(fix,checked)<250)return false;
 const before=here?.id;
 checked=fix;here=stationNear(fix);
 if(here)localStorage.station=here.id;
 return before!==here?.id;
}
const byId=id=>resorts.find(r=>r.id===id);
function showStations(){
 nearby();
 const top=here||byId(localStorage.station)||byId(localStorage.favorite)||byId('775634f8f5f5b072');
 const act=(key,title,pic)=>button(key,title,icon(pic)+esc(tr(title)));
 main.innerHTML=`<h1>${tr('Stations')}</h1><input type="search" id="find" placeholder="${esc(tr('Station, région ou pays'))}"><div id="top"><div class="poster"><button data-key="select${top.id}" aria-label="${esc(top.name)}">${brand}<span class="spacer"></span>${here?`<small>➤ ${esc(tr('Autour de moi'))}</small>`:''}<b>${esc(top.name)}</b><small>${esc(place(top))}</small></button>
 <div class="row">${act('select'+top.id,'Plan','sign')}${top.liftCount?act('cabins'+top.id,'Remontées','lift'):''}</div></div>${banner('area'+top.id,tr('Course ou ski libre'))}${here?button('tab0','Suivi GPS',icon('ski')+esc(tr('Suivi GPS')),'primary lime'):''}</div><div id="list"></div>`;
 browse('select',true,here?fix:null);
}
function showMap(){
 if(!resort){showStations();return}
 if(explored?.id!==resort.id)explored=null;
 main.className='map';
 main.innerHTML=mapPanel()+`<header><div class="row">${button('choose',resort.name,icon('back')+`<span class="cut">${esc(resort.name)}</span>`)}${button('gps','GPS',icon('gps'))}${button('plan','Pistes et remontées',icon('find'))}${button('cams','Webcams',icon('cam'))}${button('fav','Station par défaut',localStorage.favorite===resort.id?'★':'☆')}</div>
 <div class="row chips">${button('explore','Exploration',icon('flag')+esc(tr('Exploration')))}${resort.liftCount?button('lifts','Remontées',icon('lift')+esc(tr('Remontées'))):''}${button('games','Jouer',icon('play')+esc(tr('Jouer')))}</div></header>`;
 map=makeMap(resort);
 showFeature(null);
}
function external(url,name){links.push(url);return line('link'+(links.length-1),name,'↗')}
function community(){
 const repo='https://github.com/Biohospitalix/Skiomigo/';
 main.innerHTML=`<h1>${tr('Communauté')}</h1><div class="card dark">${brand}<h2>${tr('Le ski appartient à tout le monde.')}</h2>
 ${button('ideas','Proposer une idée ou voter',undefined,'lime')}</div>
 <small>${tr('Participer sur GitHub')}</small><div class="card">
 ${[['Signaler un bug','issues/new?template=bug.yml'],['Corriger une piste ou une webcam','issues/new?template=resort.yml'],['Améliorer une traduction','issues/new?template=translation.yml'],['Consulter la feuille de route','blob/main/ROADMAP.md'],['Contribuer au code','blob/main/CONTRIBUTING.md'],['Voir les contributeurs','graphs/contributors']].map(([n,p])=>external(repo+p,n)).join('')}</div>
 <p><small>${tr('Les échanges sont publics. Ne partagez ni données personnelles, ni traces GPS, ni données de santé.')}</small></p>
 <div class="card">${line('opinion','Donner mon avis','contact@kilomigo.com ↗')}${line('privacy','Confidentialité')}</div>
 <small>${tr('Skiomigo est gratuite pour les particuliers, sans abonnement. Le tracker GPS restera sans publicité.')}</small>`;
}
// Seules les adresses du catalogue s'ouvrent. L'étoile range les préférées en tête.
function pinnedCams(){try{return JSON.parse(localStorage['cams-'+resort.id]||'[]')}catch(e){return []}}
function webcams(){
 links=[];
 const all=cams[resort.id]||[],mine=pinnedCams();
 const line=(l,i)=>`<div class="row cam">${external(l.u,l.n)}${button('pin'+i,mine.includes(l.u)?'Retirer':'Ajouter une webcam',mine.includes(l.u)?'★':'☆')}</div>`;
 const part=(title,on)=>{const t=all.map((l,i)=>mine.includes(l.u)===on?line(l,i):'').join('');return t&&`<p><b>${esc(tr(title))}</b></p>${t}`};
 sheet('Webcams',(all.length?part('Mes webcams',true)+part('Répertoriées',false):`<p>${esc(tr('Aucune webcam répertoriée pour cette station.'))}</p>`)+`<small>${tr('Liens © contributeurs OpenStreetMap (ODbL). Réseau requis ; certains peuvent ne plus fonctionner.')}</small>`);
}
function privacy(){
 links=[];
 const text=['Traces GPS et poids restent sur ce téléphone. L’export GPX contient vos positions et horaires. La désinstallation efface le journal.',weatherText,
  'Le Top 10 du jeu contacte kilomigo.com à son ouverture. Rien n’est publié sans toucher Publier : pseudo, score, discipline et piste. Pour retirer un score, écrivez-nous.',
  'Projet personnel édité sous le pseudonyme Biohospitalix. Hébergement du site sur GitHub Pages.',
  'Les pistes et mesures sont indicatives. Suivez le balisage local. Demandez l’accord des personnes identifiables avant de partager vos souvenirs.',
  'Pour accéder à vos données, les rectifier, demander leur effacement ou vous opposer à leur utilisation, écrivez à contact@kilomigo.com. Vous pouvez saisir la CNIL.'];
 sheet('Confidentialité',text.map(t=>`<p>${esc(tr(t))}</p>`).join('')+external('https://open-meteo.com/en/terms','Open-Meteo')+external('https://www.openstreetmap.org/copyright','© OpenStreetMap · ODbL')+external('https://openskidata.org','OpenSkiData')+
  external('https://github.com/Biohospitalix/Skiomigo/tree/main/Skiomigo/Pistes','GitHub · ODbL 1.0')+
  external('https://biohospitalix.github.io/Skiomigo/'+(languages[lang]?lang:'fr')+'.html#legal','Mentions légales')+`<p><small>${esc(attribution)}<br>Godot Engine · MIT · © Juan Linietsky, Ariel Manzur, Godot Engine contributors</small></p>`);
}
function year(id){
 const d=new Date(id);
 return d.getFullYear()-(d.getMonth()<6?1:0);
}
function profile(s){
 const a=s.profile,min=Math.min(...a),range=Math.max(1,Math.max(...a)-min);
 return `<svg class="profile" viewBox="0 0 300 60" preserveAspectRatio="none"><polyline stroke="#e6ff29" stroke-width="2.4" fill="none" points="${a.map((v,i)=>[300*i/Math.max(1,a.length-1),56-52*(v-min)/range].join(',')).join(' ')}"/></svg>`;
}
const date=id=>new Date(id).toLocaleDateString(undefined,{weekday:'long',day:'numeric',month:'long',year:'numeric'});
const day=id=>new Date(id).toDateString();
let sessions=[],played=[];
async function journal(token){
 main.innerHTML=`<div class="row"><h1>${tr('Journal')}</h1>${button('settings','Réglages',icon('settings'))}</div>${Device.hasMovie()?line('lastMovie','Dernière vidéo'):''}<div id="history">…</div>`;
 const ids=JSON.parse(Device.ids()).sort((a,b)=>b-a),years=[...new Set(ids.map(year))];
 if(!years.includes(season))season=years[0]||year(Date.now());
 const rows=[];
 for(const id of ids){
  if(year(id)!==season)continue;
  await new Promise(resolve=>setTimeout(resolve,0));
  if(token!==version)return;
  const s=JSON.parse(Device.track(id,false));
  if(s?.profile)rows.push(s);
 }
 sessions=rows;
 const sum=k=>rows.reduce((n,s)=>n+s[k],0);
 if(!years.length)years.push(season);
 $('#history').innerHTML=`<div class="card"><label class="row">${tr('Saison')}<select id="season">${years.map(y=>`<option value="${y}" ${y===season?'selected':''}>${y} / ${y+1}</option>`).join('')}</select></label>
 ${grid([['Sorties',rows.length],['Dénivelé skié',round(sum('drop'))+' m'],['Distance à ski',km(sum('distance'))]])}
 <div class="row">${tr('Vitesse record')} <small>${speed(Math.max(0,...rows.map(s=>s.max)))}</small></div></div>`+
 (rows.map(s=>`<article class="card dark"><small>${date(s.id)}</small><h2><i>${esc(station(s)?.name||'Skiomigo')}</i></h2>${profile(s)}
 <div class="row">${s.runs} ${tr('descentes')} <b>↓ ${round(s.drop)} m</b></div><p>${button('day'+s.id,'Revivre ma journée','▶ &nbsp;'+tr('Revivre ma journée'),'primary lime')}</p>
 ${button('detail'+s.id,'Détails',clock(s.duration)+'　'+km(s.distance)+' · '+speed(s.max)+'　›','primary')}</article>`).join('')||'<p>'+tr('Aucune sortie')+'</p>');
}
function showTrack(id,all){
 const list=all?sessions.filter(s=>day(s.id)===day(id)).reverse().map(s=>s.id):[id];
 const tracks=list.map(i=>JSON.parse(Device.track(i,true))).filter(s=>s?.points?.length);
 if(!tracks.length)return;
 detail=id;version++;
 const s=tracks[0],points=tracks.flatMap(s=>s.points);
 const downhill=new Uint8Array(points.length);
 let offset=0;
 for(const t of tracks){
  for(const [a,b,kind] of t.segments)if(kind<0)downhill.fill(1,offset+a,offset+b);
  offset+=t.points.length;
 }
 main.scrollTop=0;played=tracks;
 main.innerHTML=`<div class="row">${button('back','Journal',icon('back'))}<b>${date(id)}</b></div><h2>${esc(all?tr('Revivre ma journée'):station(s)?.name||'Skiomigo')}</h2>
 <div class="replay">${mapPanel()}</div>
 <div class="row"><button id="play">▶</button><b id="meter"></b>${button('reliveHere','Revivre en 3D',icon('play'))}<select id="rate">${[1,2,4,8,15].map(n=>`<option value="${n}" ${n===4?'selected':''}>×${n}</option>`).join('')}</select></div>
 <input aria-label="Replay" id="seek" type="range" min="0" max="${points.length-1}" value="0">
 ${button('story','Partager une vidéo',undefined,'primary')}
 ${button('relive','Revivre une descente en 3D',undefined,'primary')}
 ${button('mine','Jouer mes descentes',undefined,'primary lime')}
 ${all?'':`<div class="card">${grid([...basic(s),['Remontées',s.lifts],['Vitesse max',speed(s.max)],['Moyenne',speed(s.average)],['Durée',clock(s.duration)],['Altitude max',round(s.top)+' m'],['Calories',round(s.cal)+' kcal']])}
 ${line('export','Exporter en GPX')}${button('delete','Supprimer',undefined,'danger')}</div>
 ${s.segments.map(([a,b,k])=>line('seek'+a,tr(k<0?'Descente':'Remontée')+' · '+round(Math.abs(points[a][2]-points[b][2]))+' m',clock((points[b][4]-points[a][4])/1000))).join('')}`}`;
 map=makeMap(station(s),points);
 const seek=$('#seek'),play=$('#play');
 let i=0,playing=false,stamp=0,elapsed=0;
 function render(){
  const p=points[i];map.mark(p);seek.value=i;
  $('#meter').textContent=speed(p[3])+' · '+round(p[2])+' m · '+new Date(p[4]).toLocaleTimeString([],{hour:'2-digit',minute:'2-digit'});
  $('[data-key=reliveHere]').style.visibility=downhill[i]?'':'hidden';
 }
 function step(now){
  let before=i;
  [i,elapsed]=outingStep(points,i,elapsed+now-stamp,j=>downhill[j]&&points[j][3]>=1?+$('#rate').value:60);
  stamp=now;
  if(i!==before)render();
  if(i===points.length-1){playing=false;play.textContent='▶';return}
  frame=requestAnimationFrame(step);
 }
 play.onclick=()=>{
  playing=!playing;play.textContent=playing?'Ⅱ':'▶';
  if(!playing){cancelAnimationFrame(frame);return}
  if(i===points.length-1){i=0;render()}
  stamp=performance.now();elapsed=0;frame=requestAnimationFrame(step);
 };
 seek.oninput=()=>{i=+seek.value;elapsed=0;render()};
 render();if(all)play.click();
}
const stopReplay=()=>{if($('#play')?.textContent==='Ⅱ')$('#play').click()};
const fields=[['weight','Poids (kg)',75,20,300],['pause','Pause automatique (min)',5,0,180],['stop','Arrêt automatique (min)',90,0,360],['late','Arrêt en fin de journée (min)',15,0,180]];
function settings(){
 const late=+(localStorage.lateTime??990);
 sheet('Réglages',fields.map(([key,title,value,min,max])=>`<label class="line">${tr(title)}<input type="number" data-pref="${key}" min="${min}" max="${max}" value="${+(localStorage[key]??value)}"></label>`).join('')+
 `<label class="line">${tr('Fin de journée')}<input type="time" id="late" value="${clock(late*60).slice(0,5)}"></label><small>${tr('0 min = jamais')}</small>${weatherSetting()}${line('privacy','Confidentialité')}
 <small>Skiomigo Android 2.0 β · Code à usage non commercial<br>© OpenStreetMap · OpenSkiData · ODbL</small>`);
}
document.onchange=e=>{
 const el=e.target,k=el.dataset.pref;
 if(k){
  let n=Math.max(+el.min,Math.min(+el.max,round(+el.value)));
  localStorage[k]=el.value=n;Device.setting(k,n);
 }
 if(el.id==='late'&&el.value){let [h,m]=el.value.split(':').map(Number);localStorage.lateTime=60*h+m;Device.setting('lateTime',60*h+m)}
 if(el.id==='weather'){localStorage.weather=el.checked?'1':'0';forecastKey=''}
 if(el.id==='season'){season=+el.value;go(2)}
};
document.onclick=e=>{
 if(rendering)return;
 if(e.target===overlay)closeSheet();
 const k=e.target.closest('button')?.dataset.key;
 if(!k)return;
 if(k.startsWith('tab')){
  if(k==='tab1')resort=null;
  // Jouer reprend la station choisie dans Plans.
  if(k==='tab4')game=page===4?null:byId(localStorage.station)||byId(localStorage.favorite)||null;
  go(+k.slice(3));return;
 }
 if(/^pin\d+$/.test(k)){const u=cams[resort.id][k.slice(3)].u,mine=pinnedCams();localStorage['cams-'+resort.id]=JSON.stringify(mine.includes(u)?mine.filter(x=>x!==u):[...mine,u]);webcams();return}
 if(k.startsWith('cabins')){showLifts(byId(k.slice(6)));return}
 if(k.startsWith('select')){resort=resorts.find(r=>r.id===k.slice(6));localStorage.station=resort.id;chosen=null;go(1);return}
 if(k.startsWith('area')&&k!=='areas'){game=resorts.find(r=>r.id===k.slice(4));level='';go(4);return}
 if(/^relive\d/.test(k)){Device.play(reliveOrder([revived[+k.slice(6)]],false));return}
 if(k.startsWith('groom')){groomResort(game,k.slice(5));return}
 if(k.startsWith('course')){playCourse(game,entries[+k.slice(6)]);return}
 if(/^feature\d/.test(k)){closeSheet();showFeature(planRows[+k.slice(7)]);frameFeature();return}
 if(k.startsWith('plan-')){planFilter=+k.slice(5);showPlan();return}
 if(k.startsWith('nation-')){nation=k.slice(7);redraw();return}
 if(k.startsWith('level-')){level=k.slice(6);redraw();return}
 if(/^lift\d/.test(k)){liftSheet(+k.slice(4));return}
 if(k.startsWith('period-')){period=k.slice(7);explore();return}
 if(k.startsWith('link'))Device.open(links[+k.slice(4)]);
 if(k.startsWith('detail'))showTrack(+k.slice(6),false);
 if(k.startsWith('day'))showTrack(+k.slice(3),true);
 if(k.startsWith('seek')){$('#seek').value=+k.slice(4);$('#seek').oninput();main.scrollTop=0}
 switch(k){
 case 'enter':localStorage.ready='1';go(1);Device.start(false);break;
 case 'start':Device.start(true);break;
 case 'stop':sheet('Terminer ?',button('finish','Terminer et enregistrer',undefined,'primary'));break;
 case 'finish':Device.stop();closeSheet();break;
 case 'close':closeSheet();break;
 case 'gps':Device.start(false);if(page===1&&fix){resort=stationNear(fix)||locate(fix)||resort;go(1);map?.action('center')}break;
 case 'choose':resort=null;go(1);break;
 case 'fav':localStorage.favorite=localStorage.favorite===resort.id?'':resort.id;go(1);break;
 case 'areas':game=null;level='';go(4);break;
 case 'games':game=resort;picked=chosen&&!chosen.lift?chosen.i:-1;level='';go(4);break;
 case 'plan':showPlan();break;
 case 'clear':nation=level='';planFilter=0;{const q=$('#overlay #find')||$('#find');q.value='';q.oninput()}break;
 case 'permissions':Device.permissions();break;
 case 'featureClose':showFeature(null);break;
 case 'featureFrame':frameFeature();break;
 case 'featureOpen':if(chosen.lift){liftList=planOf(resort).lifts;liftSheet(chosen.i)}else{game=resort;picked=chosen.i;level='';go(4)}break;
 case 'lifts':showLifts(resort);break;
 case 'explore':explore();break;
 case 'exploredMap':closeSheet();go(1);break;
 case 'relive':stopReplay();relivePicker(played);break;
 case 'reliveHere':{
  const at=played.flatMap(t=>t.points)[+$('#seek').value][4],d=descents(played).find(d=>d.points[0][4]<=at&&at<=d.points[d.points.length-1][4]);
  if(d){stopReplay();Device.play(reliveOrder([d],false))}break;
 }
 case 'mine':playTracks(played);break;
 case 'opinion':Device.open('mailto:contact@kilomigo.com?subject=Skiomigo%20Android');break;
 case 'privacy':privacy();break;
 case 'cams':webcams();break;
 case 'ideas':Device.open('https://github.com/Biohospitalix/Skiomigo/discussions/categories/ideas');break;
 case 'settings':settings();break;
 case 'back':back();break;
 case 'story':stopReplay();storySheet(detail);break;
 case 'lastMovie':lastMovie();break;
 case 'saveMovie':Device.save();break;
 case 'removeMovie':sheet('Supprimer cette vidéo ?',button('deleteMovie','Supprimer',undefined,'danger'));break;
 case 'deleteMovie':Device.removeMovie();go(2);break;
 case 'export':Device.exportGPX(detail);break;
 case 'delete':sheet('Supprimer cette sortie ?',button('confirm','Supprimer',undefined,'danger'));break;
 case 'confirm':Device.remove(detail);go(2);break;
 default:map?.action(k);
 }
};
window.onresize=()=>map?.resize();
setInterval(()=>{
 if(!flag('ready')||document.hidden)return;
 const previous=live,old=fix;
 fix=JSON.parse(Device.fix());live=JSON.parse(Device.live());
 if(previous&&!live&&!rendering){season=null;go(2);return}
 if(page===0){
  if(!previous&&live){forecastKey='';home()}else updateHome();
 }else if(!previous&&live&&!rendering){go(0);return}
 if(page===1&&!map){if(!$('#find')?.value&&overlay.hidden&&nearby())go(1);return}
 if(page===1&&JSON.stringify(fix)!==JSON.stringify(old))map.mark(fix);
},1000);
if(flag('ready'))go(live?0:1);else welcome();
