'use strict';
// Fiches des remontées, hors ligne. Mêmes données et mêmes rubriques que LiftDirectory.swift.
const liftTypes={chair_lift:'Télésiège',platter:'Téléski à assiette','t-bar':'Arbalète','j-bar':'Téléski',drag_lift:'Téléski',rope_tow:'Fil neige',magic_carpet:'Tapis roulant',gondola:'Télécabine',cable_car:'Téléphérique',mixed_lift:'Télémix',funicular:'Funiculaire',railway:'Train'};
const liftType=l=>tr(liftTypes[l.t]||'Remontée mécanique'),liftTitle=l=>l.n||liftType(l);
// Arrondi à l'opposé de zéro, comme Double.rounded() : Math.round se trompe sur les longitudes ouest.
const away=v=>Math.sign(v)*Math.round(Math.abs(v));
const liftKey=l=>[l.t||'',...[...l.c.slice(0,2),...l.c.slice(-2)].map(v=>away(v*1e5)||0)].join(':');
function liftLength(l){let n=0;for(let i=2;i<l.c.length;i+=2)n+=geo([l.c[i-2],l.c[i-1]],[l.c[i],l.c[i+1]]);return round(n)}
let facts,liftList=[],liftSort=false,liftReports=false,liftQuery='';
function showLifts(r){
 facts??=asset('lift-facts');
 liftList=planOf(r).lifts;resort=r;
 const known=liftList.some(l=>facts[liftKey(l)]?.cairn);
 sheet('Remontées',`<input type="search" id="find" value="${esc(liftQuery)}" placeholder="${esc(tr('Nom, type, constructeur ou année'))}">${known?`<label class="line">${tr('Les plus anciennes en premier')}<input type="checkbox" id="oldest" ${liftSort?'checked':''}></label><label class="line">${tr('Avec reportage RM.net')}<input type="checkbox" id="reports" ${liftReports?'checked':''}></label>`:''}<div id="list"></div>`);
 const draw=()=>{
  liftQuery=$('#overlay #find').value;liftSort=!!$('#oldest')?.checked;liftReports=!!$('#reports')?.checked;
  const rows=liftList.map((l,i)=>({l,i,f:facts[liftKey(l)]||{}})).filter(({l,f})=>(!liftReports||f.report)&&
   norm([l.n,liftType(l),f.maker,f.installed,f.cairn?.station].join(' ')).includes(norm(liftQuery)));
  rows.sort((a,b)=>(liftSort?(a.f.installed||'9999').localeCompare(b.f.installed||'9999'):0)||liftTitle(a.l).localeCompare(liftTitle(b.l),undefined,{numeric:true}));
  $('#overlay #list').innerHTML=rows.map(({l,i,f})=>button('lift'+i,liftTitle(l),`<span><b>${esc(liftTitle(l))}</b><small>${l.n?esc(liftType(l))+' · ':''}${f.cairn?.length?f.cairn.length+' m':'≈ '+liftLength(l)+' m'}${f.report||f.source?' · 📖':''}</small><small>${esc([f.maker,f.installed].filter(Boolean).join(' · '))}</small></span>›`,'line')).join('')||'<p>–</p>';
 };
 for(const q of ['#overlay #find','#oldest','#reports'])if($(q))$(q).oninput=draw;
 draw();
}
function liftSheet(i){
 facts??=asset('lift-facts');
 const l=liftList[i],f=facts[liftKey(l)]||{},c=f.cairn||{},rows=[];
 const row=(k,v)=>v===undefined||v===null||v===''?'':`<div class="line"><span>${esc(tr(k))}</span><b>${esc(v)}</b></div>`;
 const num=v=>v.toLocaleString(undefined,{maximumFractionDigits:2}),flow=(k,v)=>v===undefined?'':row(k,tr('%@ pers./h').replace('%@',typeof v==='number'?num(v):v));
 const report=s=>`https://www.remontees-mecaniques.net/bdd/reportage-${s}.html`;
 const section=(title,html)=>html?`<small>${esc(tr(title))}</small><div class="card flat">${html}</div>`:'';
 links=[];
 let route='';
 if(c.bottom!==undefined&&c.top!==undefined)route=row('Gare aval',c.bottom+' m')+row('Gare amont',c.top+' m')+row('Dénivelé',c.top-c.bottom+' m');
 else if(f.ends?.length===2)route=row('Altitude basse estimée','≈ '+f.ends[0]+' m')+row('Altitude haute estimée','≈ '+f.ends[1]+' m')+row('Dénivelé',f.rise!==undefined?f.rise+' m':'≈ '+(f.ends[1]-f.ends[0])+' m');
 const length=c.length??f.length;
 route+=length?row('Longueur de ligne',length+' m'):row('Distance sur la carte','≈ '+liftLength(l)+' m');
 if(f.duration)route+=row('Temps de trajet',Math.floor(f.duration/60)+' min '+String(f.duration%60).padStart(2,'0')+' s');
 let past=row('Constructeur',f.maker)+row('Année de pose',f.installed)+(f.start!==f.installed?row('Mise en service',f.start):'');
 if(f.report)past+=external(report(f.report),'Reportage sur Remontées-Mécaniques.net');
 if(f.related)past+=external(report(f.related),'Autre appareil du même nom sur RM.net');
 if(f.stationLink)past+=external(`https://www.remontees-mecaniques.net/bdd/station-${f.stationLink}.html`,'Reportages de la station sur RM.net');
 else if((resort.country||'FR')==='FR'&&!f.report)past+=external('https://www.google.com/search?q='+encodeURIComponent(`site:remontees-mecaniques.net/bdd/reportage- ${c.station||resort.name} ${l.n}`),'Rechercher sur RM.net via Google');
 if(f.source)past+=external(f.source,'Fiche du constructeur');
 const gear=row('Exploitant',f.operator)+row('Places par véhicule',f.occupancy)+row('Véhicules',f.vehicles)+(c.up===undefined?flow('Débit',f.flow??f.capacity):'')+
  (f.detachable===undefined?'':row('Attache',tr(f.detachable?'Débrayable':'Fixe')))+(f.bubble?row('Bulle de protection','✓'):'')+(f.heating?row('Chauffage','✓'):'')+row('Gare motrice',c.motor)+(c.difficult?row('Téléski classé difficile','✓'):'');
 const run=f.cairn?row('Station',c.station)+(c.speed?row('Vitesse en montée',num(c.speed)+' m/s'):'')+(c.downSpeed?row('Vitesse en descente',num(c.downSpeed)+' m/s'):'')+
  flow('Débit en montée',c.up)+flow('Débit en descente',c.down)+row('Saison',c.season)+(c.night?row('Exploitation nocturne déclarée','✓'):'')+`<p><small>${tr('Vitesses et débits autorisés au 1ᵉʳ août 2026. Les conditions du jour peuvent varier.')}</small></p>`:'';
 const sources=(f.cairn&&f.refFRCAIRN?external('https://www.strmtg.developpement-durable.gouv.fr/base-de-donnees-cairn-a398.html',tr('STRMTG · CAIRN n° %@').replace('%@',f.refFRCAIRN))+`<small>${tr('Registre du 1ᵉʳ août 2026 · Licence Ouverte 2.0')}</small>`:'')+
  (f.way?external('https://www.openstreetmap.org/way/'+f.way,'Tracé OpenStreetMap'):'')+`<p><small>${esc(attribution)}</small></p>`;
 sheet(liftTitle(l),button('lifts','Remontées',icon('back')+esc(tr('Remontées')))+`<div class="card flat"><h2>${esc(c.category||liftType(l))}</h2>${route}</div>`+
  section('Histoire et reportages',past)+(gear?`<div class="card flat">${gear}</div>`:'')+section('Exploitation',run)+section('Sources',sources));
}
