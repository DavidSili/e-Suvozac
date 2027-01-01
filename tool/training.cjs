'use strict'
const fs=require('node:fs')
const io=fs.promises
const path=require('node:path')
const {createHash,randomUUID}=require('node:crypto')
const currentCatalog=require('./current-catalog.cjs')
const {qualityReader,coordinates}=require('./quality.cjs')
const {overlaps,project}=require('./boxes.js')
const tools=path.resolve(__dirname,'../.tools')
const sharp=require(path.join(tools,'yolotest/node_modules/sharp'))
const zip=require(path.join(tools,'yolotest/node_modules/yauzl'))
const hash=data=>createHash('sha256').update(data).digest('hex')
const read=file=>JSON.parse(fs.readFileSync(file,'utf8'))
function write(file,data){
  const tmp=file+'.'+randomUUID()+'.tmp'
  fs.writeFileSync(tmp,JSON.stringify(data))
  fs.renameSync(tmp,file)
}

async function eachFrame(file,callback,metadataOnly=false){
  const archive=await new Promise((resolve,reject)=>zip.open(file,{lazyEntries:true,autoClose:false},
    (err,z)=>err?reject(err):resolve(z)))
  try{
    const groups=new Map()
    await new Promise((resolve,reject)=>{
      archive.on('error',reject).on('end',resolve).on('entry',entry=>{
        const match=/^(frame-\d+)\/(sample\.json|frame\.jpg|frame\.png)$/.exec(entry.fileName)
        if(match){
          const group=groups.get(match[1])||{}
          group[match[2]]=entry
          groups.set(match[1],group)
        }
        archive.readEntry()
      })
      archive.readEntry()
    })
    async function bytes(entry,max){
      if(!entry||entry.uncompressedSize>max)throw Error('Nedostaje fajl ili je prevelik.')
      const stream=await new Promise((ok,no)=>archive.openReadStream(entry,(e,s)=>e?no(e):ok(s)))
      const chunks=[]
      let size=0
      for await(const chunk of stream){
        size+=chunk.length
        if(size>max)throw Error('Prevelik zapis.')
        chunks.push(chunk)
      }
      return Buffer.concat(chunks)
    }
    if(!groups.size)throw Error('Nema kadrova u formatu e-Suvozača.')
    let i=0
    for(const [id,g] of [...groups].sort(([a],[b])=>a.localeCompare(b))){
      const s=JSON.parse(await bytes(g['sample.json'],1024*1024))
      if(s.id!==id||!['frame.jpg','frame.png'].includes(s.image))throw Error('Neispravan zapis '+id)
      await callback(s,metadataOnly?null:await bytes(g[s.image],32*1024*1024),++i,groups.size)
    }
  } finally {archive.close()}
}

