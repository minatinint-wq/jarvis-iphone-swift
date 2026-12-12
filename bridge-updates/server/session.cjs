'use strict';
// Native phones have their own conversation. The web console can still mirror the desktop.
const {FishSpeech,FISH_VOICE,mobileSynthesis,synthesize}=require('./fish.cjs');
const {Handset}=require('./handset.cjs');
const {getAsr,warmupAsr}=require('./asr.cjs');
const CORE='http://127.0.0.1:9884';
const sleep=ms=>new Promise(resolve=>setTimeout(resolve,ms));
async function request(path,body,fetcher=fetch){
  if(!['/api/state','/api/command','/screen.png','/api/vision/capabilities','/api/generated-image'].includes(path))throw Error('Rota local inválida.');
  const response=await fetcher(CORE+path,{method:body?'POST':'GET',headers:{'Content-Type':'application/json','X-Jarvis-Lab':'1',Origin:CORE},body:body?JSON.stringify(body):undefined,redirect:'error',signal:AbortSignal.timeout(body?30000:8000)});
  if(path==='/screen.png'||path==='/api/generated-image'){if(!response.ok)throw Error('Visor indisponível.');const b=Buffer.from(await response.arrayBuffer());if(b.length>(path==='/screen.png'?350000:1048576))throw Error('Visor acima do limite.');return b;}
  let value;try{value=await response.json();}catch{throw Error('O Jarvis 9884 não retornou uma resposta válida.');}
  if(!response.ok||value.ok===false)throw Error(typeof value.error==='string'?value.error:'O Jarvis não aceitou o pedido.');
  if(path==='/api/state'&&value.app_id!=='jarvis-mask-simulator')throw Error('O serviço na porta 9884 não é o Jarvis multifunção.');return value;
}
function additions(before,after){
  const a=before||[],b=after||[];
  for(let size=Math.min(a.length,b.length);size>0;size--)if(JSON.stringify(a.slice(-size))===JSON.stringify(b.slice(0,size)))return b.slice(size);
  return JSON.stringify(a)===JSON.stringify(b)?[]:b;
}
function resultText(before,state){
  const changed=additions(before.chat,state.chat),answer=changed.filter(row=>row.role!=='user'&&typeof row.text==='string').map(row=>row.text).join('\n');
  const reading=state.email?.reading,previous=before.email?.reading;
  if(reading&&reading.request_epoch===state.request_epoch&&typeof reading.text==='string'&&(reading.request_epoch!==previous?.request_epoch||reading.checked_at!==previous?.checked_at))return reading.text;
  if(state.screen==='email'&&state.email?.last_checked!==before.email?.last_checked&&changed.some(row=>row.role==='user')){
    const rows=state.email?.rows||[];
    return rows.length?rows.slice(0,3).map(row=>'De '+(row.sender||'remetente não informado')+'. Assunto: '+(row.subject||'sem assunto')+'.').join(' '):answer||state.text;
  }
  if(state.screen==='social'&&state.social?.scope==='requested-messages'&&state.social.text&&state.social.text!==before.social?.text)return state.social.text;
  if(answer)return answer;
  if(state.text!==before.text&&!state.ai_pending&&!/Aguardando|Processando|Consultando|Buscando/i.test(state.text||''))return state.text;
  return '';
}
class RemoteSession{
  async desktopWindow(job){
    if(this.closed||!this.nativeAssistant||!this.installationId||!job||typeof job.requestId!=='string'||!/^[0-9a-f-]{36}$/i.test(job.requestId))return;
    this.desktopSeen??=new Set();
    if(this.desktopSeen.has(job.requestId))return;
    this.desktopSeen.add(job.requestId);
    if(this.desktopSeen.size>128)this.desktopSeen.delete(this.desktopSeen.values().next().value);
    if(job.action==='stop'){this.desktopLAN72?.revoke(this);this.desktop?.stop();this.desktop=null;return;}
    if(!['frame','click','scroll','key','text'].includes(job.action))return;
    this.desktop??=new (require('./desktop.cjs').Desktop)();
    const desktop=this.desktop,installation=this.installationId;
    try{
      const result=await desktop.request({action:job.action,sequence:job.sequence,x:job.x,y:job.y,delta:job.delta,key:job.key,text:job.text,focusToken:job.focusToken,profile72:job.protocol72===true,recentFrame72:job.protocol72===true});
      if(job.action==='frame'&&job.protocol72===true&&!this.closed){
        try{this.desktopLAN72??=require('./desktop72.cjs').getDesktopLAN72();result.transport72=await this.desktopLAN72.offer(this);}catch{}
      }
      if(!this.closed&&this.desktop===desktop&&this.installationId===installation)this.send({type:'input-status',phase:'desktop',requestId:job.requestId,...result});
    }catch(error){if(!this.closed)this.send({type:'input-status',phase:'desktop',requestId:job.requestId,ok:false,message:error.message});}
  }
  constructor(id,keys,emit,audio,{call=request,delay=sleep,transcribe=pcm=>getAsr().transcribe(pcm),handsetFactory=()=>new Handset()}={}){
    this.handsetFactory=handsetFactory;
    this.id=id;this.keys=keys;this.emit=emit;this.audio=audio;this.call=call;this.delay=delay;this.closed=false;this.muted=false;this.busy=false;this.generation=0;
    this.transcribe=transcribe;this.preRoll=[];this.utterance=null;this.transcribing=false;this.receivedFrames=0;
    this.fish=new FishSpeech({synth:(...args)=>(this.nativeAssistant?mobileSynthesis:synthesize)(...args),key:()=>keys.fish,audio:pcm=>{if(!this.closed&&!this.muted)this.audio(pcm);},error:text=>this.send({type:'voice-error',text}),done:()=>this.send({type:'turn-complete'})});
  }
  send(value){if(!this.closed)this.emit({...value,sessionId:this.id});}
  configureHandset(message){
    this.nativeAssistant=message.nativeAssistant===true;
    this.handsetActions=message.handsetActions===true;
    const uuid=typeof message.installationId==='string'?message.installationId.toLowerCase():'';
    this.installationId=this.nativeAssistant&&/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/.test(uuid)?uuid:null;
    this.spotifyPhone=this.nativeAssistant&&!this.installationId&&typeof message.spotifyPhone==='string'&&/^[a-zA-Z0-9_-]{1,128}$/.test(message.spotifyPhone)?message.spotifyPhone:null;
    if(this.video69?.owner!==this.installationId){
      this.video69?.close();this.video69=null;
      if(this.installationId){this.video69=new (require('./video69.cjs').Video69)(this);this.video69.start();}
    }
  }
  async spatialPanel(job){
    const requestId=job.requestId, installation=this.installationId;
    if(!this.nativeAssistant||!installation||typeof requestId!=='string'||!/^[0-9a-f-]{36}$/i.test(requestId))return;
    const reply=result=>this.send({type:'input-status',phase:'spatial-panel',requestId,...result});
    if(job.action==='home63'){
      if(this.closed)return;
      if(this.spatialProbe){reply({ok:false,message:'Aguarde a consulta em andamento.'});return;}
      const probe=this.handsetFactory();this.spatialProbe=probe;
      try{
        const ans=await probe.ask({kind:'spatial-home63',control:job.control,color:job.color,installation,requestId});
        if(!this.closed&&this.installationId===installation)reply(ans.spatialPanel||{ok:false,message:'Sem confirmação da Tuya.'});
      }catch{if(!this.closed&&this.installationId===installation)reply({ok:false,message:'Falha ao consultar a Tuya.'});}
      finally{probe.stop();if(this.spatialProbe===probe)this.spatialProbe=null;}
      return;
    }
    if(this.spatialProbe){reply({ok:false,message:'Há uma consulta em andamento. Aguarde.'});return;}
    if(!['navigate','library','tracks','play','play_track','resume','pause','next','previous','current'].includes(job.action)){reply({ok:false,message:'Controle inválido.'});return;}
    const probe=this.handsetFactory();this.spatialProbe=probe;
    try {
      const result=await probe.ask({kind:job.action==='navigate'?'spatial-interpret':'spatial-spotify',installationId:installation,action:job.action,
        ...(job.action==='navigate'?{utterance:typeof job.utterance==='string'?job.utterance.slice(0,500):'',module:job.module,items:Array.isArray(job.items)?job.items.slice(0,16):[]}:{}),
        ...(job.output==='pc'?{output:'pc'}:{}),
        offset:Number.isSafeInteger(job.offset)?job.offset:0,playlistId:typeof job.playlistId==='string'&&/^[A-Za-z0-9]{22}$/.test(job.playlistId)?job.playlistId:'',
        trackId:typeof job.trackId==='string'&&/^[A-Za-z0-9]{22}$/.test(job.trackId)?job.trackId:''});
      if(!this.closed&&this.installationId===installation)reply(result.spatialPanel||{ok:false,message:'O Spotify não respondeu.'});
    }catch { if(!this.closed)reply({ok:false,message:'A consulta ao Spotify falhou.'}); }
    finally {probe.stop();if(this.spatialProbe===probe)this.spatialProbe=null;}
  }
  async bindSpotify(message){
    const installation=this.installationId;
    const reply=(state,message)=>this.send({type:'input-status',phase:'spotify-phone',state,message,confirmed:false,openSpotify:false,phones:[]});
    if(!this.nativeAssistant||!installation||typeof message.installationId!=='string'||message.installationId.toLowerCase()!==installation){
      reply('error','Conecte este iPhone antes de vincular o Spotify.');return;
    }
    if(!['bind','list','select'].includes(message.action)){reply('error','Operação de vínculo inválida.');return;}
    if(this.bindingProbe){
      this.pendingBinding=message;
      return;
    }
    const probe=this.handsetFactory();
    this.bindingProbe=probe;
    try{
      const result=await probe.ask({kind:'spotify-binding',action:message.action,installationId:installation,
        deviceId:typeof message.deviceId==='string'?message.deviceId.slice(0,128):null,
        preferredName:typeof message.preferredName==='string'?message.preferredName.slice(0,100):null});
      if(this.closed||this.installationId!==installation||this.pendingBinding)return;
      const binding=result.spotifyBinding;
      if(!binding||!['bound','choose','unavailable','error'].includes(binding.state))throw Error('Resposta inválida.');
      this.send({...binding,type:'input-status',phase:'spotify-phone'});
    }catch{
      if(!this.closed&&this.installationId===installation&&!this.pendingBinding)reply('error','Não consegui consultar o Spotify. Tente buscar os aparelhos novamente.');
    }finally{
      probe.stop();if(this.bindingProbe===probe)this.bindingProbe=null;
      const pending=this.pendingBinding;this.pendingBinding=null;
      if(pending&&!this.closed)void this.bindSpotify(pending);
    }
  }
  status(state,message,connected=state==='ready'){this.send({type:'status',state,message,connected,voice:FISH_VOICE,hasKey:true,phoneCamera:!!this.phoneCamera,lockedConversation:!!(this.nativeAssistant&&this.lockedConversation),handsetActions:!!(this.nativeAssistant&&this.handsetActions),backend:this.nativeAssistant?'iphone':'jarvis-9884'});}
  async connect(){
    if(this.nativeAssistant){
      this.handset??=this.handsetFactory();
      if(!this.handshake)this.handshake=this.handset.ask({kind:'capabilities'});
      try{const caps=await this.handshake;this.phoneCamera=!!caps.phoneCamera;this.lockedConversation=caps.lockedConversation===true;this.status('ready','Jarvis do iPhone conectado.');return !this.closed;}
      catch{this.handshake=null;this.status('offline','O núcleo do iPhone não iniciou no PC.',false);return false;}
    }
    try{await this.call('/api/state');try{const caps=await this.call('/api/vision/capabilities');this.phoneCamera=caps.provider==='nvidia'&&caps.nvidia?.configured===true;}catch{this.phoneCamera=false;}if(!this.closed)this.status('ready','Conectado ao Jarvis multifunção do PC · porta 9884.');return !this.closed;}catch{this.status('offline','O Jarvis da porta 9884 não respondeu. Abra o Jarvis completo no PC.',false);return false;}
  }
  speakHandset(value){
    if(!this.nativeAssistant||!this.handsetActions||this.busy||typeof value!=='string'||!value.trim()||value.length>1000)return;
    this.fish.cancel();
    if(this.muted){this.send({type:'turn-complete'});return;}
    this.fish.feed(value);this.fish.finish();
  }
  async handsetTurn(value,jpeg,lockedWake=false){
    const generation=++this.generation;
    const current=()=>!this.closed&&generation===this.generation;
    this.busy=true;this.fish.cancel();this.send({type:'interrupted'});
    try{
      this.handset??=this.handsetFactory();
      let streamed=false;
      const result=await this.handset.ask({kind:lockedWake?'locked-conversation':'request',text:value.trim(),...(this.installationId?{installationId:this.installationId}:this.spotifyPhone?{spotifyPhone:this.spotifyPhone}:{}),...(jpeg?{jpeg:jpeg.toString('base64')}:{})},delta=>{
        if(current()&&!this.muted){streamed=true;this.fish.feed(delta);}
      },event=>{
        if(!current())return;
        // Opening Spotify backgrounds the iOS app and may immediately drop the socket.
        // Only a playback request already made for a specific phone may finish then.
        this.completingPlayback=event.completingPlayback===true&&!lockedWake&&event.openSpotify===true;
        this.send({type:'input-status',phase:'spotify-phone',openSpotify:event.openSpotify===true&&!lockedWake,phones:Array.isArray(event.phones)?event.phones.slice(0,25):[]});
      });
      if(!current())return;
      if(result.image)this.send({type:'display',kind:'generated',image:result.image});
      if(result.text)this.send({type:'transcript',role:'assistant',text:result.text});
      if(this.muted||!result.text)this.send({type:'turn-complete'});
      else{if(!streamed)this.fish.feed(result.text);this.fish.finish();}
    }catch(error){
      if(current()){this.fish.cancel();this.send({type:'voice-error',text:error.message||'O pedido não terminou.'});this.send({type:'turn-complete'});}
    }finally{
      if(this.closed&&this.completingPlayback){clearTimeout(this.playbackGrace);this.handset?.stop();}
      if(current())this.busy=false;
      this.completingPlayback=false;
    }
  }
  async frame(buffer){
    if(this.closed)return;
    const jpeg=buffer.subarray(8);
    if(!buffer.subarray(0,8).equals(Buffer.from('JXLVCAM1'))||!this.phoneCamera||jpeg.length<4||jpeg.length>120000||jpeg[0]!==255||jpeg[1]!==216||jpeg[2]!==255||jpeg.at(-2)!==255||jpeg.at(-1)!==217){
      this.send({type:'voice-error',text:'A visão NVIDIA não está disponível ou a foto é inválida.'});return;
    }
    return this.text('Escaneamento de uma foto enviada',jpeg);
  }
  async text(value,jpeg=null,lockedWake=false){
    if(typeof value!=='string'||!value.trim()||value.length>2000){this.send({type:'voice-error',text:'Envie de 1 a 2.000 caracteres.'});return;}
    if(this.busy){this.send({type:'voice-error',text:'O Jarvis ainda está executando seu pedido. Aguarde ou toque em Parar.'});return;}
    if(!jpeg&&!lockedWake&&this.nativeAssistant&&this.video69&&require('./video69.cjs').intent(value))return this.video69.turn(value);
    if(lockedWake){
      if(!this.nativeAssistant||!this.lockedConversation||jpeg){this.send({type:'voice-error',text:'A conversa bloqueada não está disponível nesta sessão.'});this.send({type:'turn-complete'});return;}
      return this.handsetTurn(value,null,true);
    }
    if(!jpeg && this.nativeAssistant){
      const v=value.normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();
      const studioWords=v.trim().replace(/[.!?]+$/g,'').replace(/^(?:(?:oi|ei) )?jarvis[, ]+/,'');
      const airMusic=/^(?:(?:abre|abra|abrir|ative|ativar) (?:a |o |as |os )?(?:harpa(?: no ar)?|guitarra|violao|cordas(?: no ar)?|instrumentos)|(?:modo )?(?:harpa(?: no ar)?|cordas(?: no ar)?)|(?:toca|toque|tocar|quero tocar) (?:a |o )?(?:harpa(?: no ar)?|guitarra|violao))$/.test(studioWords);
      const translation=/^(?:traduz(?:a|ir)? (?:o que estou vendo|o que eu estou vendo|isso|pela camera|com a camera|este texto)|(?:abre|abra|abrir|ative|ativar) (?:o )?(?:tradutor|traducao)(?: (?:pela|na) camera)?|modo tradutor)$/.test(studioWords);
      const mod=translation?'translate':airMusic?'music':/\b(modo libras|abr[aei]r? (?:o )?libras|interpretar sinais)\b/.test(v)?'libras':/\b((?:desenhar|desenho) (?:no ar|com o dedo|(?:com|na|pela) (?:a )?camera)|(?:modo|camera de) desenho|(?:abra|abre|abrir) (?:a )?camera (?:para|pra) desenhar|gerar (?:uma )?imagem (?:com|a partir d[eo]) (?:o |meu )*desenho|abr[aei]r? (?:o )?(?:sketchbook|caderno de desenho))\b/.test(v)?'sketch':/\b(modo instrumentos|tocar (?:piano|violao|bateria|instrumentos)|abr[aei]r? (?:os )?instrumentos)\b/.test(v)?'music':null;
      if(mod&&!/\b(spotify|playlist|nao)\b/.test(v)){this.send({type:'input-status',phase:'open-studio',mode:mod,instrument:/\bguitarra\b/.test(studioWords)?'Guitarra':/\bviolao\b/.test(studioWords)?'Violão':'Harpa',message:'Abrindo o estúdio no iPhone.'});this.send({type:'turn-complete'});return}
      if(!/\b(webcam|pc|computador|preco|quanto custa|comprar|desativ|fech|deslig)\w*/.test(v) &&
        (/\b(?:abr[aei]|abra|ativ[ae]|lig[aeu]|use|us[ae]r|olh[ae]|vej[ae]|analis[ae]|identifi\w*|mostr[ae]|descrev[ae]|escanei\w*)\b.*\bcamera\b/.test(v) || /\b(?:tir[ae]|bat[ae]|captur[ae])\b.*\b(?:uma )?foto\b/.test(v) || /\bo\s?que (?:(?:eu )?(?:estou|to) vendo|(?:voce )?(?:ve|esta vendo))\b/.test(v))){
        this.send(this.phoneCamera?{type:'input-status',phase:'open-phone-camera',message:'Tire uma foto no iPhone para eu analisar.'}:{type:'voice-error',text:'A visão NVIDIA está indisponível no PC.'});this.send({type:'turn-complete'});return;
      }
    }
    if(this.nativeAssistant)return this.handsetTurn(value,jpeg);
    const generation=++this.generation;this.busy=true;this.fish.cancel();this.send({type:'interrupted'});
    try{
      const before=await this.call('/api/state');if(this.closed||generation!==this.generation)return;
      if(before.ai_pending)throw Error('O Jarvis já tem um pedido em andamento no PC. Aguarde ou toque em Parar.');
      this.send({type:'tool-status',message:'Encaminhando ao Jarvis multifunção do PC…'});
      // Exactly one POST. A timeout never replays a hardware/message command.
      if(jpeg){
        const caps=await this.call('/api/vision/capabilities');
        if(caps.provider!=='nvidia'||caps.nvidia?.configured!==true)throw Error('A visão NVIDIA não está configurada no PC.');
        if(this.closed||generation!==this.generation)return;
      }
      await this.call('/api/command',jpeg?{action:'scan_image',image:jpeg.toString('base64')}:{action:'message',text:value.trim()});
      const deadline=Date.now()+240000;let state,answer='',observedEpoch=null;
      while(Date.now()<deadline&&!this.closed&&generation===this.generation){
        state=await this.call('/api/state');
        if(observedEpoch===null)observedEpoch=state.request_epoch;
        else if(state.request_epoch!==observedEpoch&&state.ai_pending)throw Error('Outro comando começou no PC. A ponte não repetiu o pedido.');
        answer=resultText(before,state);
        if(!state.ai_pending&&(answer||state.last_turn!==before.last_turn||state.motion!==before.motion||state.request_epoch!==before.request_epoch))break;
        await this.delay(350);
      }
      if(this.closed||generation!==this.generation)return;
      if(state?.ai_pending)throw Error('O Jarvis continua processando no PC. O pedido não foi repetido.');
      // A stale image left on the PC is not an answer to this request.
      const promptKey=s=>String(s||'').trim().replace(/^(?:jarvis(?:[\s,.:;!?]+|$))+/iu,'').trim().toLowerCase();
      const record=state?.world?.records?.find(row=>row.id===state.last_turn && row.id!==before.last_turn && promptKey(row.input)===promptKey(value) && row.generated_image===true);
      if(record){
        try {
          let image=await this.call('/api/generated-image');
          let mime=image[0]===0xff&&image[1]===0xd8?'image/jpeg':image.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10]))?'image/png':null;
          if(!mime)throw Error('Imagem inválida.');
          if(image.length>345000&&!this.nativeAssistant){image=await this.call('/screen.png');mime='image/png';}
          const verify=await this.call('/api/state');
          if(verify.last_turn===record.id && !this.closed && generation===this.generation){
            if(image.length<=345000)this.send({type:'display',kind:'generated',image:'data:'+mime+';base64,'+image.toString('base64')});
            else for(let start=0;start<image.length;start+=240000)this.send({type:'display',kind:'image-part',id:record.id,offset:start,total:image.length,part:image.subarray(start,start+240000).toString('base64')});
          }
        }catch{this.send({type:'tool-status',message:'A imagem foi gerada, mas a transferência não foi confirmada.'});}
      }
      this.status('ready','Resposta recebida do Jarvis multifunção do PC.');
      if(answer){this.send({type:'transcript',role:'assistant',text:answer});if(!this.muted){this.fish.feed(answer);this.fish.finish();}else this.send({type:'turn-complete'});}
      else{this.send({type:'tool-status',message:'Pedido processado pelo núcleo 9884.'});this.send({type:'turn-complete'});}
      try{const image=await this.call('/screen.png');if(!this.closed&&generation===this.generation)this.send({type:'display',image:'data:image/png;base64,'+image.toString('base64')});}catch{}
    }catch(error){
      if(!this.closed&&generation===this.generation){const message=error.name==='TimeoutError'?'O PC demorou a responder. Não repeti o comando; confira o Jarvis.':error.message||'Não foi possível falar com o Jarvis 9884.';this.send({type:'voice-error',text:message.slice(0,350)});this.send({type:'turn-complete'});}
    }finally{if(generation===this.generation)this.busy=false;}
  }
  input(bytes){
    if(this.closed||this.busy||this.transcribing||this.fish.busy||!bytes.length||bytes.length>6400||bytes.length%2)return;
    const pcm=Buffer.from(bytes);let sum=0,mean=0;const n=pcm.length/2;for(let i=0;i<n;i++)mean+=pcm.readInt16LE(i*2)/32768;mean/=n;for(let i=0;i<n;i++){const x=pcm.readInt16LE(i*2)/32768-mean;sum+=x*x;}const rms=Math.sqrt(sum/n),duration=n/16000;
    this.receivedFrames++;if(this.receivedFrames===1||this.receivedFrames%50===0)this.send({type:'input-status',phase:'receiving',frames:this.receivedFrames,level:rms,message:'Áudio do celular chegando ao PC.'});
    this.preRoll.push(pcm);if(this.preRoll.length>6)this.preRoll.shift();
    const hot=rms>=.007;
    if(!this.utterance){if(!hot)return;this.utterance={parts:[...this.preRoll],duration:this.preRoll.reduce((s,p)=>s+p.length/32000,0),speech:duration,silence:0};return;}
    const u=this.utterance;u.parts.push(pcm);u.duration+=duration;if(hot){u.speech+=duration;u.silence=0;}else u.silence+=duration;
    if(u.silence>=.85||u.duration>=14)this.finishInput();
  }
  audioEnd(){if(this.utterance)this.finishInput();else {this.preRoll=[];if(this.nativeAssistant&&!this.busy&&!this.transcribing&&!this.fish.busy&&!this.hadUtterance)this.noSpeech();}this.hadUtterance=false;}
  noSpeech(){this.send({type:'input-status',phase:'retry',message:'Não ouvi uma frase. Pode repetir.'});this.send({type:'turn-complete'});}
  async finishInput(){
    const u=this.utterance;this.utterance=null;this.preRoll=[];
    if(!u||this.transcribing||this.closed)return;
    if(u.speech<.2||u.duration<.35){if(this.nativeAssistant)this.noSpeech();return;}
    this.hadUtterance=true;
    const generation=this.generation;this.transcribing=true;this.send({type:'input-status',phase:'transcribing',message:'Reconhecendo sua fala no PC…'});
    try{
      let text=await this.transcribe(Buffer.concat(u.parts));
      if(this.closed||generation!==this.generation)return;
      text=text.trim().replace(/^(?:james|jaimes|jairo|javis|javes|jervis|jarro)(?=$|[\s,.:;!?])/iu,'Jarvis');
      if(!text){this.send({type:'input-status',phase:'retry',message:'A fala não ficou clara. Pode repetir.'});this.send({type:'turn-complete'});return;}
      this.send({type:'transcript',role:'user',text});
      if(this.nativeAssistant&&this.handsetActions&&isHandsetCommand(text)){
        this.send({type:'input-status',phase:'handset-command',text});return;
      }
      await this.text(text);
    }catch(error){if(!this.closed&&generation===this.generation){this.send({type:'voice-error',text:error.message});this.send({type:'turn-complete'});}}
    finally{this.transcribing=false;}
  }
  interrupt(){this.generation++;this.busy=false;this.utterance=null;this.preRoll=[];this.fish.cancel();this.send({type:'interrupted'});this.send({type:'turn-complete'});if(this.nativeAssistant){if(this.handset?.turn)this.handset.stop();return;}this.call('/api/command',{action:'interrupt'}).catch(()=>this.send({type:'voice-error',text:'Não confirmei a interrupção no PC.'}));}
  close(){
    if(this.closed)return;
    this.video69?.close();
    this.closed=true;this.generation++;this.fish.cancel();this.bindingProbe?.stop();this.spatialProbe?.stop();
    this.desktopLAN72?.revoke(this);this.desktop?.stop();this.desktop=null;
    if(this.completingPlayback)this.playbackGrace=setTimeout(()=>this.handset?.stop(),18000).unref();
    else this.handset?.stop();
  }
}
function isHandsetCommand(text){
  const value=text.normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().replace(/[^a-z0-9% ]+/g,' ').replace(/\s+/g,' ').trim()
    .replace(/^(?:(?:oi )?jarvis |por favor )+/,'').replace(/ por favor$/,'');
  const phrase=value.replace(/ (?:d[oa]|n[oa]|de|em)(?: meu| minha)? (?:iphone|celular|telefone|tela|aparelho|dispositivo)\b/,'');
  return /^(?:ligar?|ligue|acenda|acende|acender|ative|ativar|desligar?|desligue|apague|apaga|apagar|desative|desativar)(?: a)? lanterna$/.test(phrase)
    || /^(?:(?:qual (?:e )?(?:o )?|(?:ajuste|ajusta|ajustar|defina|definir|coloque|colocar|mude|mudar|ponha) (?:o )?))?brilho(?:(?: para| em| a)? [0-9]{1,3}(?:%| por cento)?)?$/.test(phrase)
    || /^(?:(?:qual (?:e )?(?:o |a )?|quanto (?:tem |resta |falta )?(?:de )?|como (?:esta|ta) (?:a )?|quant[ao] (?:de )?)?(?:(?:o |a )?(?:percentual|porcentagem|nivel|carga|estado|status) (?:de |da )?)?(?:a |de )?bateria)(?: (?:resta|tenho|eu tenho|disponivel))?$/.test(phrase)
    || /^(?:que horas? (?:sao|e)(?: agora)?|(?:qual (?:e )?a |me (?:diga|fala|fale) a |ve(?:ja|r) a )?hora(?: (?:agora|atual|local))?|horario (?:local|atual))$/.test(phrase);
}
module.exports={RemoteSession,request,resultText,additions,CORE};
