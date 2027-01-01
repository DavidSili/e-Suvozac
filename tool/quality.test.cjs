const {test}=require('node:test')
const assert=require('node:assert/strict')
const {coordinates,summarize}=require('./quality.cjs')
const {assignSplits}=require('./training.cjs')
const sign={code:'STOP',status:'confirmed',box:[0,0,20,40]}
const frame=(key,group='a',items=[sign])=>({key,group,items,complete:true,
  width:720,height:1280,lighting:'dark',time:new Date(key*1000).toISOString()})

test('Samo potvrđene oznake završenih kadrova, podela kao pri izvozu',()=>{
  const frames=[frame(1,'a',[sign,sign,{...sign,status:'rejected'}]),frame(2,'b'),
    frame(3,'c',[]),{...frame(4,'d'),complete:false}]
  const result=summarize(frames,assignSplits(frames.filter(f=>f.complete),{}),{})
  assert.deepEqual(result.parts,{train:1,val:1,test:1})
  const r=result.rows.STOP
  assert.deepEqual([r.train,r.val,r.test,r.frames,r.groups,r.dark,r.small],[2,1,0,2,2,2,3])
  assert.equal(result.missingGPS,2)
  assert.equal(result.missingImage,2)
})

test('Lokacije se grupišu po približnoj udaljenosti i ne izlažu koordinate',()=>{
  const gps=coordinates({latitude:46,longitude:19,accuracyMeters:10})
  assert.equal(coordinates({latitude:46,longitude:19,accuracyMeters:31}),null)
  assert.equal(coordinates(null),null)
  const result=summarize([frame(1),frame(2),frame(3)],{a:'train'},
    {1:{gps},2:{gps:[46.0001,19]},3:{gps:[46.001,19]}})
  assert.equal(result.rows.STOP.places,2)
  assert.equal(JSON.stringify(result).includes('46.001'),false)
})

test('Slični kadrovi moraju biti bliski u vremenu i deliti grupu i znak',()=>{
  const frames=[frame(1),frame(2),frame(3),frame(9),frame(10,'b'),frame(11,'b',[]),frame(12,'b')]
  const features=Object.fromEntries(frames.map(f=>[f.key,{thumb:Buffer.from([f.key==1?15:0,0])}]))
  const r=summarize(frames,{a:'train',b:'val'},features).rows.STOP
  assert.equal(r.repeated,1)
  assert.equal(r.frames,6)
})
