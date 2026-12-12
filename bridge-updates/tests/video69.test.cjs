const {test}=require('node:test');
const assert=require('node:assert/strict');
const {Video69,intent}=require('../server/video69.cjs');
const owner='7dcc1569-1111-4333-8999-abcdef012345';
test('Portuguese video aliases preserve the creative prompt',()=>{
  for(const text of ['Jarvis, cria um vídeo de um robô andando','gere vídeo: um robô andando','faz um video com um robô andando'])assert.equal(intent(text).prompt,'um robô andando');
  for(const text of ['abrir video no youtube','ligue a luz','não crie um vídeo','identifique o carro'])assert.equal(intent(text),null);
});
test('video transfer is scoped to the paired native installation',async()=>{
  const sent=[],calls=[];const s={nativeAssistant:true,installationId:owner,send:v=>sent.push(v)};
  const video=new Video69(s,{call:async value=>{calls.push(value);return {ok:true,id:value.job_id,part:'AA==',offset:0,total:1000,sha256:'a'.repeat(64)}}});
  await video.request({action:'chunk',id:owner,offset:0});
  assert.equal(calls[0].owner,owner);assert.equal(sent[0].kind,'video-part69');
  await video.request({action:'chunk',id:'../../private',offset:0});
  await video.request({action:'chunk',id:owner,offset:1});
  assert.equal(calls.length,1);
  video.close();await video.request({action:'chunk',id:owner,offset:0});assert.equal(calls.length,1);
});
test('reconnection reports durable jobs and never submits them again',async()=>{
  const calls=[],sent=[];const v=new Video69({nativeAssistant:true,installationId:owner,send:x=>sent.push(x)},{call:async p=>{calls.push(p);return {jobs:[{id:owner,stage:'rendering',label:'Renderizando',step:4,eta_seconds:1200}]}}});
  await v.poll();await v.poll();assert.equal(calls.every(x=>x.action==='list'),true);assert.equal(sent.length,1);
});
test('missing installation cannot generate or retrieve a video',async()=>{
  let calls=0;const v=new Video69({nativeAssistant:true,installationId:null},{call:async()=>{calls++;return {}}});
  assert.equal(await v.turn('cria um vídeo de um carro andando'),false);await v.poll();assert.equal(calls,0);
});
