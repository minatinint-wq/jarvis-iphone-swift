'use strict';
// A short-lived desktop-only capability, delivered through the paired TLS channel.
// No pairing secrets, filesystem routes or conversation endpoints are exposed here.
const https=require('node:https'),os=require('node:os'),crypto=require('node:crypto');
const {getTLS72}=require('./desktop_tls72.cjs');
function privateIPv4(value){
 const p=String(value).replace(/^::ffff:/,'').split('.');
 if(p.length!==4||p.some(x=>!/^\d{1,3}$/.test(x)||Number(x)>255))return false;
 const [a,b]=p.map(Number);return a===10||(a===172&&b>=16&&b<=31)||(a===192&&b===168)||a===127;
}
function addresses(){return [...new Set(Object.values(os.networkInterfaces()).flat().filter(x=>x&&x.family==='IPv4'&&!x.internal&&privateIPv4(x.address)).map(x=>x.address))].slice(0,4);}
class DesktopLAN72{
 constructor({host='0.0.0.0',port=9898,ips=addresses,clock=Date.now}={}){
  this.host=host;this.port=port;this.ips=ips;this.clock=clock;this.leases=new Map();this.started=null;
  this.server=null;
 }
 async start(){
  this.started??=getTLS72().then(tls=>new Promise((resolve,reject)=>{
   this.pin=tls.pin;
   this.server=https.createServer({key:tls.key,cert:tls.cert,minVersion:'TLSv1.2'},(req,res)=>this.handle(req,res).catch(()=>{if(!res.headersSent)res.writeHead(503);res.end();}));
   this.server.keepAliveTimeout=5000;this.server.headersTimeout=6000;this.server.requestTimeout=6000;
   const fail=error=>{this.server.removeListener('listening',ready);reject(error);};
   const ready=()=>{this.server.removeListener('error',fail);this.port=this.server.address().port;resolve();};
   this.server.once('error',fail);this.server.once('listening',ready);this.server.listen(this.port,this.host);
  }));
  return this.started;
 }
 valid(lease){return this.leases.get(lease.token)===lease&&!lease.owner.closed&&lease.owner.nativeAssistant===true&&lease.owner.installationId===lease.installation&&lease.owner.desktop===lease.desktop&&this.clock()-lease.last<20000;}
 sweep(){for(const [token,lease] of this.leases)if(!this.valid(lease))this.leases.delete(token);}
 async offer(owner){
  if(owner.closed||!owner.nativeAssistant||!owner.installationId||!owner.desktop)return null;
  await this.start();this.sweep();
  let lease=[...this.leases.values()].find(x=>x.owner===owner&&x.desktop===owner.desktop);
  if(!lease){
   if(this.leases.size>=4)return null;
   lease={token:crypto.randomBytes(32).toString('base64url'),owner,installation:owner.installationId,desktop:owner.desktop,last:this.clock(),requests:new Map(),frameBusy:false,samples:[],frames:0};
   this.leases.set(lease.token,lease);
  }
  lease.last=this.clock();
  return {protocol:72,urls:this.ips().filter(privateIPv4).map(ip=>`https://${ip}:${this.port}/desktop72`),token:lease.token,certificateSHA256:this.pin};
 }
 revoke(owner){for(const [token,lease] of this.leases)if(lease.owner===owner)this.leases.delete(token);}
 async handle(req,res){
  res.setHeader('Cache-Control','no-store');res.setHeader('X-Content-Type-Options','nosniff');
  res.setHeader('Referrer-Policy','no-referrer');
  req.socket.setNoDelay(true);
  const token=/^Bearer ([A-Za-z0-9_-]{43})$/.exec(req.headers.authorization||'')?.[1];
  const lease=token&&this.leases.get(token);
  if(!privateIPv4(req.socket.remoteAddress)||req.headers.origin||req.headers['sec-fetch-site']==='cross-site'||!lease||!this.valid(lease)){
   res.writeHead(401);res.end();return;
  }
  lease.last=this.clock();
  if(req.url==='/desktop72/ping'&&req.method==='GET'){res.setHeader('Content-Type','application/json');res.end('{"ok":true,"protocol":72}');return;}
  if(req.url==='/desktop72/frame'&&req.method==='GET'){
   if(lease.frameBusy){res.writeHead(429);res.end();return;}
   lease.frameBusy=true;
   const requestMS=Number(req.headers['x-jarvis-client-request-ms']),decodeMS=Number(req.headers['x-jarvis-client-decode-ms']);
   if(Number.isFinite(requestMS)&&requestMS>=0&&requestMS<10000&&Number.isFinite(decodeMS)&&decodeMS>=0&&decodeMS<10000){lease.samples.push({requestMS,decodeMS});if(lease.samples.length>64)lease.samples.shift();}
   try{
    const frame=await lease.desktop.request({action:'frame',profile72:true});
    if(res.destroyed)return;
    if(!this.valid(lease)){res.writeHead(401);res.end();return;}
    if(!frame.ok||!frame.image)throw Error('Frame unavailable');
    const image=Buffer.from(frame.image,'base64');if(!image.length||image.length>240000)throw Error('Frame limit');
    for(const [key,value] of Object.entries({Sequence:frame.sequence,Width:frame.width,Height:frame.height,CaptureMs:frame.captureMs72||0,EncodeMs:frame.encodeMs72||0,FocusKnown:frame.focusKnown?1:0,FocusEditable:frame.focusEditable?1:0}))res.setHeader('X-Jarvis-'+key,String(value));
    if(typeof frame.focusToken==='string'&&/^[0-9a-f-]{36}$/i.test(frame.focusToken))res.setHeader('X-Jarvis-FocusToken',frame.focusToken);
    lease.frames++;res.setHeader('Content-Type','image/jpeg');res.setHeader('Content-Length',image.length);res.end(image);
   }finally{lease.frameBusy=false;}
   return;
  }
  if(req.url==='/desktop72/input'&&req.method==='POST'){
   const chunks=[];let length=0;for await(const part of req){length+=part.length;if(length>4096){res.writeHead(413);res.end();return;}chunks.push(part);}
   let job;try{job=JSON.parse(Buffer.concat(chunks).toString('utf8'));}catch{res.writeHead(400);res.end();return;}
   if(!job||typeof job.requestId!=='string'||!/^[0-9a-f-]{36}$/i.test(job.requestId)||!['click','scroll','key','text'].includes(job.action)){res.writeHead(400);res.end();return;}
   let work=lease.requests.get(job.requestId);
   if(!work){
    if(lease.requests.size>=128)lease.requests.delete(lease.requests.keys().next().value);
    const safe={action:job.action,sequence:job.sequence,x:job.x,y:job.y,delta:job.delta,key:job.key,text:job.text,focusToken:job.focusToken,recentFrame72:true};
    work=lease.desktop.request(safe).catch(()=>({ok:false,message:'Não confirmei o comando. Não foi repetido.'}));lease.requests.set(job.requestId,work);
   }
   const result=await work;
   if(res.destroyed)return;
   if(!this.valid(lease)){res.writeHead(401);res.end();return;}
   res.setHeader('Content-Type','application/json');res.end(JSON.stringify({requestId:job.requestId,...result}));return;
  }
  res.writeHead(404);res.end();
 }
 metrics(owner){
  const lease=[...this.leases.values()].find(x=>x.owner===owner&&this.valid(x));if(!lease)return {active:false};
  const percentile=(key,p)=>{const values=lease.samples.map(x=>x[key]).sort((a,b)=>a-b);return values.length?values[Math.ceil((values.length-1)*p)]:null;};
  return {active:true,frames:lease.frames,samples:lease.samples.length,requestP50MS:percentile('requestMS',.5),requestP95MS:percentile('requestMS',.95),decodeP95MS:percentile('decodeMS',.95),scope:'Client request round trip and JPEG decode; not photon-to-photon headset latency'};
 }
 async close(){this.leases.clear();if(this.server?.listening)await new Promise(resolve=>{this.server.close(resolve);this.server.closeIdleConnections();});}
}
let shared;
function getDesktopLAN72(){return shared??=new DesktopLAN72();}
module.exports={DesktopLAN72,getDesktopLAN72,privateIPv4};
