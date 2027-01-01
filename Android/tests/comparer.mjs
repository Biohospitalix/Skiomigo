// Compare le portage Android (Java et JavaScript) aux résultats du code Swift de l'iPhone.
// Lancer depuis Android/ : node tests/comparer.mjs
import {execFileSync} from 'node:child_process';
import fs from 'node:fs';
import zlib from 'node:zlib';
import vm from 'node:vm';
import assert from 'node:assert/strict';
const work='.local/parite',app='../Skiomigo/',json=n=>JSON.parse(fs.readFileSync(app+n,'utf8'));
fs.mkdirSync(work+'/classes',{recursive:true});
const big={maxBuffer:1<<28};
// Une station européenne avec profils, prise dans l'index.
const r=json('europe-index.json').find(r=>r.name.includes('Zermatt'))||json('europe-index.json')[0];
const europe=zlib.inflateRawSync(fs.readFileSync(app+'europe.bin').subarray(r.offset,r.offset+r.size)).toString();
fs.writeFileSync(work+'/europe.json',europe);
const sources=['Shared/OutingTrack','Shared/OutingReplay','Shared/Models','Shared/SkiEngine','Skiomigo/PisteStore','Skiomigo/SkiGame','Skiomigo/SkiControls','Skiomigo/SkiLesson','Skiomigo/SkiPose','Skiomigo/SkiSynth','Skiomigo/SkiCatalogue','Skiomigo/SkiTerrain','Skiomigo/Groomer','Skiomigo/SkiRelive','Android/tests/reference/main'].map(f=>f+'.swift');
if(!process.argv.includes('--garder')){
 execFileSync('swiftc',['-O',...sources,'-o','Android/'+work+'/reference'],{cwd:'..',stdio:'inherit'});
 fs.writeFileSync(work+'/swift.json',execFileSync('Android/'+work+'/reference',['Android/'+work+'/europe.json'],{cwd:'..',...big}));
}
const swift=JSON.parse(fs.readFileSync(work+'/swift.json'));
fs.writeFileSync(work+'/runs.tsv',swift.runs.map(r=>[r.difficulty,r.profiled,r.powder,r.points.flat().join(',')].join('\t')).join('\n'));
// Domaine entier pour la dameuse, et traces GPS des descentes à revivre.
fs.writeFileSync(work+'/domaine.tsv',json('Pistes/resort-775634f8f5f5b072.json').runs.map(l=>[l.n,l.d||'',l.c.join(',')].join('\t')).join('\n'));
fs.writeFileSync(work+'/descentes.tsv',swift.relived.map(r=>r.points.flat().join(',')).join('\n'));
const jdk=process.env.JAVA_HOME+'/bin/';
execFileSync(jdk+'javac',['-d',work+'/classes','src/Slope.java','src/Moguls.java','src/Descent.java','src/Controls.java','src/Relief.java','src/Sound.java','src/Groom.java','src/Relive.java','tests/Parity.java'],{stdio:'inherit'});
const java=JSON.parse(execFileSync(jdk+'java',['-cp',work+'/classes','fr.jgrosjean.skiomigo.Parity',work+'/runs.tsv'],{...big,stdio:['ignore','pipe','inherit']}));
const worst={};
const near=(what,a,b,limit)=>{const d=Math.abs(a-b);worst[what]=Math.max(worst[what]||0,d);assert(d<=limit,`${what} : iPhone ${a}, Android ${b}`)};
const all=(what,a,b,limit)=>{assert.equal(a.length,b.length,what);a.forEach((v,i)=>near(what,v,b[i],limit))};
swift.runs.forEach((s,i)=>{assert.equal(s.key,java.runs[i].key);assert.deepEqual(s.events,java.runs[i].events);all('bosses',s.bumps,java.runs[i].bumps,1e-9);near('longueur (m)',s.length,java.runs[i].length,1e-6);assert.deepEqual([s.snows,s.keys],[java.runs[i].snows,java.runs[i].keys]);all('champ de bosses',s.field,java.runs[i].field,1e-9)});
assert.equal(swift.times.length,java.times.length);
const turned=new Set();
swift.times.forEach((s,i)=>{
 const j=java.times[i],name=swift.runs[s.run].name+' '+s.snow+' '+s.event+' '+s.style;
 // Départ parfaitement droit : le dernier bit de cos() décide du côté de la première porte.
 if(s.gates.length&&Math.sign(s.gates[1])!==Math.sign(j.gates[1]))turned.add(s.run+s.event);
 if(turned.has(s.run+s.event))return;
 // Dans les bosses, le pilote automatique choisit sans cesse entre deux creux : le dernier bit de sin() finit
 // par changer un choix. Même physique pendant 30 s, puis un temps voisin. Les commandes du joueur restent exactes.
 if(s.snow==='moguls'&&(s.limit||s.style==='reference')){
  all('bosses, 30 s de pilote',s.lane.slice(0,120),j.lane.slice(0,120),1e-6);
  near('bosses, pilote (% du temps)',0,(j.time/s.time-1)*100,4);near('bosses, pilote (chutes)',s.falls,j.falls,3);return;
 }
 near('temps (s)',s.time,j.time,.0005);near('vitesse (m/s)',s.top,j.top,.001);
 assert.deepEqual([s.points,s.falls,s.jumps],[j.points,j.falls,j.jumps],name);
 all('portes',s.gates,j.gates,1e-6);all('trajectoire',s.lane,j.lane,1e-4);
});
console.log('Portes en miroir :',turned.size,'sur',new Set(swift.times.map(s=>s.run+s.event)).size,'parcours');
assert(turned.size<=3);
swift.grounds.forEach((s,i)=>{
 const j=java.grounds[i];
 all('panorama et sol',s.wide,j.wide,1e-4);
 all('altitude (m)',s.samples,j.samples,1e-6);assert.deepEqual(s.forest,j.forest);
 all('axe (m)',s.centers,j.centers,.002);all('ombre',s.sun,j.sun,1e-4);all('bâtiments (m)',s.houses,j.houses,.01);
});
all('musique',swift.music,java.music,1e-5);all('neige',swift.snow,java.snow,1e-3);
swift.groomed.forEach((s,i)=>{
 const j=java.groomed[i];
 assert.equal(s.runs,j.runs);all('dameuse, piste voisine (m)',s.near,j.near,.02);all('dameuse, sol et neige (m)',s.ground,j.ground,.02);
 all('dameuse, conduite',s.drive,j.drive,.05);near('dameuse, repères',s.marks,j.marks,1);near('dameuse, cases',s.cells,j.cells,2);near('dameuse, surface (m²)',s.swept,j.swept,3);
 const sum=t=>t.reduce((v,x,k)=>v+(k%3===2?x:0),0);near('dameuse, neige travaillée (%)',0,(sum(j.tiles)/sum(s.tiles)-1)*100,.5);
 near('dameuse, neige relue',Math.min(...s.back.slice(0,-2)),Math.min(...j.back.slice(0,-2)),.02);
});
swift.relived.forEach((s,i)=>{
 const j=java.relived[i];
 assert.deepEqual([s.title,s.stretches],[j.title,j.stretches]);near('revivre, longueur (m)',s.length,j.length,1e-6);
 all('revivre, trajectoire',s.states,j.states,1e-5);near('revivre, extrait (s)',s.highlight,j.highlight,0);
});
console.log('Revivre :',swift.relived.map(r=>r.title+' '+Math.round(r.length)+' m').join(', '),'· dameuse :',swift.groomed.map(g=>g.cells*8+' m²').join(', '));
// Catalogue JavaScript : mêmes pistes, mêmes tronçons, mêmes identifiants, même sélection.
const box=vm.createContext({asset:n=>json(n+'.json'),tr:s=>s,norm:s=>s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g,''),planOf:()=>({}),console,atob});
vm.runInContext(fs.readFileSync('web/courses.js','utf8')+';this.courseEntries=courseEntries;this.mainCourses=mainCourses;this.detailIndex=detailIndex;this.fineProfile=fineProfile',box);
const fnv=(points,powder)=>{
 let key=0xcbf29ce484222325n;const d=new DataView(new ArrayBuffer(8));
 for(const v of points.flat()){d.setFloat64(0,v);key=BigInt.asUintN(64,(key^d.getBigUint64(0))*1099511628211n)}
 if(powder)key=BigInt.asUintN(64,(key^0x706f7564n)*1099511628211n);
 return key.toString(16);
};
const reliefs=json('ski-relief.json'),details=box.detailIndex(fs.readFileSync(app+'ski-detail.bin').toString('base64'));
const rest=box.detailIndex(fs.readFileSync(app+'ski-profiles.bin').toString('base64')),others=c=>box.fineProfile(rest,c);
const all_=Object.entries(swift.catalogue).map(([id,expected])=>{
 const plan=id==='europe'?JSON.parse(europe):json('Pistes/resort-'+id+'.json');
 return {id,expected,rows:box.courseEntries(plan,id==='europe'?[]:reliefs[id]||[],details,others)};
});
// Durée des pistes courtes, calculée par le même code Java que dans l'application.
const short=all_.flatMap(c=>c.rows.filter(e=>e.named&&e.length>=450&&e.length<=1126&&e.drop>=120));
fs.writeFileSync(work+'/courtes.tsv',short.map(e=>[e.d,e.profiled,e.powder,e.points.flat().join(',')].join('\t')).join('\n'));
const lasts=execFileSync(jdk+'java',['-cp',work+'/classes','fr.jgrosjean.skiomigo.Parity',work+'/courtes.tsv','durees'],{...big,stdio:['ignore','pipe','inherit']}).toString().trim().split('\n');
short.forEach((e,i)=>e.lasting=lasts[i]==='true');
let count=0,moved=0,chosen=0;
for(const {id,expected,rows} of all_){
 const describe=e=>`${e.id} [${e.sections.join(', ')}] ${e.estimated} ${e.powder?'free':'giant'}.v5.${fnv(e.points,e.powder)}`;
 const mine=Array.from(rows).map(describe).sort(),theirs=expected.slice().sort();
 const strip=s=>s.replace(/\S+$/,'');
 assert.equal(mine.map(strip).join('\n'),theirs.map(strip).join('\n'),'catalogue '+id);
 const wrong=mine.filter((s,i)=>s!==theirs[i]);
 if(wrong.length)console.log(id,wrong.length,'identifiants différents sur',mine.length);
 moved+=wrong.length;
 assert.deepEqual(Array.from(box.mainCourses(rows,e=>e.lasting),e=>e.id),swift.selection[id],'sélection '+id);
 count+=expected.length;chosen+=swift.selection[id].length;
}
assert.equal(moved,0,'identifiants du Top 10');
console.log(swift.runs.length,'pistes,',swift.times.length,'descentes,',count,'entrées du catalogue,',chosen,'pistes choisies. Écarts maximaux :',worst);
