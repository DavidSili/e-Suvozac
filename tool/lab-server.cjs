const http = require('node:http')
const fs = require('node:fs')
const path = require('node:path')
const {createHash} = require('node:crypto')
const root = path.resolve(__dirname, '../.tools')
const ort = require(path.join(root,'yolotest/node_modules/onnxruntime-node'))
const firstPort = 8765
const lastPort = 8775
const address = port=>'127.0.0.1:'+port

async function existingLab(port){
  const script=fs.readFileSync(path.join(__dirname,'training.js'))
  try{
    const response=await fetch('http://'+address(port)+'/training.js',{
      redirect:'error',signal:AbortSignal.timeout(1000)
    })
    if(!response.ok||Number(response.headers.get('content-length'))!==script.length){
      await response.body?.cancel()
      return false
    }
    return script.equals(Buffer.from(await response.arrayBuffer()))
  }catch{return false}
}

function showLab(port,running){
  const url='http://'+address(port)+'/training.html'
  console.log(running?'Laboratorija već radi.':'Laboratorija je pokrenuta.',url)
  if(process.argv.includes('--open')&&process.platform==='win32'){
    require('node:child_process').execFile('explorer.exe',[url],{windowsHide:true})
      .on('error',()=>console.log('Otvori adresu u pregledaču.'))
  }
}
const labels = 'CAR DANGER GIVE_WAY GREEN_SIGNAL SHARP_LEFT NO_ENTRY NO_OVERTAKING NO_TRUCK_OVERTAKING PEDESTRIAN RED_SIGNAL RIGHT_CURVE SHARP_RIGHT ROAD_WORK 100 120 30 50 60 70 80 STOP TURN_RIGHT HUMAN'.split(' ')
const models = [
  ['road23.onnx','0546d5ee0d99b3c86f3d62c4f73f7260aab49b3083356074b78cd75e6b3c8d21',768],
  ['tiny.onnx','556855eb8c445446203a15737363631c72197544a4d5f2777ba0b543f3139c7f',640]
]

async function detect(session, n, rgba, yolo) {
  const start = performance.now()
  const size = n*n, input = new Float32Array(3*size)
  for(let i=0;i<size;i++) for(let c=0;c<3;c++) input[c*size+i]=rgba[4*i+c]/255
  const out = await session.run({[session.inputNames[0]]:new ort.Tensor('float32',input,[1,3,n,n])})
  const hits = []
  if(yolo){
    const {dims,data:d}=out.output0, k=dims[2]
    for(let i=0;i<k;i++){
      let cls=0
      for(let j=1;j<labels.length;j++) if(d[(4+j)*k+i]>d[(4+cls)*k+i]) cls=j
      const score=d[(4+cls)*k+i]
      if(cls && cls!==22 && score>=.05)
        hits.push({label:labels[cls],score,box:[d[i],d[k+i],d[2*k+i],d[3*k+i]]})
    }
  } else {
    const scores=out.scores.data
    for(let i=0;i<scores.length;i+=2){
      const light=scores[i+1]>scores[i], score=scores[i+Number(light)]
      if(score>=.05) hits.push({label:light?'TRAFFIC_LIGHT':'UNKNOWN',score,
        box:Array.from(out.boxes.data.subarray(i*2,i*2+4),v=>v*n)})
    }
  }
  return {hits:hits.sort((a,b)=>b.score-a.score),ms:Math.round(performance.now()-start)}
}

async function loadSessions(){
  const sessions=[]
  for(const [file,hash] of models){
    const bytes=fs.readFileSync(path.join(root,file))
    if(createHash('sha256').update(bytes).digest('hex')!==hash) throw Error('Pogrešan model '+file)
    sessions.push(await ort.InferenceSession.create(bytes,{intraOpNumThreads:3}))
  }
  return sessions
}
async function main(){
  if(await existingLab(firstPort))return showLab(firstPort,true)
  const sessions=await loadSessions()
  const files=new Map([['review.html','text/html'],['lab.js','text/javascript'],['volan.svg','image/svg+xml'],['volan.png','image/png']])
  files.set('route.js','text/javascript')
  for(const file of ['boxes.js','training.js','catalog.js','analysis.js','statistics.js'])files.set(file,'text/javascript')
  files.set('training.html','text/html')
  files.set('training.css','text/css')
  const training=require('./training.cjs').createTraining({sessions,models,detect})
  const jobs=require('./model-jobs.cjs').modelJobs(path.join(root,'training'))
  files.set('models.js','text/javascript')
  files.set('replay.js','text/javascript')
  files.set('replay.html','text/plain')
  const replay=require('./replay-jobs.cjs').replayJobs(path.join(root,'training'),jobs)
  let busy=false
  const server=http.createServer(async(req,res)=>{
    const host=address(req.socket.localPort)
    const fail=status=>{res.writeHead(status);res.end()}
    res.setHeader('Cache-Control','no-store')
    res.setHeader('X-Frame-Options','DENY')
    if(req.headers.host!==host) return fail(403)
    if(req.url.startsWith('/training/')){
      if(req.headers['x-lab']!=='training'||(req.headers.origin&&req.headers.origin!=='http://'+host)||
        (req.method==='POST'&&req.headers.origin!=='http://'+host))return fail(403)
      try{await (req.url.startsWith('/training/jobs/')?jobs:req.url.startsWith('/training/replay/')?replay:training).handle(req,res)}
      catch(error){res.writeHead(400);res.end(JSON.stringify({error:error.message}))}
      return
    }
    const file=req.url.slice(1).split('?')[0]||'review.html'
    if(req.method==='GET' && files.has(file)){
      res.setHeader('Content-Type',files.get(file)+'; charset=utf-8')
      return res.end(fs.readFileSync(path.join(__dirname,file)))
    }
    if(req.method!=='POST'||req.url!=='/detect'||req.headers.origin!=='http://'+host||
      req.headers['content-type']!=='application/octet-stream') return fail(403)
    if(Number(req.headers['content-length'])!==4*(768**2+640**2)) return fail(400)
    if(busy) return fail(429)
    busy=true
    try{
      const chunks=[]
      for await(const chunk of req) chunks.push(chunk)
      const data=Buffer.concat(chunks)
      const result=await Promise.all(models.map(([, ,n],i)=>
        detect(sessions[i],n,data.subarray(i?4*768**2:0),!i)))
      res.setHeader('Content-Type','application/json')
      res.end(JSON.stringify(result.map((item,i)=>({...item,sha256:models[i][1]}))))
    } catch(error){console.error(error.message);fail(500)}
    finally{busy=false}
  })
  function listen(port){
    async function failed(error){
      server.off('listening',ready)
      if(error.code==='EADDRINUSE'){
        if(await existingLab(port))return showLab(port,true)
        console.log('Port '+port+' koristi drugi servis.')
        if(port<lastPort)return listen(port+1)
      }
      console.error('Pokretanje laboratorije nije uspelo.',error.message)
      process.exitCode=1
    }
    function ready(){
      server.off('error',failed)
      showLab(port,false)
      training.scan()
    }
    server.once('error',failed)
    server.once('listening',ready)
    server.listen(port,'127.0.0.1')
  }
  listen(firstPort)
}
module.exports={loadSessions,detect,models}
if(require.main===module)main().catch(error=>{console.error(error);process.exitCode=1})
