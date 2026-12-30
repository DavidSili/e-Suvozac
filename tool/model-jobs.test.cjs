const {test}=require('node:test')
const assert=require('node:assert/strict')
const path=require('node:path')
const fs=require('node:fs')
const {modelJobs}=require('./model-jobs.cjs')
const {catalog}=require('./catalog.js')
function fixture(t){
  const temp=fs.mkdtempDisposableSync(path.join(__dirname,'../.tools/job-test-'))
  t.after(()=>temp.remove())
  const jobs=modelJobs(temp.path)
  function add(dir,id,data){
    const folder=path.join(temp.path,dir,id)
    fs.mkdirSync(folder,{recursive:true})
    for(const [name,value] of Object.entries(data))
      fs.writeFileSync(path.join(folder,name+'.json'),JSON.stringify(value))
  }
  return {jobs,add}
}
test('Trening bez označene validacije ili sa nepoznatom verzijom se odbija',t=>{
  const {jobs,add}=fixture(t)
  const options={source:'123',batch:4,epochs:1}
  add('exports','123',{manifest:{objects:{train:3,val:0},catalog}})
  assert.throws(()=>jobs.start(options),/oznake/)
  add('exports','124',{manifest:{objects:{train:3,val:2},catalog}})
  assert.throws(()=>jobs.start({...options,source:'124',parent:'../'}),/verzija/)
  assert.throws(()=>jobs.start({...options,epochs:0}),/epoha/)
})
test('Istorija prepoznaje aktivan proces i ne dozvoljava paralelni trening',t=>{
  const {jobs,add}=fixture(t)
  add('runs','123',{job:{epochs:2},progress:{epoch:1,pid:process.pid}})
  add('runs','122',{job:{epochs:1},progress:{epoch:1,status:'done'}})
  assert.deepEqual(jobs.versions().map(v=>v.status),['running','done'])
  assert.throws(()=>jobs.start({epochs:1,batch:2}),/u toku/)
})
test('Android i panel koriste identične indekse klasa',()=>{
  assert.equal(catalog[56].id,'BUS_STOP')
  const dart=fs.readFileSync(path.join(__dirname,'../lib/local_model.dart'),'utf8')
  const labels=Array.from(dart.matchAll(/^\s*'([A-Z0-9_]+)',/gm),m=>m[1])
  assert.deepEqual(labels,catalog.map(c=>c.id))
})
