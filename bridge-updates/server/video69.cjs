'use strict';
const {spawn}=require('node:child_process');
const path=require('node:path');
const layout=require('./layout.cjs');
const UUID=/^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i;
function rpc(payload){
  return new Promise((resolve,reject)=>{
    const child=spawn(layout.python,['-u',path.join(__dirname,'video_jobs69.py')],{
      windowsHide:true,stdio:['pipe','pipe','ignore'],env:{...process.env,PYTHONUTF8:'1'}});
    let out='',ended=false;
    const finish=(error,value)=>{if(ended)return;ended=true;clearTimeout(timer);error?reject(error):resolve(value);};
    const timer=setTimeout(()=>{child.kill();finish(Error('VIDEO_TIMEOUT'));},45000);
    child.stdout.on('data',b=>{out+=b.toString('utf8');if(out.length>400000){child.kill();finish(Error('VIDEO_TOO_LARGE'));}});
    child.on('error',()=>finish(Error('VIDEO_WORKER_UNAVAILABLE')));
    child.on('close',()=>{try{const value=JSON.parse(out);if(!value.ok)throw Error(value.error);finish(null,value);}catch(error){finish(Error(/^[A-Z_]+$/.test(error.message)?error.message:'VIDEO_RESPONSE_INVALID'));}});
    child.stdin.on('error',()=>{});child.stdin.end(JSON.stringify(payload));
  });
}
function intent(text){
  const s=String(text||'').trim().replace(/^(?:(?:oi|ei)[, ]+)?jarvis[, ]+/iu,'');
  if(/^status do v[ií]deo[.!?]*$/iu.test(s))return {action:'latest'};
  if(/^(?:como (?:esta|está|ta|tá)|qual (?:o )?(?:status|progresso)|quanto (?:tempo )?falta|ver|mostrar|mostre) (?:o |do |para o )?(?:meu )?v[ií]deo[.!?]*$/iu.test(s))return {action:'latest'};
  const match=/^(?:gera|gere|gerar|cria|crie|criar|faz|faça|faca|fazer)\s+(?:um\s+)?v[ií]deo(?:\s+(?:de|sobre|com|mostrando))?\s*[:,-]?\s*(.*)$/iu.exec(s);
  if(match)return {action:'submit',prompt:match[1].trim()};
  return null;
}
function safeOwner(session){return session.nativeAssistant&&typeof session.installationId==='string'&&UUID.test(session.installationId)?session.installationId:null;}
function failure(code){return ({QUEUE_FULL:'Há três vídeos na fila. Espere um terminar.',PROMPT_INVALID:'Descreva a cena que quer no vídeo.',FREE_GPU_QUOTA_LOW:'A cota gratuita de GPU está baixa. Não ativei cobrança.',DISABLE_PAID_SCALING_FIRST:'O Kaggle está com cobrança extra ligada. Desative para usar somente a cota gratuita.',KAGGLE_AUTH_REQUIRED:'Conecte a conta Kaggle no PC para gerar vídeos.',GPU_RENDER_FAILED:'A GPU não concluiu o vídeo. O pedido não foi repetido.'})[code]||'O serviço de vídeo não confirmou o pedido. Consulte o status antes de reenviar.';}
class Video69 {
  constructor(session,{call=rpc}={}){this.session=session;this.call=call;this.owner=safeOwner(session);this.closed=false;this.polling=false;this.last=new Map();}
  async turn(value){
    const plan=intent(value);if(!plan||!this.owner)return false;
    let text;
    try{
      if(plan.action==='submit'){
        const value=await this.call({action:'submit',owner:this.owner,prompt:plan.prompt,request_id:require('node:crypto').randomUUID()});
        this.sendJob(value.job);
        text='Vídeo na fila de qualidade alta. Vou mostrar o tempo estimado após os primeiros passos da GPU e salvar o resultado no iPhone.';
      }else{
        const value=await this.call({action:'list',owner:this.owner});
        for(const job of value.jobs)this.sendJob(job);
        const job=value.jobs[0];text=job?job.label+(job.eta_seconds>0?`. Renderização: aproximadamente ${Math.max(1,Math.ceil(job.eta_seconds/60))} minutos; depois finalizo o arquivo.`:'. Ainda não há uma estimativa confiável.'):'Você ainda não pediu um vídeo neste iPhone.';
      }
    }catch(error){text=failure(error.message);}
    if(!this.closed){this.session.send({type:'transcript',role:'assistant',text});this.session.speakHandset(text);}
    return true;
  }
  sendJob(job){if(!this.closed)this.session.send({type:'input-status',phase:'video69',job});}
  start(){
    if(this.owner)this.call({action:'recover',owner:this.owner}).catch(()=>{});
    this.poll();this.timer=setInterval(()=>this.poll(),20000);this.timer.unref?.();
  }
  async poll(){
    if(this.closed||this.polling||!this.owner)return;
    this.polling=true;
    try{const {jobs}=await this.call({action:'list',owner:this.owner});for(const job of jobs){const key=JSON.stringify(job);if(this.last.get(job.id)!==key){this.last.set(job.id,key);this.sendJob(job);}}}catch{}
    finally{this.polling=false;}
  }
  async request(job){
    if(this.closed||!this.owner||!job||job.action!=='chunk'||!UUID.test(String(job.id))||!Number.isSafeInteger(job.offset)||job.offset<0||job.offset%192000)return;
    if(this.chunkBusy)return;
    this.chunkBusy=true;
    try{
      const result=await this.call({action:'chunk',owner:this.owner,job_id:job.id,offset:job.offset});
      if(!this.closed)this.session.send({type:'display',kind:'video-part69',...result});
    }catch(error){if(!this.closed)this.session.send({type:'input-status',phase:'video69-transfer',id:job.id,error:failure(error.message)});}
    finally{this.chunkBusy=false;}
  }
  close(){this.closed=true;clearInterval(this.timer);}
}
module.exports={Video69,intent,rpc,failure};
