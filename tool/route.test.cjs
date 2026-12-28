const {test}=require('node:test')
const assert=require('node:assert/strict')
const {scoreFrame,compareThresholds}=require('./route.js')
const box=[0,0,40,40]
const speed={box,code:'RS:II-30',value:'30'}
const hit={box,label:'30',score:.85}
const {summarizeSigns}=require('./route.js')

test('Pregled po znaku odvaja promašaje, pogrešne brojeve i višak',()=>{
  const frame=(expected,hits)=>({expected,scores:[scoreFrame(expected,hits,.4,false)]})
  const rows=summarizeSigns([frame([speed],[hit]),frame([speed],[]),
    frame([speed],[{...hit,label:'50'}]),frame([],[{...hit,label:'50'}])],0)
  assert.deepEqual(rows[0],{label:'30',expected:3,found:2,missed:1,correct:1,wrong:1,
    extra:0,confusions:[{label:'50',count:1}]})
  assert.equal(rows[1].extra,1)
  assert.equal(rows[1].expected,0)
})

test('Oznake generičkog modela i nepoznati znakovi imaju zasebno ocenjivanje',()=>{
  const expected=[{box,code:'UNKNOWN'}]
  const scores=[scoreFrame(expected,[hit],.4,false),
    scoreFrame(expected,[{...hit,label:'TRAFFIC_LIGHT'}],.4,true)]
  const frames=[{expected,scores}]
  assert.equal(summarizeSigns(frames,0)[0].correct,null)
  assert.equal(summarizeSigns(frames,1)[0].wrong,1)
  assert.equal(summarizeSigns(frames,1)[0].confusions[0].label,'TRAFFIC_LIGHT')
})
const {validateThresholds}=require('./route.js')

function validationSample(id){
  const frames=[{id,routeId:id,lighting:'dark',captureReason:'interval',expected:[speed],
    hits:[[{...hit,score:.35}],[]]}]
  return {frames,models:['a','b'],sha256:['hash1','hash2'],iou:.5,...summarizeRoute(frames)}
}

test('Druga vožnja meri zamrznuti prag bez podešavanja na novim kadrovima',()=>{
  const a=validationSample('prva'),b=validationSample('druga')
  a.byLighting.dark.suggestions[0].threshold=.25
  const {rows}=validateThresholds(a,b)
  assert.equal(rows.length,4)
  assert.equal(rows[0].threshold,.25)
  assert.equal(rows[0].baseline.missed,1)
  assert.equal(rows[0].result.missed,0)
  assert.equal(rows[1].result,undefined)
  assert.equal(rows[2].intervalOnly,true)
  a.intervalOnly=true
  assert.equal(validateThresholds(a,b).rows[0].threshold,.35)
})

test('Poređenje odbija preklapanje, različite modele i neispravne pragove',()=>{
  const a=validationSample('prva'),b=validationSample('druga')
  assert.throws(()=>validateThresholds(a,a),/dele vožnju/)
  assert.throws(()=>validateThresholds({...a,routeId:'druga'},b),/dele vožnju/)
  assert.throws(()=>validateThresholds({...a,sha256:[]},b),/verzije/)
  assert.throws(()=>validateThresholds({...a,stopped:true},b),/Završi/)
  a.byLighting.dark.suggestions[0].threshold=.132
  assert.throws(()=>validateThresholds(a,b),/Neispravan prag/)
})
const {estimateLighting,compareLighting,summarizeRoute,suggestThresholds}=require('./route.js')

test('Periodični uzorak izostavlja detekcije i stare kadrove bez razloga čuvanja',()=>{
  const frame={lighting:'dark',expected:[speed],hits:[[hit],[]]}
  const report=summarizeRoute([frame,{...frame,captureReason:'interval'},
    {...frame,lighting:'bright',captureReason:'detection'}])
  assert.equal(report.count,3)
  assert.equal(report.interval.count,1)
  assert.equal(report.interval.byLighting.dark.suggestions[0].threshold,.4)
  assert.equal(report.interval.byLighting.bright,undefined)
  assert.equal(report.interval.suggestions[1],null)
  assert.equal(summarizeRoute([frame]).interval,null)
})

