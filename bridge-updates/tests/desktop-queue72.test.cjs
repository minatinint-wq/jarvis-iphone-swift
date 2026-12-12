'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {EventEmitter}=require('node:events'),{PassThrough,Writable}=require('node:stream');
const {Desktop}=require('../server/desktop.cjs');
function fixture(){
 const sent=[],child=new EventEmitter();child.stdout=new PassThrough();child.stdin=new Writable({write(b,e,done){sent.push(JSON.parse(b.toString()));done();}});child.kill=()=>{};
 const desktop=new Desktop({spawnChild:()=>child});
 const reply=()=>child.stdout.write('{"ok":true}\n');
 return {sent,child,desktop,reply};
}
test('Control input gets the next worker slot before a queued frame and remains in order',async()=>{
 const f=fixture();try{
  const first=f.desktop.request({action:'frame'}),next=f.desktop.request({action:'frame'}),click=f.desktop.request({action:'click',requestId:'one'}),key=f.desktop.request({action:'key',key:'enter'});
  f.reply();await first;assert.equal(f.sent[1].action,'click');
  f.reply();await click;assert.equal(f.sent[2].action,'key');
  f.reply();await key;assert.equal(f.sent[3].action,'frame');
  f.reply();await next;
 }finally{f.desktop.stop();}
});
test('Disconnect rejects both pending and queued work; duplicate frame backlog is bounded',async()=>{
 const f=fixture();const a=f.desktop.request({action:'frame'}),b=f.desktop.request({action:'frame'});
 const settled=Promise.allSettled([a,b]);await assert.rejects(f.desktop.request({action:'frame'}));
 f.desktop.stop();assert.deepEqual((await settled).map(x=>x.status),['rejected','rejected']);assert.equal(f.sent.length,1);
});
