'use strict';
const fs=require('node:fs/promises'),path=require('node:path'),os=require('node:os'),crypto=require('node:crypto');
const {execFile}=require('node:child_process'),{promisify}=require('node:util');
const layout=require('./layout.cjs');
let pending;
async function material(){
 const folder=path.join(process.env.LOCALAPPDATA||path.join(os.homedir(),'.local','share'),'JARVIS','Desktop72');
 let key,cert;
 try{key=await fs.readFile(path.join(folder,'key.pem'));cert=await fs.readFile(path.join(folder,'cert.pem'));if(Date.parse(new crypto.X509Certificate(cert).validTo)<Date.now()+86400000)throw Error('Renew');}
 catch{
  await promisify(execFile)(layout.python,['-I',path.join(__dirname,'desktop_tls72.py'),folder],{windowsHide:true,timeout:15000,maxBuffer:4096});
  key=await fs.readFile(path.join(folder,'key.pem'));cert=await fs.readFile(path.join(folder,'cert.pem'));
 }
 const pin=crypto.createHash('sha256').update(new crypto.X509Certificate(cert).raw).digest('hex');
 return {key,cert,pin};
}
function getTLS72(){return pending??=material().catch(error=>{pending=null;throw error;});}
module.exports={getTLS72};