test('F1 uklanja slab višak, a kod jednakog rezultata bira više pogodaka',()=>{
  const result=summarizeRoute([{lighting:'dark',expected:[speed],
    hits:[[hit,{...hit,score:.55,box:[50,50,40,40]}],[]]}])
  assert.equal(result.suggestions[0].threshold,.6)
  assert.equal(result.suggestions[0].f1,1)
  const scores=[{found:1,missed:1,extra:0},{found:2,missed:0,extra:2}]
  const rows=scores.map((s,i)=>({threshold:i?.2:.4,totals:[s,s]}))
  assert.equal(suggestThresholds(rows)[0].threshold,.2)
  assert.equal(suggestThresholds(rows.reverse())[0].threshold,.2)
})

test('Osvetljenje prati pragove i uzorkovanje telefona',()=>{
  for(const [v,label] of [[64,'dark'],[65,'normal'],[149,'normal'],[150,'bright']]){
    assert.equal(estimateLighting([v,v,v,255]),label)
  }
  const pixels=new Uint8Array(252*4)
  pixels[251*4+1]=255
  assert.equal(estimateLighting(pixels),'dark')
  pixels[251*4]=255
  assert.equal(estimateLighting(pixels),'normal')
})

test('Grupe odvajaju promašaje i višak čak i na praznim kadrovima',()=>{
  const groups=compareLighting([
    {lighting:'dark',expected:[speed],hits:[[],[hit]]},
    {lighting:'bright',expected:[],hits:[[hit],[]]}
  ])
  assert.equal(groups.dark.objects,1)
  assert.equal(groups.dark.comparison[7].totals[0].missed,1)
  assert.equal(groups.dark.comparison[7].totals[0].extra,0)
  assert.equal(groups.bright.comparison[7].totals[0].extra,1)
  assert.equal(groups.normal,undefined)
})

test('Poređenje pragova uključuje prazne kadrove i ne menja detekcije',()=>{
  const frames=[
    {expected:[speed],hits:[[hit],[{...hit,label:'UNKNOWN',score:.3}]]},
    {expected:[],hits:[[{...hit,score:.2}],[]]}
  ]
  const original=structuredClone(frames)
  const comparison=compareThresholds(frames)
  assert.equal(comparison.length,19)
  assert.equal(comparison[0].totals[0].extra,1)
  assert.equal(comparison[7].threshold,.4)
  assert.equal(comparison[7].totals[0].extra,0)
  assert.equal(comparison[7].totals[1].missed,1)
  assert.equal(comparison[16].totals[0].found,1)
  assert.equal(comparison[18].totals[0].missed,1)
  assert.deepEqual(frames,original)
})

test('Isti znak se računa jednom, sa najvećom pouzdanošću',()=>{
  const score=scoreFrame([speed],[{...hit,label:'50',score:.6},hit],.4,false)
  assert.equal(score.found,1)
  assert.equal(score.extra,1)
  assert.equal(score.wrong,0)
})
test('Pogrešan broj nije propušten okvir',()=>{
  const score=scoreFrame([speed],[{...hit,label:'50'}],.4,false)
  assert.equal(score.wrong,1)
  assert.equal(score.missed,0)
  assert.equal(score.extra,0)
})
test('D-FINE razlikuje znak od semafora bez čitanja broja',()=>{
  const predictions=[{...hit,label:'UNKNOWN'}]
  assert.equal(scoreFrame([speed],predictions,.4,true).wrong,0)
  assert.equal(scoreFrame([{box,code:'RED_SIGNAL'}],predictions,.4,true).wrong,1)
})
test('Prazan kadar i prag pouzdanosti',()=>{
  assert.equal(scoreFrame([], [hit],.85,false).extra,1)
  assert.equal(scoreFrame([speed],[hit],.86,false).missed,1)
})
test('Okvir sa tačno 50% preklapanja ulazi u rezultat',()=>{
  assert.equal(scoreFrame([speed],[{...hit,box:[0,0,20,40]}],.4,false).found,1)
  assert.equal(scoreFrame([speed],[{...hit,box:[0,0,19,40]}],.4,false).found,0)
})
