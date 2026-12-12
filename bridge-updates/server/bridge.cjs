'use strict';
const fs=require('node:fs'),path=require('node:path'),http=require('node:http'),{spawn}=require('node:child_process'),WebSocket=require('ws'),QRCode=require('qrcode');
const {readConfig,readKeys,privateDir}=require('./private.cjs');const {RemoteSession}=require('./session.cjs');
const {warmupAsr,stopAsr}=require('./asr.cjs');
let configuration,keys;try{configuration=readConfig();keys=readKeys();}catch{console.error('Configure a conexão remota e as chaves do Jarvis no PC.');process.exit(1);}
const origin=new URL(configuration.workerUrl);if(origin.protocol!=='https:'||!origin.hostname.endsWith('.workers.dev'))throw Error('Endereço Cloudflare inválido.');
let socket=null,current=null,online=false,retry=null,tries=0,closing=false,lastPong=0,qr;
const port=configuration.localPort||9897,stopFlag=path.join(privateDir,'stop');
function info(text){console.log(new Date().toISOString()+' '+text);}
function send(value){if(socket?.readyState===WebSocket.OPEN)socket.send(typeof value==='object'?JSON.stringify(value):value);}
function replaceSession(id){if(current?.id===id&&!current.closed)return;current?.close();current=new RemoteSession(id,keys,value=>send(value),pcm=>{if(socket?.readyState===WebSocket.OPEN)for(let at=0;at<pcm.length;at+=64000)socket.send(pcm.subarray(at,at+64000));});}
function connect(){
  if(closing)return;socket=new WebSocket(new URL('/bridge',origin).href.replace('https:','wss:'),{headers:{Authorization:'Bearer '+configuration.bridgeSecret},perMessageDeflate:false,handshakeTimeout:15000,maxPayload:1900000});
  const own=socket;
  own.on('open',()=>{if(own!==socket)return;online=true;tries=0;lastPong=Date.now();info('Ponte Cloudflare conectada.');});
  own.on('message',(bytes,binary)=>{
    if(own!==socket||closing)return;
    if(binary){if(bytes.length>=8 && bytes.subarray(0,8).equals(Buffer.from('JXLVCAM1'))){current?.frame(bytes).catch(()=>current?.send({type:'voice-error',text:'Não foi possível analisar essa foto.'}));}else{current?.input(bytes);}return;}
    if(bytes.toString()==='pong'){lastPong=Date.now();return;}
    let message;try{message=JSON.parse(bytes.toString());}catch{return;}
    if(message.type==='mobile-open'){current?.close();current=null;replaceSession(message.sessionId);return;}
    if(message.type==='mobile-close'){if(current?.id===message.sessionId){current.close();current=null;}return;}
    if(typeof message.sessionId!=='string'||message.sessionId!==current?.id)return;
    if(message.type==='studio'){const {studio}=require('./studio.cjs');const target=current;studio(message).then(result=>{if(own===socket && current===target && !target.closed)send({type:'studio-result',id:message.id,sessionId:target.id,result})});return}
    if(message.type==='connect'){
      const previous=current.installationId;
      current.configureHandset(message);
      if(message.video69 && typeof message.video69==='object') { current.video69?.request(message.video69); return; }
      if(message.desktop && typeof message.desktop==='object') { current.desktopWindow(message.desktop);return; }
      if(message.spatialPanel && typeof message.spatialPanel==='object') {
        current.spatialPanel(message.spatialPanel); return;
      }
      const binding=message.spotifyBinding;
      if(binding&&typeof binding==='object'){
        if(!current.handshake)current.connect();
        current.bindSpotify({...binding,installationId:message.installationId});
      }else{
        current.connect();
        if(current.installationId&&current.installationId!==previous)current.bindSpotify({action:'list',installationId:current.installationId});
      }
    }
    if(message.type==='spotify-bind')current.bindSpotify(message);
    if(message.type==='text'){
      const target=current;
      if(message.handsetResult===true)target.speakHandset(message.text);
      else target.text(message.text,null,message.lockedWake===true).catch(()=>target.status('error','Não foi possível processar o pedido.',false));
    }
    if(message.type==='audio-end')current.audioEnd();
    if(message.type==='interrupt')current.interrupt();
    if(message.type==='mute'&&typeof message.value==='boolean')current.muted=message.value;
    if(message.type==='client-state')current.clientState={audioState:['running','suspended','interrupted','closed','unavailable'].includes(message.audioState)?message.audioState:'unknown',micFrames:Number.isSafeInteger(message.micFrames)&&message.micFrames>=0?message.micFrames:0,outputChunks:Number.isSafeInteger(message.outputChunks)&&message.outputChunks>=0?message.outputChunks:0};
    if(message.type==='disconnect'){const id=current.id;current.completingPlayback=false;current.close();replaceSession(id);current.status('disconnected','Desconectado. Microfone desligado.',false);}
  });
  own.on('error',()=>{});
  own.on('close',()=>{
    if(own!==socket)return;online=false;current?.close();current=null;if(closing)return;
    const delay=Math.min(30000,1000*2**Math.min(5,tries++));info('Ponte desconectada; recuperando automaticamente.');retry=setTimeout(connect,delay);
  });
}
const heartbeat=setInterval(()=>{if(socket?.readyState===WebSocket.OPEN){if(Date.now()-lastPong>65000){socket.terminate();return;}socket.send('ping');}if(fs.existsSync(stopFlag))shutdown();},20000);
// This keeps this Windows server awake while allowing the monitor to turn off.
const awakeScript="$ErrorActionPreference='Stop'; Add-Type -TypeDefinition 'using System.Runtime.InteropServices; public class JarvisAwake { [DllImport(\"kernel32.dll\")] public static extern uint SetThreadExecutionState(uint value); }'; [void][JarvisAwake]::SetThreadExecutionState(2147483649); while ($true) { Start-Sleep -Seconds 45 }";
const awake=spawn('powershell.exe',['-NoProfile','-NonInteractive','-Command',awakeScript],{windowsHide:true,stdio:'ignore'});awake.on('error',()=>{});
const panel=`<!doctype html><html lang="pt-BR"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Jarvis Remoto · PC</title><link rel="stylesheet" href="/panel.css"><main><small>J.A.R.V.I.S. / ACESSO REMOTO</small><h1>Seu Jarvis,<br>onde você estiver.</h1><p>No app JARVIS XLV do iPhone, toque em <strong>Ler QR do meu PC</strong> e aponte para este código. Ele conecta a este computador. Você também pode copiar o código ou usar a câmera do iPhone para abrir a versão web.</p><img src="/pairing.png" width="280" height="280" alt="QR privado para conectar seu celular"><p><a href="${origin.origin}" target="_blank" rel="noopener">Abrir o site do Jarvis ↗</a></p><p id="status">Verificando a conexão do PC…</p><p class="hint">Este QR dá acesso à sua conversa e às leituras autorizadas. Mantenha-o privado.<br>A voz é gerada aqui e reproduzida no celular. Este painel não mostra suas chaves.</p></main><script src="/panel.js"></script></html>`;
const css=`:root{color-scheme:dark;font-family:Segoe UI,sans-serif}body{background:#050c14;color:#e4f0f6;margin:0}main{max-width:700px;margin:55px auto;padding:20px 35px}small{color:#6fe5f2;letter-spacing:3px;font-size:10px}h1{font-weight:350;font-size:46px;letter-spacing:-1.5px}p{color:#9eb8c9;line-height:1.8}a{color:#6fe5f2}img{border:15px solid white;border-radius:12px;max-width:80%;height:auto}.hint{font-size:12px;color:#7690a3}#status{color:#e8c27b}`;
const server=http.createServer(async(req,res)=>{
  if(req.headers.host!==`127.0.0.1:${port}`||!['GET','HEAD'].includes(req.method)||(req.headers['sec-fetch-site']==='cross-site'&&!(req.headers['sec-fetch-mode']==='navigate'&&req.url==='/'))){res.writeHead(403);res.end();return;}
  res.setHeader('Cache-Control','no-store');res.setHeader('X-Content-Type-Options','nosniff');res.setHeader('Referrer-Policy','no-referrer');res.setHeader('Content-Security-Policy',"default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self'; frame-ancestors 'none'; object-src 'none'");
  const pathname=new URL(req.url,`http://127.0.0.1:${port}`).pathname;
  if(pathname==='/'){res.setHeader('Content-Type','text/html; charset=utf-8');res.end(panel.replace('<p><a href=',`<section class="connection-code"><label for="pairCode">Código de conexão</label><input id="pairCode" value="${configuration.pairCode}" readonly spellcheck="false" aria-label="Código de conexão"><button id="copyCode" type="button">Copiar código</button><span id="copyStatus" role="status"></span></section><p><a href=`).replace('href="'+origin.origin+'"','href="/open"'));return;}
  if(pathname==='/open'){res.writeHead(302,{Location:origin.origin+'/login#pair='+configuration.pairCode});res.end();return;}
  if(pathname==='/panel.css'){res.setHeader('Content-Type','text/css');res.end(css+'.connection-code{margin:25px 0;max-width:560px}.connection-code label{display:block;color:#9eb8c9;margin-bottom:9px}.connection-code input{box-sizing:border-box;width:100%;padding:13px 10px;font:14px Consolas,monospace;background:#071724;border:1px solid #31566e;color:#e4f0f6;border-radius:6px}.connection-code button{margin-top:10px;background:#6fe5f2;color:#04121c;padding:11px 20px;border:0;border-radius:6px;cursor:pointer}.connection-code span{display:block;margin-top:9px;color:#9eb8c9;font-size:13px}');return;}
  if(pathname==='/panel.js'){res.setHeader('Content-Type','text/javascript');res.end("async function tick(){try{const s=await(await fetch('/status')).json();document.getElementById('status').textContent=s.online?'● PC conectado. Pronto para atender seu celular.':'Reconectando o PC à Cloudflare…';}catch{document.getElementById('status').textContent='O servidor local não respondeu.';}}tick();setInterval(tick,5000);document.getElementById('copyCode').onclick=async()=>{const input=document.getElementById('pairCode');try{await navigator.clipboard.writeText(input.value);document.getElementById('copyStatus').textContent='Código copiado. Cole no site do Jarvis no celular.';}catch{input.focus();input.select();document.getElementById('copyStatus').textContent='Código selecionado. Use Ctrl+C para copiar.';}};");return;}
  if(pathname==='/status'){res.setHeader('Content-Type','application/json');res.end(JSON.stringify({ok:true,installId:require("node:crypto").createHash("sha256").update(configuration.pairCode).digest("hex").slice(0,16),online,phoneConnected:Boolean(current),url:origin.origin,desktop72:current?.desktopLAN72?.metrics(current)||{active:false},phoneAudio:current?{receivedFrames:current.receivedFrames,transcribing:current.transcribing,client:current.clientState||null}:null}));return;}
  if(pathname==='/pairing.png'){try{qr??=await QRCode.toBuffer(origin.origin+'/login#pair='+configuration.pairCode,{width:520,margin:2,errorCorrectionLevel:'M'});res.setHeader('Content-Type','image/png');res.end(qr);}catch{res.writeHead(500);res.end();}return;}
  res.writeHead(404);res.end();
});
server.on('error',error=>{info(error.code==='EADDRINUSE'?'A ponte já está rodando neste PC.':'Não foi possível abrir o painel local.');shutdown();});
function shutdown(){if(closing)return;closing=true;clearInterval(heartbeat);clearTimeout(retry);current?.close();stopAsr();try{socket?.close();}catch{}try{awake.kill();}catch{}server.close(()=>process.exit(0));setTimeout(()=>process.exit(0),1200).unref();}
process.on('SIGINT',shutdown);process.on('SIGTERM',shutdown);process.on('uncaughtException',()=>{info('Falha do processo. O supervisor reiniciará a ponte.');shutdown();});
server.listen(port,'127.0.0.1',()=>{info(`Painel local: http://127.0.0.1:${port}/`);connect();warmupAsr().then(()=>info('Reconhecimento offline do áudio do celular pronto.')).catch(()=>info('Reconhecimento offline indisponível; texto continua disponível.'));});
