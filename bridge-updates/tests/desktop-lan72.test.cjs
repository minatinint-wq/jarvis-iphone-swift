'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {DesktopLAN72,privateIPv4}=require('../server/desktop72.cjs');
const https=require('node:https');
const {getTLS72}=require('../server/desktop_tls72.cjs');
async function fetch(url,options={}){
 const tls=await getTLS72();
 return new Promise((resolve,reject)=>{
  const req=https.request(url,{method:options.method||'GET',headers:options.headers,ca:tls.cert},res=>{
   const chunks=[];res.on('data',part=>chunks.push(part));res.on('end',()=>{
    const data=Buffer.concat(chunks);resolve({status:res.statusCode,headers:{get:key=>res.headers[key.toLowerCase()]||null},json:async()=>JSON.parse(data.toString()),arrayBuffer:async()=>data});
   });
  });req.on('error',reject);if(options.body)req.write(options.body);req.end();
 });
}
async function fixture(){
 let now=1000;const jobs=[];
 const desktop={request:async job=>{jobs.push(job);return job.action==='frame'?{ok:true,image:Buffer.from([255,216,255,217]).toString('base64'),sequence:1,width:1280,height:720,captureMs72:12,encodeMs72:3}:{ok:true,applied:true,sequence:1};}};
 const owner={nativeAssistant:true,installationId:'10000000-0000-4000-8000-000000000001',desktop,closed:false};
 const server=new DesktopLAN72({host:'127.0.0.1',port:0,ips:()=>['127.0.0.1'],clock:()=>now});
 const offer=await server.offer(owner),base=offer.urls[0],headers={Authorization:'Bearer '+offer.token};
 return {server,owner,offer,base,headers,jobs,tick:n=>now+=n};
}
test('LAN capability requires pairing and rejects public IPs, missing tokens and browser origins',async()=>{
 for(const ip of ['8.8.8.8','192.168.1.256','172.32.0.1','10.1.1.1.example'])assert.equal(privateIPv4(ip),false);
 for(const ip of ['127.0.0.1','192.168.15.3','172.16.0.1','::ffff:10.0.0.1'])assert.equal(privateIPv4(ip),true);
 const f=await fixture();try{
  assert.equal(await f.server.offer({...f.owner,nativeAssistant:false}),null);
  assert.equal((await fetch(f.base+'/ping')).status,401);
  assert.equal((await fetch(f.base+'/ping',{headers:{...f.headers,Origin:'https://example.com'}})).status,401);
  assert.deepEqual(await (await fetch(f.base+'/ping',{headers:f.headers})).json(),{ok:true,protocol:72});
 }finally{await f.server.close();}
});
test('LAN returns bounded binary frames and exactly-once allowed input without relaying desktop data to the cloud',async()=>{
 const f=await fixture();try{
  const frame=await fetch(f.base+'/frame',{headers:f.headers});assert.equal(frame.headers.get('content-type'),'image/jpeg');
  assert.equal(frame.headers.get('x-jarvis-sequence'),'1');assert.equal((await frame.arrayBuffer()).byteLength,4);
  const job={requestId:'20000000-0000-4000-8000-000000000002',action:'text',sequence:1,text:'olá'};
  for(let i=0;i<2;i++){const r=await fetch(f.base+'/input',{method:'POST',headers:f.headers,body:JSON.stringify(job)});assert.equal((await r.json()).ok,true);}
  assert.equal(f.jobs.filter(j=>j.action==='text').length,1);assert.equal(f.jobs[1].text,'olá');assert.equal(f.jobs[1].recentFrame72,true);
  const bad=await fetch(f.base+'/input',{method:'POST',headers:f.headers,body:JSON.stringify({...job,action:'shell'})});assert.equal(bad.status,400);
  assert.equal((await fetch(f.base+'/api/command',{method:'POST',headers:f.headers,body:'{}'})).status,404);
 }finally{await f.server.close();}
});
test('Expired, closed, replaced and revoked desktop leases lose access',async()=>{
 for(const change of ['expired','closed','replaced','revoked']){
  const f=await fixture();try{
   if(change==='expired')f.tick(20001);
   if(change==='closed')f.owner.closed=true;
   if(change==='replaced')f.owner.installationId='another-installation';
   if(change==='revoked')f.server.revoke(f.owner);
   assert.equal((await fetch(f.base+'/ping',{headers:f.headers})).status,401,change);
  }finally{await f.server.close();}
 }
});
