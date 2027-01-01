'use strict';
// Alpsmigo · core/outings/android. GPS samples: [lat, lon, elevation, m/s, epoch ms].
function outingStep(points,i,elapsed,rate){
 while(i<points.length-1){
  const speed=rate(i);
  if(!(speed>0))break;
  const delta=Math.min(30000,Math.max(0,points[i+1][4]-points[i][4]))/speed;
  if(elapsed<delta)break;
  elapsed-=delta;i++;
 }
 return [i,elapsed];
}

function outingBitmap(file){
 return createImageBitmap(file,{resizeWidth:900,resizeQuality:'high'});
}

function outingPhoto(g,images,progress){
 if(!images.length)return;
   const idx=Math.max(0,Math.min(.999999,progress))*images.length,img=images[Math.floor(idx)];
   const z=Math.max(1080/img.width,1920/img.height)*(1+.06*(idx%1));
   g.drawImage(img,(1080-img.width*z)/2,(1920-img.height*z)/2,img.width*z,img.height*z);
}

function outingMap(canvas,track,bounds,initial,locate,drawLayer=()=>{},pick=()=>{}){
 const ctx=canvas.getContext('2d');
 let lat=0,lon=0,scale=1,zoom=1,w,h,marker=initial;
 let a=90,b=-90,c=180,d=-180;
 if(track){
  for(const [x,y] of track){a=Math.min(a,x);b=Math.max(b,x);c=Math.min(c,y);d=Math.max(d,y)}
  marker=track[0];
 }else ({minLat:a,maxLat:b,minLon:c,maxLon:d}=bounds);
 const cos=Math.cos((a+b)*Math.PI/360);
 function fit(){
  lat=(a+b)/2;lon=(c+d)/2;zoom=1;
  scale=Math.min(w*.89/Math.max(.002,(d-c)*cos),h*.68/Math.max(.002,b-a));
 }
 const X=x=>w/2+(x-lon)*cos*scale*zoom,Y=y=>h/2-(y-lat)*scale*zoom;
 function draw(){
  ctx.fillStyle='#e7eff9';ctx.fillRect(0,0,w,h);
  ctx.lineJoin=ctx.lineCap='round';
  drawLayer({ctx,X,Y,w,h,zoom});
  if(track){
   ctx.beginPath();let last=0;
   for(let [x,y,,,t] of track){if(t-last>30000)ctx.moveTo(X(y),Y(x));else ctx.lineTo(X(y),Y(x));last=t}
   ctx.strokeStyle='#003723';ctx.lineWidth=6;ctx.stroke();ctx.strokeStyle='#e6ff29';ctx.lineWidth=3;ctx.stroke();
  }
  if(marker){
   ctx.beginPath();ctx.arc(X(marker[1]),Y(marker[0]),8,0,Math.PI*2);
   ctx.fillStyle='#003723';ctx.fill();ctx.strokeStyle='white';ctx.lineWidth=3;ctx.stroke();
  }
 }
 function resize(){
  w=canvas.clientWidth;h=canvas.clientHeight;
  const r=Math.min(devicePixelRatio,3);
  canvas.width=w*r;canvas.height=h*r;ctx.scale(r,r);fit();draw();
 }
 resize();
 function magnify(ratio,x=w/2,y=h/2){
  let before=zoom;zoom=Math.max(.5,Math.min(150,zoom*ratio));
  lon+=(x-w/2)*(1/before-1/zoom)/scale/cos;lat-=(y-h/2)*(1/before-1/zoom)/scale;draw();
 }
 const touches=new Map();
 let tap;
 function gesture(){
  let [u,v=u]=touches.values();
  return [(u[0]+v[0])/2,(u[1]+v[1])/2,Math.hypot(u[0]-v[0],u[1]-v[1])];
 }
 canvas.onpointerdown=e=>{
  canvas.setPointerCapture(e.pointerId);touches.set(e.pointerId,[e.offsetX,e.offsetY]);tap=touches.size===1?[e.offsetX,e.offsetY]:null;
 };
 canvas.onpointermove=e=>{
  if(!touches.has(e.pointerId))return;
  let [x,y,r]=gesture();touches.set(e.pointerId,[e.offsetX,e.offsetY]);
  let [u,v,s]=gesture();
  if(tap&&Math.hypot(tap[0]-u,tap[1]-v)>5)tap=null;
  lon-=(u-x)/scale/zoom/cos;lat+=(v-y)/scale/zoom;
  if(r&&s)magnify(s/r,u,v);else draw();
 };
 canvas.onpointercancel=e=>touches.delete(e.pointerId);
 canvas.onpointerup=e=>{touches.delete(e.pointerId);if(tap)pick(...tap,X,Y);tap=null};
 canvas.onwheel=e=>{e.preventDefault();magnify(e.deltaY<0?1.4:.71,e.offsetX,e.offsetY)};
 return {resize,draw,mark(p){marker=p;draw()},action(key){
  // Cadrer un tracé : {minLat,maxLat,minLon,maxLon}, dans la moitié haute laissée libre par la fiche.
  if(key?.minLat!==undefined){
   const tall=Math.max(.0018,key.maxLat-key.minLat),wide=Math.max(.0018,(key.maxLon-key.minLon)*cos);
   zoom=Math.max(.5,Math.min(150,Math.min(w*.72/wide,h*.42/tall)/scale));
   lat=(key.minLat+key.maxLat)/2-h*.05/scale/zoom;lon=(key.minLon+key.maxLon)/2;draw();
  }
  if(key==='plus')magnify(1.7);
  if(key==='minus')magnify(1/1.7);
  if(key==='center'){
   if(!marker){locate();return}
   lat=marker[0];lon=marker[1];zoom=Math.max(3,zoom);draw();
  }
 }};
}