function signalInfo(s){
  if(s.source!=='signal')return undefined
  const {classes}=currentCatalog(),items=[]
  for(const sign of (Array.isArray(s.signs)?s.signs:[]).slice(0,100)){
    const box=sign?.box,p=sign?.prediction,code=p?.code
    if(!classes.has(code)||!(/SIGNAL|^GREEN_ARROW_|^TRAFFIC_LIGHT$/.test(code))||
      !Array.isArray(box)||box.length!==4||!box.every(Number.isFinite))continue
    const [x,y,w,h]=box
    if(x<0||y<0||w<1||h<1||x+w>s.width||y+h>s.height)continue
    const score=p.confidence??p.attributes?.originalConfidence
    items.push({box,code,status:'pending',model:2,score:Number.isFinite(score)?score:null})
  }
  const speed=s.location?.speedKmh
  return {items,speed:Number.isFinite(speed)&&speed>=0?speed:null,
    full:['first','change','arrow'].includes(s.captureReason)}
}
function proposals(hits,signal){
  const {classes}=currentCatalog()
  const items=structuredClone(signal?.items||[])
  for(const [model,list] of hits.entries()){
    for(const hit of list){
      if(hit.score<.4||items.some(a=>overlaps(a.box,hit.box)))continue
      const id=/^\d+$/.test(hit.label)?'SPEED_'+hit.label:hit.label
      items.push({box:hit.box,code:classes.has(id)?id:'UNKNOWN',status:'pending',model,score:hit.score})
    }
  }
  return items
}
function validate(frame,data){
  const {classes}=currentCatalog()
  if(!Array.isArray(data.items)||data.items.length>250)throw Error('Neispravan broj oznaka.')
  const items=data.items.map(item=>{
    const {code,status,box}=item
    if(code!=='UNKNOWN'&&!classes.has(code))throw Error('Nepoznata oznaka '+code+'. Proveri verziju kataloga.')
    if(!['pending','confirmed','rejected'].includes(status)||
      (code==='UNKNOWN'&&status==='confirmed')||
      (data.complete&&status==='pending'))throw Error('Proveri sve predloge i odaberi vrstu znaka.')
    if(!Array.isArray(box)||box.length!==4||!box.every(Number.isFinite))throw Error('Neispravan okvir.')
    const [x,y,w,h]=box
    if(x<0||y<0||w<1||h<1||x+w>frame.width+.001||y+h>frame.height+.001)throw Error('Okvir izlazi iz slike.')
    return {code,status,box,value:String(item.value??'').slice(0,120),model:[0,1,2].includes(item.model)?item.model:null,
      score:Number.isFinite(item.score)?item.score:null}
  })
  return {items,complete:data.complete===true,revision:frame.revision+1}
}

// Split entire drives, never neighboring frames. Keep an existing split on later exports.
function assignSplits(frames,splits){
  const groups=[...new Set(frames.map(f=>f.group))].sort()
  const counts={train:0,val:0,test:0}
  for(const g of groups)if(Object.hasOwn(splits,g))counts[splits[g]]++
  for(const g of groups){
    if(Object.hasOwn(splits,g))continue
    const part=!counts.train?'train':!counts.val?'val':!counts.test?'test':
      counts.train>=4*Math.max(counts.val,counts.test)?(counts.val<=counts.test?'val':'test'):'train'
    splits[g]=part
    counts[part]++
  }
  return splits
}

async function exportSet(base,frames){
  const {classes,catalog}=currentCatalog()
  const ready=frames.filter(f=>f.complete)
  if(!ready.length)throw Error('Prvo završi pregled bar jednog kadra.')
  const splitFile=path.join(base,'splits.json')
  const splits=assignSplits(ready,fs.existsSync(splitFile)?read(splitFile):{})
  const dir=path.join(base,'exports',new Date().toISOString().replace(/[:.]/g,'-'))
  const count={train:0,val:0,test:0},objects={train:0,val:0,test:0}
  for(const part in count)for(const type of ['images','labels'])
    await io.mkdir(path.join(dir,type,part),{recursive:true})
  const manifest=[]
  for(const frame of ready){
    const {key,width,height,ext,group}=frame, part=splits[group]
    const labels=frame.items.filter(i=>i.status==='confirmed').map(({code,box:[x,y,w,h]})=>{
      const coords=[(x+w/2)/width,(y+h/2)/height,w/width,h/height]
      return [classes.get(code).index,...coords.map(n=>n.toFixed(8))].join(' ')
    })
    await io.copyFile(path.join(base,'images',key+ext),path.join(dir,'images',part,key+ext))
    await io.writeFile(path.join(dir,'labels',part,key+'.txt'),labels.join('\n'))
    count[part]++
    objects[part]+=labels.length
    manifest.push({key,group,part,revision:frame.revision,
      annotations:frame.items.filter(i=>i.status==='confirmed').map(({code,box,value})=>({code,box,value}))})
  }
  const yaml=['path: '+JSON.stringify(dir.replaceAll('\\','/')),'train: images/train','val: images/val']
  if(count.test)yaml.push('test: images/test')
  yaml.push('names:',...catalog.map(c=>'  '+c.index+': '+JSON.stringify(c.id)))
  await io.writeFile(path.join(dir,'data.yaml'),yaml.join('\n')+'\n')
  write(path.join(dir,'manifest.json'),{count,objects,manifest,catalog})
  write(splitFile,splits)
  return {dir,count,objects}
}

