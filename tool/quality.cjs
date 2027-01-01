'use strict'
const fs=require('node:fs')
const path=require('node:path')

function coordinates(location){
  const {latitude:lat,longitude:lon,accuracyMeters:accuracy}=location||{}
  if(!Number.isFinite(lat)||!Number.isFinite(lon)||Math.abs(lat)>90||Math.abs(lon)>180||
    (accuracy!=null&&(!Number.isFinite(accuracy)||accuracy>30||accuracy<0)))return null
  return [lat,lon]
}

function nearby([lat,lon],[x,y]){
  return 111195*Math.hypot(lat-x,(lon-y)*Math.cos(lat*Math.PI/180))<=30
}

function similar(a,b){
  if(!a||!b||a.length!==b.length)return false
  let diff=0
  for(let i=0;i<a.length;i++)diff+=Math.abs(a[i]-b[i])
  return diff/a.length<=6
}

function summarize(frames,splits,features){
  const rows=new Map(),parts={train:0,val:0,test:0}
  let missingGPS=0,annotated=0,missingImage=0
  const last=new Map()
  for(const f of frames.filter(f=>f.complete).sort((a,b)=>a.time.localeCompare(b.time))){
    const part=splits[f.group]
    parts[part]++
    const items=f.items.filter(t=>t.status==='confirmed')
    const {gps,thumb}=features[f.key]||{}
    const prev=last.get(f.group)
    const codes=new Set(items.map(t=>t.code))
    const ms=prev?Date.parse(f.time)-prev.time:Infinity
    const repeat=ms>=0&&ms<=4000&&similar(thumb,prev.thumb)
    last.set(f.group,{time:Date.parse(f.time),thumb,codes})
    if(items.length){
      annotated++
      if(!gps)missingGPS++
      if(!thumb)missingImage++
    }
    for(const item of items){
      if(!rows.has(item.code))rows.set(item.code,{train:0,val:0,test:0,frames:0,groups:new Set(),places:[],
        dark:0,normal:0,bright:0,unknown:0,small:0,medium:0,large:0,repeated:0})
      const r=rows.get(item.code)
      r[part]++
      const side=Math.min(item.box[2],item.box[3])*640/Math.max(f.width,f.height)
      r[side<16?'small':side<32?'medium':'large']++
    }
    for(const code of codes){
      const r=rows.get(code)
      r.frames++
      r.groups.add(f.group)
      if(gps&&!r.places.some(p=>nearby(p,gps)))r.places.push(gps)
      r[['dark','normal','bright'].includes(f.lighting)?f.lighting:'unknown']++
      if(repeat&&prev.codes.has(code))r.repeated++
    }
  }
  return {parts,annotated,missingGPS,missingImage,rows:Object.fromEntries([...rows].map(([code,r])=>
    [code,{...r,groups:r.groups.size,places:r.places.length}]))}
}

// Keep the local image descriptors separate from annotations and YOLO exports.
function qualityReader({base,inbox,sharp,eachFrame,write,read,assignSplits}){
  const cachePath=path.join(base,'quality-v1.json')
  const cache=fs.existsSync(cachePath)?read(cachePath):{}
  const splitFile=path.join(base,'splits.json')
  let running
  async function analyze(frames){
    const ready=frames.filter(f=>f.complete)
    const marked=ready.filter(f=>f.items.some(t=>t.status==='confirmed'))
    const archives=new Map()
    let changed=false
    for(const f of marked){
      const entry=cache[f.key]??={}
      if('gps' in entry)continue
      if('gps' in f){entry.gps=f.gps;changed=true;continue}
      if(!archives.has(f.archive))archives.set(f.archive,new Map())
      archives.get(f.archive).set(f.id,entry)
    }
    for(const [name,index] of archives){
      if(!/^e-Suvozac-[\w ()-]+\.zip$/i.test(name)||!fs.existsSync(path.join(inbox,name)))continue
      try{
        await eachFrame(path.join(inbox,name),sample=>{
          const entry=index.get(sample.id)
          if(entry){entry.gps=coordinates(sample.location);changed=true}
        },true)
      }catch(e){console.warn('GPS',name,e.message)}
    }
    const missing=marked.filter(f=>!cache[f.key].thumb)
    for(let i=0;i<missing.length;i+=4){
      await Promise.all(missing.slice(i,i+4).map(async f=>{
        try{
          const bytes=await sharp(path.join(base,'images',f.key+f.ext)).resize(32,24,{fit:'fill'}).greyscale().raw().toBuffer()
          cache[f.key].thumb=bytes.toString('base64')
          changed=true
        }catch(e){console.warn('Kadar',f.number,e.message)}
      }))
    }
    if(changed)write(cachePath,cache)
    const features=Object.fromEntries(marked.map(f=>{
      const {gps,thumb}=cache[f.key]
      return [f.key,{gps,thumb:thumb&&Buffer.from(thumb,'base64')}]
    }))
    return summarize(ready,assignSplits(ready,fs.existsSync(splitFile)?read(splitFile):{}),features)
  }
  return frames=>running??=analyze([...frames]).finally(()=>{running=null})
}
module.exports={qualityReader,summarize,coordinates}
