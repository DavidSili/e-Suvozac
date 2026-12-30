const {test}=require('node:test')
const assert=require('node:assert/strict')
const fs=require('node:fs')
const path=require('node:path')
const {assignSplits,validate,proposals,exportSet}=require('./training.cjs')
const {classes}=require('./catalog.js')

const defaults={width:100,height:200,revision:0}
test('Kadar #1 - 460 prihvata horizontalnu strelicu kao nacrt i završen kadar',()=>{
  for(const code of ['ONE_WAY_LEFT','ONE_WAY_RIGHT','TAXI_STOP']){
    const frame={width:720,height:1280,revision:1}
    const items=[{code,status:'confirmed',box:[0,652,41,13]}]
    const draft=validate(frame,{items,complete:false})
    const saved=validate({...frame,...draft},{items:draft.items,complete:true})
    assert.equal(saved.items[0].code,code)
    assert.equal(saved.revision,3)
  }
})
const sign={code:'HEIGHT_LIMIT',status:'confirmed',box:[20,40,40,60],value:'4,5 m'}
test('Preklopljeni okviri oba modela daju jedan nepotvrđen predlog',()=>{
  const hit={label:'50',score:.55,box:sign.box}
  const items=proposals([[hit],[{...hit,label:'UNKNOWN',score:.9},{...hit,score:.35}]])
  assert.equal(items.length,1)
  assert.equal(items[0].code,'SPEED_50')
  assert.equal(items[0].status,'pending')
  assert.throws(()=>validate(defaults,{items,complete:true}))
})
test('Završen kadar zahteva potvrđenu klasu ili odbačen predlog i ispravne koordinate',()=>{
  for(const bad of [{code:'UNKNOWN'},{code:'missing'},{box:[90,40,40,60]},{box:[0,0,1,0]}]){
    assert.throws(()=>validate(defaults,{items:[{...sign,...bad}],complete:true}))
  }
  assert.equal(validate(defaults,{items:[sign],complete:true}).items[0].value,'4,5 m')
  assert.equal(validate(defaults,{items:[],complete:true}).complete,true)
})
test('Glavni semafor i dodatna sekcija čuvaju se kao dva okvira',()=>{
  for(const code of ['GREEN_ARROW_RIGHT','GREEN_ARROW_LEFT','ARROW_SIGNAL_OFF']){
    const items=[{...sign,code:'RED_YELLOW_SIGNAL',box:[10,10,10,30]},
      {...sign,code,box:[20,30,10,10]}]
    assert.deepEqual(validate(defaults,{items,complete:true}).items.map(i=>i.code),['RED_YELLOW_SIGNAL',code])
  }
})
test('Podela ne razdvaja istu vožnju i ostaje stabilna kada stigne nova',()=>{
  const rides=['b','b','c','d'].map(group=>({group}))
  const split=assignSplits(rides,{})
  assert.deepEqual(split,{b:'train',c:'val',d:'test'})
  assert.equal(assignSplits([...rides,{group:'a'}],split).b,'train')
})
test('YOLO izvoz normalizuje koordinate, čuva prazan kadar i izostavlja nacrte',async()=>{
  const tmp=fs.mkdtempDisposableSync(path.join(__dirname,'../.tools/export-test-'))
  try{
    const base=tmp.path
    fs.mkdirSync(path.join(base,'images'))
    const frames=['a','b','c'].map((key,i)=>({...defaults,key,group:key,ext:'.jpg',complete:i!==2,
      items:[i===1?{...sign,status:'rejected'}:sign]}))
    for(const f of frames)fs.writeFileSync(path.join(base,'images',f.key+f.ext),'fixture')
    const {dir,count}=await exportSet(base,frames)
    assert.deepEqual(count,{train:1,val:1,test:0})
    const get=n=>fs.readFileSync(path.join(dir,n),'utf8')
    assert.equal(get('labels/train/a.txt'),classes.get('HEIGHT_LIMIT').index+' 0.40000000 0.35000000 0.40000000 0.30000000')
    assert.equal(get('labels/val/b.txt'),'')
    assert.equal(JSON.parse(get('manifest.json')).manifest[0].annotations[0].value,'4,5 m')
    assert.match(get('data.yaml'),/HEIGHT_LIMIT/)
  }finally{tmp.remove()}
})
