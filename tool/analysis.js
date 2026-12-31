'use strict'
const analysis=(()=>{
  function overlap([x,y,w,h],[a,b,c,d]){
    const area=Math.max(0,Math.min(x+w,a+c)-Math.max(x,a))*
      Math.max(0,Math.min(y+h,b+d)-Math.max(y,b))
    return area/(w*h+c*d-area)
  }
  // Match each object once, independently of class, so a wrong class is one confusion.
  function match(truth,hits){
    const available=new Set(truth)
    const pairs=[]
    for(const hit of [...hits].sort((a,b)=>b.score-a.score)){
      let best=null,score=.5
      for(const item of available){
        const iou=overlap(item.box,hit.box)
        if(iou>=score){best=item;score=iou}
      }
      available.delete(best)
      pairs.push({item:best,hit})
    }
    for(const item of available)pairs.push({item,hit:null})
    return pairs
  }
  function evaluate(rows,side){
    const matrix=new Map(),counts=new Map()
    function stats(code){
      if(!counts.has(code))counts.set(code,{total:0,found:0,correct:0})
      return counts.get(code)
    }
    for(const f of rows){
      for(const {item,hit} of match(f.truth,f[side])){
        const actual=item?.code||'',predicted=hit?.code||''
        if(item)stats(actual).total++
        if(hit)stats(predicted).found++
        if(actual===predicted)stats(actual).correct++
        if(!matrix.has(actual))matrix.set(actual,new Map())
        const row=matrix.get(actual)
        if(!row.has(predicted))row.set(predicted,[])
        row.get(predicted).push({key:f.key,item,hit})
      }
    }
    return {counts,matrix}
  }
  function audit(frames,predictions,threshold){
    const issues=[]
    for(const f of frames){
      if(!f.complete)continue
      const truth=f.items.filter(i=>i.status==='confirmed')
      for(let i=0;i<truth.length;i++)for(let j=0;j<i;j++){
        const item=truth[i],other=truth[j],iou=overlap(item.box,other.box)
        if(iou>=.5)issues.push({key:f.key,kind:item.code===other.code&&iou>=.8?'duplicate':'overlap',item,other,iou})
      }
      const hits=predictions.get(f.key)
      if(!hits)continue
      for(const {item,hit} of match(truth,hits)){
        if(!hit||hit.score<threshold||item?.code===hit.code)continue
        if(!item&&f.items.some(t=>t.status==='rejected'&&overlap(t.box,hit.box)>=.5))continue
        const near=!item&&truth.find(t=>overlap(t.box,hit.box)>.2)
        issues.push({key:f.key,kind:item?'class':near?'location':'missing',item:item||near,hit})
      }
    }
    return issues
  }
  function distribution(manifest,frames){
    const counts=new Map()
    function add(code,part){
      if(!counts.has(code))counts.set(code,{live:0,train:0,val:0,test:0})
      counts.get(code)[part]++
    }
    for(const f of frames)if(f.complete)for(const t of f.items)if(t.status==='confirmed')add(t.code,'live')
    for(const f of manifest)for(const t of f.annotations)add(t.code,f.part)
    return counts
  }
  return {match,evaluate,audit,distribution}
})()
if(typeof module!=='undefined')module.exports=analysis
