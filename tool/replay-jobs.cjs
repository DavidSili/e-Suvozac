'use strict'
const fs=require('node:fs')
const path=require('node:path')
const {spawn}=require('node:child_process')
const {randomUUID}=require('node:crypto')
const python=path.join(__dirname,'../.tools/trainer/Scripts/python.exe')
const read=file=>JSON.parse(fs.readFileSync(file,'utf8'))

function replayJobs(base,jobs){
  const root=path.join(base,'replays')
  fs.mkdirSync(root,{recursive:true})
  const archives=path.join(base,'archives.json')
  const packages=()=>fs.existsSync(archives)?Object.keys(read(archives)):[]
  let active=null
  function history(){
    return fs.readdirSync(root).filter(id=>/^[0-9a-f-]{36}$/.test(id)).flatMap(id=>{
      const dir=path.join(root,id)
      if(!fs.existsSync(path.join(dir,'done')))return []
      return [{id,...read(path.join(dir,'request.json'))}]
    }).sort((a,b)=>b.started.localeCompare(a.started))
  }
  function start({batch,old,new:target}){
    if(active?.running)throw Error('Replay je već pokrenut.')
    if(!Number.isInteger(batch)||batch<0||batch>packages().length||!packages().length)throw Error('Nepoznat paket.')
    const models=jobs.versions().filter(v=>v.status==='done')
    if((old===target&&batch!==0)||![old,target].every(id=>models.some(v=>v.id===id)))throw Error('Izaberi dve različite završene verzije.')
    if(!fs.existsSync(python))throw Error('Pokreni tool/setup-trainer.cmd.')
    const id=randomUUID(),dir=path.join(root,id)
    const request={batch,old,new:target,started:new Date().toISOString()}
    fs.mkdirSync(dir)
    fs.writeFileSync(path.join(dir,'request.json'),JSON.stringify(request))
    const state={id,...request,running:true,processed:0,total:0}
    const child=spawn(python,['-X','utf8',path.join(__dirname,'replay.py'),'--panel'],{cwd:dir,windowsHide:true})
    active=state
    let error=''
    child.stderr.on('data',s=>{error=(error+s).slice(-600)})
    child.on('error',e=>{error=e.message})
    require('node:readline').createInterface({input:child.stdout}).on('line',line=>{
      if(/^\d+\/\d+$/.test(line))[state.processed,state.total]=line.split('/').map(Number)
    })
    state.cancel=()=>{state.cancelled=true;child.kill()}
    child.on('close',code=>{
      state.running=false
      delete state.cancel
      if(state.cancelled)return
      if(code!==0){state.error=error||'Replay nije uspeo.';return}
      try{fs.writeFileSync(path.join(dir,'done'),'')}catch(e){state.error=e.message}
    })
    return state
  }
  async function handle(req,res){
    const send=data=>{res.setHeader('Content-Type','application/json');res.end(JSON.stringify(data))}
    const [,,,action,id]=req.url.split('/')
    if(req.method==='GET'&&action==='list')return send({active,packages:packages(),history:history(),
      models:jobs.versions().filter(v=>v.status==='done').map(({id,sha256,parent})=>({id,sha256,parent}))})
    if(req.method==='GET'&&action==='result'){
      const entry=history().find(r=>r.id===id)
      if(!entry)throw Error('Nepoznat replay.')
      return send({...entry,frames:read(path.join(root,id,'results.json'))})
    }
    if(req.method==='POST'&&action==='start'){
      if(!(Number(req.headers['content-length'])<=2048))throw Error('Neispravan zahtev.')
      const chunks=[]
      for await(const chunk of req)chunks.push(chunk)
      return send(start(JSON.parse(Buffer.concat(chunks))))
    }
    if(req.method==='POST'&&action==='stop'&&active?.running&&active.id===id){
      active.cancel();return send({ok:true})
    }
    throw Error('Replay nije dostupan.')
  }
  return {handle,start,history}
}
module.exports={replayJobs}
