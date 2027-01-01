'use strict';
let rendering=false,cancelStory=()=>{};
function lastMovie(){
 sheet('Dernière vidéo',button('saveMovie','Enregistrer la vidéo',undefined,'primary')+button('removeMovie','Supprimer',undefined,'danger'));
}
// Retour du jeu : un extrait demandé par le résumé, ou le film d'une seule descente.
let filming=null;
function filmed(){
 const made=JSON.parse(Device.films());
 if(filming){const done=filming;filming=null;done(made?.films||null);return}
 if(made?.movie&&Device.keepFilm()){go(2);lastMovie()}
}
function storySheet(id){
 const runs=descents(played),top=runs.reduce((a,d)=>!a||fastest(d)>fastest(a)?d:a,null),deep=runs.filter(d=>d!==top).reduce((a,d)=>!a||vertical(d)>vertical(a)?d:a,null);
 // La plus rapide, puis celle au plus grand dénivelé.
 const picks=new Set(runs.map((d,i)=>d===top||d===deep?i:-1).filter(i=>i>=0));
 sheet('Résumé de la journée','<p>Film vertical de 30 à 60 secondes avec tracé, statistiques et jusqu’à 16 photos.</p>'+(runs.length?`<label class="line">${esc(tr('Descentes en 3D'))}<input type="checkbox" id="relives" ${localStorage.relives==='0'?'':'checked'}></label><div id="picks"><small>${esc(tr('Le meilleur moment de chaque descente choisie, rejoué dans le décor du jeu. Trois au maximum. Gardez Skiomigo ouvert pendant leur création.'))}</small><p class="chips">${runs.map((d,i)=>`<button data-pick="${i}" aria-pressed="${picks.has(i)}">${esc(format('Descente %lld',i+1))} · ${speed(fastest(d))}</button>`).join('')}</p></div>`:'')+'<input id="photos" type="file" accept="image/*" multiple><p>Gardez cet écran ouvert. La création remplacera la vidéo précédente sur ce téléphone.</p><button class="primary" id="create">'+tr('Créer la vidéo')+'</button>');
 const wanted=$('#relives'),box=$('#picks');
 if(wanted){
  const show=()=>{box.hidden=!wanted.checked;localStorage.relives=wanted.checked?'1':'0'};
  wanted.onchange=show;show();
  box.onclick=e=>{
   const b=e.target.closest('[data-pick]');if(!b)return;
   const i=+b.dataset.pick;
   if(!picks.delete(i)&&picks.size<3)picks.add(i);
   b.setAttribute('aria-pressed',picks.has(i));
  };
 }
 $('#create').onclick=()=>createMovie(id,Array.from($('#photos').files).slice(0,16),wanted?.checked?[...picks].sort((a,b)=>a-b).map(i=>({...runs[i],seconds:picks.size>1?6:8})):[]);
}
function painter(canvas,tracks,images,id,clips=[]){
 const pts=tracks.flatMap(s=>s.points),title=station(tracks[0])?.name||'Skiomigo';
 const total=k=>tracks.reduce((v,s)=>v+s[k],0),peak=Math.max(...tracks.map(s=>s.max));
 const g=canvas.getContext('2d',{alpha:false}),lime='#e6ff29',green='#003723';
 function label(str,y,size,color='white'){
  g.font='italic 900 '+size+'px sans-serif';g.textAlign='center';g.fillStyle=color;g.fillText(str,540,y,960);
 }
 let a=90,b=-90,c=180,d=-180;
 for(let [x,y] of pts){a=Math.min(a,x);b=Math.max(b,x);c=Math.min(c,y);d=Math.max(d,y)}
 const cos=Math.cos((a+b)*Math.PI/360),scale=Math.min(900/Math.max(.001,(d-c)*cos),950/Math.max(.001,b-a));
 const xy=([x,y])=>[540+(y-(c+d)/2)*scale*cos,910-(x-(a+b)/2)*scale];
 function path(end,color){
  g.beginPath();g.strokeStyle=color;g.lineWidth=15;g.lineJoin=g.lineCap='round';
  const stride=Math.max(1,Math.floor(end/3000));
  for(let i=0;i<=end;i+=stride){
   if(!i||pts[i][4]-pts[i-stride][4]>stride*30000)g.moveTo(...xy(pts[i]));
   else g.lineTo(...xy(pts[i]));
  }
  g.stroke();
 }
 const filmed=clips.reduce((n,c)=>n+c.seconds,0),photoTime=Math.min(36,images.length*3,60-18-filmed),duration=Math.max(30,photoTime+24)+(filmed?Math.max(0,filmed-6):0);
 const drawn=duration-6-photoTime-filmed;
 for(const c of clips){const i=pts.findIndex(p=>p[4]>=c.start);c.at=photoTime+(i<0?1:i/pts.length)*drawn}
 clips.sort((a,b)=>a.at-b.at).forEach((c,i)=>{c.at+=clips.slice(0,i).reduce((n,x)=>n+x.seconds,0)});
 function paint(t){
  g.fillStyle=green;g.fillRect(0,0,1080,1920);
  if(t<photoTime){
   outingPhoto(g,images,t/photoTime);
   const shade=g.createLinearGradient(0,1100,0,1920);shade.addColorStop(0,'transparent');shade.addColorStop(1,green);
   g.fillStyle=shade;g.fillRect(0,1100,1080,820);label(title,1590,92);
  }else if(t<duration-6){
   // Le tracé s'arrête au départ de l'extrait en 3D, puis reprend.
   const clip=clips.find(c=>t>=c.at&&t<c.at+c.seconds);
   for(const c of clips)if(c!==clip&&!c.video.paused)c.video.pause();
   if(clip){
    if(clip.video.paused&&!clip.video.ended)clip.video.play().catch(()=>{});
    g.drawImage(clip.video,0,0,1080,1920);return;
   }
   const past=clips.reduce((n,c)=>n+(t>=c.at?c.seconds:0),0),i=Math.min(pts.length-1,Math.floor((t-photoTime-past)/drawn*pts.length));
   label(title,220,90);label(date(id),315,45,lime);
   path(pts.length-1,'#589278');path(i,lime);
   const p=pts[i];g.beginPath();g.arc(...xy(p),23,0,2*Math.PI);g.fillStyle='white';g.fill();
   label(speed(p[3])+'  ·  '+round(p[2])+' m',1590,80);
  }else{
   label(title,400,115);label(date(id),515,49);label(total('runs')+' '+tr('descentes'),800,100,lime);
   label('↓ '+round(total('drop'))+' m',1020,124,lime);label(km(total('distance')),1230,100);label(speed(peak),1440,100);
   g.font='500 28px sans-serif';g.fillStyle='white';
   ['© OpenStreetMap contributors (ODbL) · OpenSkiData / OpenSkiMap.org','Skimap.org · Who’s On First · © Mapterhorn','openstreetmap.org/copyright'].forEach((c,i)=>g.fillText(c,540,1600+i*40,1000));
  }
  label('Skiomigo',1800,68,lime);
 }
 return {duration,paint};
}
async function createMovie(id,files,relives=[]){
 let stream,recorder,aborted=false,failed=false,writing=Promise.resolve(),first=true;
 const images=[],clips=[];
 rendering=true;
 cancelStory=()=>{aborted=true};
 overlay.innerHTML='<div class="sheet"><h2>Skiomigo</h2><p id="progress">…</p><button id="cancel">'+tr('Annuler')+'</button></div>';
 $('#cancel').onclick=cancelStory;
 try{
  const tracks=sessions.filter(s=>day(s.id)===day(id)).reverse().map(s=>JSON.parse(Device.track(s.id,true))).filter(s=>s?.points?.length);
  for(const file of files){
   if(aborted)throw Error();
   images.push(await outingBitmap(file));
  }
  if(relives.length){
   // Les images en 3D d'abord : le jeu s'ouvre, tourne les extraits, puis rend la main.
   const back=new Promise(resolve=>{filming=resolve});
   Device.play(reliveOrder(relives,true));
   const films=await back;
   if(!films){aborted=true;throw Error()}
   for(const f of films){
    const video=document.createElement('video');
    video.muted=true;video.playsInline=true;video.preload='auto';
    video.src=URL.createObjectURL(await (await fetch('film'+f.file+'.mp4')).blob());
    clips.push({video,start:f.start,seconds:f.seconds});
    await new Promise((resolve,reject)=>{video.oncanplaythrough=resolve;video.onerror=reject;setTimeout(reject,15000)});
   }
   while(document.hidden)await new Promise(resolve=>setTimeout(resolve,100));
  }
  const canvas=document.createElement('canvas');canvas.width=1080;canvas.height=1920;
  const {paint,duration}=painter(canvas,tracks,images,id,clips);
  paint(0);
  const mimeType=['video/mp4;codecs=avc1.42E028','video/webm;codecs=vp8','video/webm'].find(m=>MediaRecorder.isTypeSupported(m));
  if(!mimeType)throw Error();
  stream=canvas.captureStream(24);
  recorder=new MediaRecorder(stream,{mimeType,videoBitsPerSecond:5500000});
  recorder.ondataavailable=({data})=>{
   writing=writing.then(async()=>{
    for(let i=0;i<data.size&&!aborted;i+=65536){
     const chunk=new Uint8Array(await data.slice(i,i+65536).arrayBuffer());
     let str='';
     for(let j=0;j<chunk.length;j+=8192)str+=String.fromCharCode(...chunk.subarray(j,j+8192));
     if(!Device.videoChunk(btoa(str),!first))throw Error();
     first=false;
    }
   }).catch(()=>{failed=true});
  };
  recorder.onerror=()=>{failed=true};
  const stopped=new Promise(resolve=>recorder.onstop=resolve);
  recorder.start(1000);
  const start=performance.now();
  while(!failed&&!aborted){
   const t=(performance.now()-start)/1000;
   if(t>=duration)break;
   if(document.hidden){aborted=true;break}
   paint(t);$('#progress').textContent=round(t/duration*100)+' %';
   await new Promise(resolve=>setTimeout(resolve,42));
  }
  if(recorder.state!=='inactive')recorder.stop();
  await stopped;await writing;
  if(failed||first||aborted||!Device.finishMovie(mimeType.startsWith('video/mp4')))throw Error();
  lastMovie();
 }catch(e){
  if(aborted)closeSheet();
  else sheet('Vidéo','Création impossible. Vérifiez le stockage, les photos et la compatibilité vidéo de votre WebView Android.');
 }finally{
  aborted=true;
  if(recorder?.state==='recording')recorder.stop();
  stream?.getTracks().forEach(t=>t.stop());
  images.forEach(i=>i.close());clips.forEach(c=>{c.video.pause();URL.revokeObjectURL(c.video.src)});filming=null;Device.cancelMovie();rendering=false;
 }
}
