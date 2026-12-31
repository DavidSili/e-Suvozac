const {test}=require('node:test')
const assert=require('node:assert/strict')
const {distribution,audit,evaluate}=require('./analysis.js')
const t=(code,x=0,status='confirmed')=>({box:[x,0,20,20],status,code})
const hit=(code,x=0,score=.9)=>({...t(code,x),score})
test('Statistika odvaja izvoz od izmenjene kolekcije i preskače nacrte',()=>{
  const stats=distribution([{part:'test',annotations:[t('A')]}],[
    {complete:true,items:[t('B'),t('C',0,'rejected')]},{complete:false,items:[t('D')]}])
  assert.equal(stats.get('A').test,1)
  assert.equal(stats.get('B').live,1)
  assert.equal(stats.size,2)
})
test('Matrica razlikuje zamenu klase, višak i promašaj, bez dvostrukog uparivanja',()=>{
  const {counts,matrix}=evaluate([{key:'k',truth:[t('A'),t('B',50),t('A',80)],
    new:[hit('B',0,.6),hit('A'),hit('A',50)]}],'new')
  assert.deepEqual(counts.get('A'),{total:2,found:2,correct:1})
  for(const [a,b] of [['A','A'],['A',''],['','B'],['B','A']])assert.equal(matrix.get(a).get(b).length,1)
})
test('Provera ne menja oznake i poštuje odbačene predloge i prag',()=>{
  const frames=[{key:'k',complete:true,items:[t('A'),t('A',1),t('B',2),t('D',90,'rejected')]}]
  const original=structuredClone(frames)
  const issues=audit(frames,new Map([['k',[hit('C'),hit('B',50),hit('D',90),hit('A',130,.5)]]]),.6)
  assert.deepEqual(issues.map(i=>i.kind),['duplicate','overlap','overlap','class','missing'])
  assert.deepEqual(frames,original)
  assert.equal(audit(frames,new Map(),.6).length,3)
})
test('Blizak predlog traži proveru položaja umesto dodavanja drugog okvira',()=>{
  const issues=audit([{key:'k',complete:true,items:[t('A')]}],new Map([['k',[hit('A',9)]]]),.6)
  assert.equal(issues[0].kind,'location')
})
