'use strict'
;(()=>{
  const panel=$('replayPanel'),view=$('replayView'),batch=$('replayBatch'),left=$('replayOld'),right=$('replayNew')
  let timer,state,busy=false,watch,opening=0
  const message=t=>txt('replayStatus',t)
  const modelName=m=>m.id.slice(0,10)+' '+m.id.slice(11,16).replace('-',':')+' UTC · '+m.sha256.slice(0,12)
  function options(){
    const running=!!state?.active?.running
    for(const input of [batch,left,right])input.disabled=busy||running
    $('startReplay').disabled=busy||running||!batch.value||!left.value||!right.value||left.value===right.value
    $('stopReplay').hidden=!running
    $('replayProgress').hidden=!running
    if(!running&&!busy)message(!batch.value?'Prvo uvezi ZIP paket.':!right.value||left.value===right.value?'Za poređenje izaberi dva različita završena modela.':'')
  }
  function back(){
    opening++
    view.hidden=true
    view.removeAttribute('srcdoc')
    $('backReplay').hidden=true
    $('replayOptions').hidden=false
  }
  async function open(id){
    const seq=++opening
    try{
      const [data,template]=await Promise.all([api('replay/result/'+id),fetch('/replay.html').then(r=>r.text())])
      if(!panel.open||seq!==opening)return
      data.labels=Object.fromEntries(catalog.map(c=>[c.id,c.title]))
      data.panel=true
      view.srcdoc=template.replace('/*DATA*/',()=>JSON.stringify(data).replaceAll('<','\\u003c'))
      view.hidden=false
      $('backReplay').hidden=false
      $('replayOptions').hidden=true
    }catch(e){message(e.message)}
  }
  async function refresh(init=false){
    clearTimeout(timer)
    try{
      state=await api('replay/list')
      const {active,models,packages,history}=state
      if(init){
        batch.replaceChildren(new Option('Svi paketi',0),...packages.map((p,i)=>new Option('#'+(i+1)+' · '+p,i+1)))
        for(const select of [left,right])select.replaceChildren(...models.map(m=>new Option(modelName(m),m.id)))
        batch.value=String(active?.running?active.batch:packages.length)
        if(active?.running){left.value=active.old;right.value=active.new}
        else if(models.length>1)left.value=models.find(m=>m.id===models[0].parent)?.id||models[1].id
      }
      options()
      $('replayHistory').replaceChildren(...history.map(r=>button(
        (r.batch?'Paket #'+r.batch:'Svi paketi')+' · '+date(r.started)+' · '+[r.old,r.new].map(id=>models.find(m=>m.id===id)?.sha256.slice(0,12)||id).join(' → '),
        ()=>{watch=null;open(r.id)})))
      if(!history.length)txt('replayHistory','Još nema završenih poređenja.')
      if(active?.running){
        const bar=$('replayProgress')
        bar.max=active.total||1;bar.value=active.processed
        message(active.total?'Obrađeno '+active.processed+' / '+active.total:'Učitavanje modela…')
        if(panel.open)timer=setTimeout(refresh,1500)
      }else if(active?.error)message(active.error)
      else if(active?.cancelled)message('Replay prekinut.')
      else if(watch&&active?.id===watch){watch=null;open(active.id)}
    }catch(e){message(e.message)}
  }
  $('replay').onclick=()=>{modal('replayPanel');refresh(true)}
  $('backReplay').onclick=()=>{back();refresh()}
  panel.onclose=()=>{clearTimeout(timer);back();watch=null}
  for(const select of [batch,left,right])select.onchange=options
  $('startReplay').onclick=async()=>{
    busy=true;options()
    try{
      const r=await api('replay/start',{batch:Number(batch.value),old:left.value,new:right.value})
      watch=r.id
    }catch(e){busy=false;options();message(e.message);return}
    busy=false;refresh()
  }
  $('stopReplay').onclick=async()=>{
    try{await api('replay/stop/'+state.active.id,{});watch=null;refresh()}catch(e){message(e.message)}
  }
  window.addEventListener('message',e=>{
    if(!panel.open||e.source!==view.contentWindow||e.origin!==location.origin)return
    const item=frames.find(f=>f.key===e.data?.editReplay)
    if(!item||failed)return
    panel.close()
    $('route').value='';$('filter').value='order';$('number').value='';$('signFilter').value=''
    filter(item.key)
  })
})()
