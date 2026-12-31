'use strict'
const fs=require('node:fs')
const path=require('node:path')
const {spawn}=require('node:child_process')
const execFile=require('node:util').promisify(require('node:child_process').execFile)
const {createHash}=require('node:crypto')
const currentCatalog=require('./current-catalog.cjs')
const tools=path.resolve(__dirname,'../.tools')
const python=path.join(tools,'trainer','Scripts','python.exe')
const seed=path.join(tools,'yolo11n.pt')
const read=p=>JSON.parse(fs.readFileSync(p,'utf8'))
const ids=dir=>fs.readdirSync(dir,{withFileTypes:true}).filter(d=>d.isDirectory()&&/^[\dTZ-]+$/.test(d.name)).map(d=>d.name).sort().reverse()
const exists=fs.existsSync
const sdk=process.env.ANDROID_HOME||process.env.ANDROID_SDK_ROOT||path.join(process.env.LOCALAPPDATA||'','Android','sdk')
const adb=path.join(sdk,'platform-tools','adb.exe')
const weights=dir=>path.join(dir,'fit','weights','best.pt')
function modelJobs(base){
  const runs=path.join(base,'runs'),exports=path.join(base,'exports')
  for(const folder of [runs,exports])fs.mkdirSync(folder,{recursive:true})
  function datasets(){
    const {catalog}=currentCatalog()
    return ids(exports).flatMap(id=>{
      const file=path.join(exports,id,'manifest.json')
      if(!exists(file))return []
      const {count,objects,catalog:labels}=read(file)
      const compatible=labels.map(l=>l.id).join()===catalog.map(l=>l.id).join()
      return [{id,count,objects,ready:!!(compatible&&objects.train&&objects.val)}]
    })
  }
  function versions(){
    return ids(runs).flatMap(id=>{
      const dir=path.join(runs,id),config=path.join(dir,'job.json'),progress=path.join(dir,'progress.json')
      if(!exists(config))return []
      const {epochs,batch,source,parent,started,patience=0}=read(config)
      const state=exists(progress)?read(progress):{stage:'Pokretanje',epoch:0}
      if(!state.status){
        try{
          const pid=state.pid||Number(fs.readFileSync(path.join(dir,'pid')))
          process.kill(pid,0)
          state.status='running'
        }catch{
          state.status='failed'
          state.error='Proces više nije aktivan. Proveri train.log u fascikli verzije.'
        }
      }
      return [{id,epochs,batch,source,parent,started,patience,...state}]
    })
  }
  function start(options){
    const {source,parent,epochs,batch,patience=20}=options
    if(!Number.isInteger(patience)||patience<0||patience>300)throw Error('Broj epoha za rano zaustavljanje mora biti od 0 do 300.')
    if(!Number.isInteger(epochs)||epochs<1||epochs>300||![1,2,4,8,16].includes(batch))throw Error('Proveri broj epoha i veličinu grupe.')
    const history=versions()
    if(history.some(v=>v.status==='running'))throw Error('Trening je već u toku.')
    if(!datasets().some(d=>d.id===source&&d.ready))throw Error('Izvezi potvrđene oznake iz najmanje dve vožnje za train i val.')
    if(parent&&!history.some(v=>v.id===parent&&v.status==='done'))throw Error('Nepoznata prethodna verzija.')
    if(!exists(python)||!exists(seed))throw Error('Pokreni tool/setup-trainer.cmd.')
    if(createHash('sha256').update(fs.readFileSync(seed)).digest('hex')!=='0ebbc80d4a7680d14987a577cd21342b65ecfd94632bd9a8da63ae6417644ee1')throw Error('Pogrešna početna težina YOLO11n.')
    const parentWeights=parent?weights(path.join(runs,parent)):null
    if(parentWeights&&!exists(parentWeights))throw Error('Nedostaju težine prethodnog treninga.')
    const started=new Date().toISOString(),id=started.replace(/[:.]/g,'-')
    const dir=path.join(runs,id)
    fs.mkdirSync(dir)
    const config={started,source,parent,epochs,batch,patience,weights:parentWeights||seed,parentWeights,dataset:path.join(exports,source)}
    fs.writeFileSync(path.join(dir,'job.json'),JSON.stringify(config))
    const fd=fs.openSync(path.join(dir,'train.log'),'a')
    try{
      const worker=spawn(python,['-u','-X','utf8',path.join(__dirname,'train_model.py')],
        {cwd:dir,windowsHide:true,stdio:['ignore',fd,fd]})
      worker.on('error',error=>fs.writeFileSync(path.join(dir,'progress.json'),JSON.stringify({status:'failed',error:error.message})))
      if(worker.pid)fs.writeFileSync(path.join(dir,'pid'),String(worker.pid))
    }finally{fs.closeSync(fd)}
    return {id}
  }
  async function handle(req,res){
    const send=data=>{res.setHeader('Content-Type','application/json');res.end(JSON.stringify(data))}
    const [, , ,action,id]=req.url.split('/')
    if(req.method==='GET'&&action==='list')return send({datasets:datasets(),versions:versions(),installed:exists(python)&&exists(seed)})
    if(req.method==='GET'&&action==='manifest'){
      if(!ids(exports).includes(id))throw Error('Nepoznat izvoz.')
      return send(read(path.join(exports,id,'manifest.json')))
    }
    if(req.method==='POST'&&action==='start'){
      if(!(Number(req.headers['content-length'])<=2048))throw Error('Neispravni parametri.')
      const chunks=[]
      for await(const chunk of req)chunks.push(chunk)
      return send(start(JSON.parse(Buffer.concat(chunks))))
    }
    const job=versions().find(j=>j.id===id)
    if(!job)throw Error('Nepoznata verzija.')
    const dir=path.join(runs,id)
    if(req.method==='POST'&&action==='stop'&&job.status==='running'){
      fs.writeFileSync(path.join(dir,'stop'),'')
      return send({ok:true})
    }
    if(req.method==='POST'&&action==='usb'&&job.status==='done'){
      if(!exists(adb))throw Error('ADB nije pronađen. Preuzmi paket i kopiraj ga na telefon.')
      const name='e-Suvozac-'+job.sha256.slice(0,12)+'.esmodel'
      try{
        await execFile(adb,['-d','push',path.join(dir,'model.esmodel'),'/sdcard/Download/'+name],
          {windowsHide:true,timeout:60000})
      }catch{throw Error('Poveži jedan telefon sa odobrenim USB otklanjanjem grešaka ili prenesi paket ručno.')}
      return send({name})
    }
    if(req.method==='GET'&&action==='download'&&job.status==='done'){
      const bytes=fs.readFileSync(path.join(dir,'model.esmodel'))
      if(bytes.length!==job.size)throw Error('Nepotpun model.')
      res.setHeader('Content-Type','application/octet-stream')
      return res.end(bytes)
    }
    throw Error('Verzija nije dostupna.')
  }
  return {handle,versions,datasets,start}
}
module.exports={modelJobs}