function createTraining({sessions,models,detect,base=path.join(tools,'training'),inbox=path.resolve(__dirname,'../temp')}){
  for(const dir of ['images','frames','reviews'])fs.mkdirSync(path.join(base,dir),{recursive:true})
  const file=(kind,id,ext='.json')=>path.join(base,kind,id+ext)
  const frames=new Map(),archives=path.join(base,'archives.json')
  const imported=fs.existsSync(archives)?read(archives):{}
  // Keep import order even if a later ZIP has an earlier date in its name.
  const batches=new Map(Object.keys(imported).map((name,i)=>[name,i+1]))
  function batchFor(name){
    if(!batches.has(name)){
      batches.set(name,batches.size+1)
      imported[name]=null
      write(archives,imported)
    }
    return batches.get(name)
  }
  const state={running:false,progress:'',errors:[],total:0,pending:0}
  const version=models.map(m=>m[1]).join('-')
  const quality=qualityReader({base,inbox,sharp,eachFrame,write,read,assignSplits})
  function register(frame){
    const review=file('reviews',frame.key)
    const draft=fs.existsSync(review)?read(review):{items:proposals(frame.hits||[],frame.signal),revision:0,complete:false}
    frames.set(frame.key,{...frame,...draft,batch:batchFor(frame.archive)})
  }
  for(const name of fs.readdirSync(path.join(base,'frames')).sort()){
    if(/^[a-f0-9]{64}\.json$/.test(name))register(read(path.join(base,'frames',name)))
  }
  async function analyze(frame){
    const im=sharp(file('images',frame.key,frame.ext))
    const {width,height}=frame
    const hits=[]
    for(const [m,[,,n]] of models.entries()){
      const scale=n/Math.max(width,height)
      const w=m?n:Math.round(width*scale),h=m?n:Math.round(height*scale)
      const x=Math.floor((n-w)/2),y=Math.floor((n-h)/2)
      const input=await im.clone().resize(w,h,{fit:'fill'}).extend({top:y,left:x,right:n-w-x,
        bottom:n-h-y,background:'#727272'}).ensureAlpha().raw().toBuffer()
      const out=await detect(sessions[m],n,input,!m)
      hits.push(project(out.hits,{x,y,w,h},frame))
    }
    const updated={...read(file('frames',frame.key)),hits,version}
    write(file('frames',frame.key),updated)
    register(updated)
  }
  async function importZip(name){
    const archive=path.join(inbox,name),stat=await io.stat(archive)
    const stamp=stat.size+'-'+stat.mtimeMs
    if(imported[name]===stamp)return
    const stem=name.slice(0,-4)
    const cache=path.join(inbox,stem.replace(/^e-Suvozac-/i,'pregled-'))
    await eachFrame(archive,async(s,bytes,index,total)=>{
      state.progress=name+' · '+index+' / '+total
      // Equal pixels at different times are distinct observations in a light sequence.
      const key=s.source==='signal'?hash(s.id+':'+hash(bytes)):hash(bytes)
      if(frames.has(key))return
      const ext=path.extname(s.image),meta=await sharp(bytes,{limitInputPixels:32e6}).metadata()
      if(meta.width!==s.width||meta.height!==s.height||!['jpeg','png'].includes(meta.format))
        throw Error('Neispravna slika '+s.id)
      const group=s.routeId?'route-'+s.routeId:'other-'+String(s.startedUtc).slice(0,10)
      const frame={key,id:s.id,number:index,group,archive:name,ext,width:s.width,height:s.height,
        time:s.startedUtc,source:s.source,lighting:s.lighting,reason:s.captureReason,gps:coordinates(s.location),signal:signalInfo(s)}
      const cached=path.join(cache,s.id+'.json')
      const old=path.join(inbox,stem,s.id,s.image)
      if(fs.existsSync(cached)&&fs.existsSync(old)&&hash(await io.readFile(old))===key){
        try{
          const a=read(cached)
          if(a.id===s.id&&a.width===s.width&&a.height===s.height&&a.hits.length===2&&
            a.hits.every(list=>Array.isArray(list)&&list.every(h=>typeof h.label==='string'&&
              Number.isFinite(h.score)&&Array.isArray(h.box)&&h.box.length===4&&h.box.every(Number.isFinite)))){
            frame.hits=a.hits
            frame.version=version
          }
        }catch{ /* Recompute an incomplete legacy prediction. */ }
      }
      await io.writeFile(file('images',key,ext),bytes)
      write(file('frames',key),frame)
      register(frame)
    })
    imported[name]=stamp
    write(archives,imported)
  }
  async function scan(){
    if(state.running)return
    Object.assign(state,{running:true,progress:'Tražim nove ZIP arhive…',errors:[]})
    try{
      await io.mkdir(inbox,{recursive:true})
      for(const name of (await io.readdir(inbox)).sort()){
        if(!/^e-Suvozac-[\w ()-]+\.zip$/i.test(name))continue
        try{await importZip(name)}catch(e){state.errors.push(name+' · '+e.message)}
      }
      const queue=[...frames.values()].filter(f=>!f.hits||f.version!==version)
      for(const [i,frame] of queue.entries()){
        state.progress='Analiza · '+(i+1)+' / '+queue.length
        try{await analyze(frame)}catch(e){state.errors.push(frame.id+' · '+e.message)}
      }
    }catch(e){state.errors.push(e.message)}
    finally{state.running=false;state.progress='Uvoz završen'}
  }
  let exporting=false
  async function handle(req,res){
    const send=data=>{res.setHeader('Content-Type','application/json');res.end(JSON.stringify(data))}
    const [, ,action,key]=req.url.split('/')
    const frame=frames.get(key)
    if(req.method==='GET'){
      if(action==='status')return send({...state,total:frames.size,pending:[...frames.values()].filter(f=>!f.hits).length})
      if(action==='quality')return send(await quality(frames.values()))
      if(action==='list')return send([...frames.values()].filter(f=>f.hits).map(({hits,gps,...rest})=>({...rest,detected:!!rest.signal?.items.length||hits.some(l=>l.some(h=>h.score>=.4))})))
      if(action==='image'&&frame){
        res.setHeader('Content-Type',frame.ext==='.jpg'?'image/jpeg':'image/png')
        return res.end(await io.readFile(file('images',key,frame.ext)))
      }
      if(action==='suggestions'&&frame)return send(proposals(frame.hits,frame.signal))
    }
    if(req.method==='POST'){
      if(action==='scan'){scan();return send({ok:true})}
      if(action==='export'){
        if(exporting)throw Error('Izvoz je u toku.')
        exporting=true
        try{return send(await exportSet(base,[...frames.values()]))}finally{exporting=false}
      }
      if(action==='save'&&frame?.hits){
        if(!(Number(req.headers['content-length'])<=128*1024))throw Error('Prevelik zapis.')
        const chunks=[]
        for await(const chunk of req)chunks.push(chunk)
        const data=JSON.parse(Buffer.concat(chunks))
        const current=frames.get(key)
        if(data.revision!==current.revision)throw Error('Kadar je promenjen u drugom prozoru. Osveži stranicu.')
        const draft=validate(current,data)
        write(file('reviews',key),draft)
        frames.set(key,{...current,...draft})
        return send(draft)
      }
    }
    res.writeHead(404);res.end()
  }
  return {handle,scan}
}
module.exports={createTraining,assignSplits,validate,proposals,exportSet,signalInfo}
