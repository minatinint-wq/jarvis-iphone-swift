'use strict';
const {spawn}=require('node:child_process');
const readline=require('node:readline');
const path=require('node:path');
const layout=require('./layout.cjs');

class Desktop {
  constructor({spawnChild=spawn}={}){this.child=null;this.pending=null;this.expiry=null;this.jobs=[];this.spawnChild=spawnChild;}
  request(job){
    if(this.pending){
      if(this.jobs.length>=16||job.action==='frame'&&this.jobs.some(x=>x.job.action==='frame'))return Promise.reject(new Error('Aguarde a atualização da tela.'));
      return new Promise((resolve,reject)=>{this.jobs.push({job,resolve,reject});});
    }
    if(!this.child){
      const child=this.spawnChild(layout.python,['-u',path.join(__dirname,'desktop.py')],{windowsHide:true,env:{...process.env,PYTHONIOENCODING:'utf-8'},stdio:['pipe','pipe','ignore']});
      this.child=child;
      const stop=()=>{if(this.child===child)this.stop();};
      child.on('error',stop);child.on('exit',stop);child.stdin.on('error',stop);
      readline.createInterface({input:child.stdout}).on('line',line=>{
        if(this.child!==child||!this.pending)return;
        const pending=this.pending;this.pending=null;clearTimeout(pending.timeout);
        try{pending.resolve(JSON.parse(line));}catch{pending.reject(new Error('Resposta do desktop inválida.'));}
        if(this.jobs.length){
          const control=this.jobs.findIndex(x=>x.job.action!=='frame'),next=this.jobs.splice(control<0?0:control,1)[0];
          this.request(next.job).then(next.resolve,next.reject);
        }
      });
    }
    clearTimeout(this.expiry);this.expiry=setTimeout(()=>this.stop(),10000).unref();
    return new Promise((resolve,reject)=>{
      this.pending={resolve,reject,timeout:setTimeout(()=>this.stop(),6000)};
      this.child.stdin.write(JSON.stringify(job)+'\n');
    });
  }
  stop(){
    clearTimeout(this.expiry);this.expiry=null;
    if(this.pending){clearTimeout(this.pending.timeout);this.pending.reject(new Error('Sessão do desktop interrompida.'));this.pending=null;}
    for(const job of this.jobs)job.reject(new Error('Sessão do desktop interrompida.'));this.jobs=[];
    const child=this.child;this.child=null;if(child){child.stdin.end();child.kill();}
  }
}
module.exports={Desktop};
