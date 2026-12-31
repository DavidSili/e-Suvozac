'use strict'
;(()=>{
  const panel=$('statistics'),body=$('statBody'),replay=$('analysisReplay')
  const label=id=>classes.get(id)?.title||id||'Bez oznake'
  const stamp=id=>id.slice(0,10)+' '+id.slice(11,19).replaceAll('-',':')+' UTC'
  const pct=(n,d)=>d?(100*n/d).toFixed(1)+'%':'—'
  const info=s=>txt('statInfo',s)
  const error=e=>info(e.message||String(e))
  const kinds={duplicate:'Duplikat',overlap:'Preklapanje',class:'Različite klase',missing:'Moguće propušteno',location:'Položaj okvira'}
  const title=m=>stamp(m.id)+' · '+m.sha256.slice(0,8)
  let page='data',result,manifest,watch,timer,sequence=0,models=[],byKey
  function table(headers){
    const t=document.createElement('table')
    const head=t.createTHead().insertRow()
    for(const h of headers){const th=document.createElement('th');th.textContent=h;head.append(th)}
    const rows=t.createTBody()
    body.append(t)
    return (...values)=>{
      const row=rows.insertRow()
      for(const v of values)row.insertCell().append(v)
      return row
    }
  }
  function selectClass(id){
    panel.close()
    $('route').value='';$('filter').value='order';$('number').value='';$('signFilter').value=id
    filter()
  }
  function distribution(){
    const done=frames.filter(f=>f.complete)
    const empty=done.filter(f=>!f.items.some(i=>i.status==='confirmed')).length
    const counts=analysis.distribution(manifest?.manifest||[],frames)
    const threshold=Math.max(1,+$('rare').value||1)
    const ids=new Set(manifest?.catalog.map(c=>c.id))
    const entries=catalog.map(c=>({c,...(counts.get(c.id)||{live:0,train:0,val:0,test:0})}))
    const value=r=>manifest?r.train:r.live
    const max=Math.max(1,...entries.map(value))
    const rare=entries.filter(r=>value(r)<threshold)
    info('Završeno '+done.length+' / '+frames.length+' · Bez znakova '+empty+' · Vožnje i grupe '+new Set(done.map(f=>f.group)).size+
      ' · Zastupljeno '+entries.filter(r=>r.live).length+' / '+entries.length+' · Ispod praga '+rare.length+
      (manifest?' · Stubac i prag se odnose na trening izabranog izvoza.':' · Stubac i prag se odnose na sadašnju kolekciju.')+
      ' Klik na znak otvara kadrove u kolekciji.')
    const row=table(['Znak','Sada','Trening','Validacija','Test','Zastupljenost'])
    for(const r of ($('rareOnly').checked?rare:entries).sort((a,b)=>value(a)-value(b)||a.c.title.localeCompare(b.c.title,'sr'))){
      const bar=document.createElement('progress');bar.max=max;bar.value=value(r)
      const b=button(r.c.title,()=>selectClass(r.c.id))
      b.insertAdjacentHTML('afterbegin',icon(r.c))
      const tr=row(b,r.live,...['train','val','test'].map(part=>ids.has(r.c.id)?r[part]:'—'),bar)
      if(value(r)<threshold)tr.className='rare'
      if(manifest&&!ids.has(r.c.id))tr.title='Znak nije bio u katalogu ovog izvoza.'
    }
  }
  function describe(issue){
    return [issue.item&&label(issue.item.code),issue.other&&label(issue.other.code),
      issue.hit&&label(issue.hit.code)+' · '+pct(issue.hit.score,1)].filter(Boolean).join(' → ')
  }
  function inspect(issue){
    const f=byKey.get(issue.key)
    if(!f||failed)return
    panel.close()
    $('route').value='';$('filter').value='order';$('number').value='';$('signFilter').value=''
    finding={...issue}
    filter(f.key)
    const idx=f.items.findIndex(t=>t.status!=='rejected'&&t.code===issue.item?.code&&t.box.every((n,i)=>n===issue.item.box[i]))
    if(idx>=0)selected=idx
    const box=issue.hit?.box||issue.item?.box
    const block=$('finding')
    block.hidden=false
    block.replaceChildren((kinds[issue.kind]||'Replay')+' · '+describe(issue))
    if(issue.hit)block.append(' · Roze okvir prikazuje predlog modela.')
    if(issue.kind==='missing'){
      const add=button('Dodaj kao predlog',()=>{
        if(failed||!photo||frame!==f)return
        edit(()=>{
          selected=f.items.length
          f.items.push({code:issue.hit.code,box:[...box],status:'pending'})
        })
        add.disabled=true
      })
      block.append(add)
    }
    block.append(button('Nazad na pregled',()=>{finding=null;block.hidden=true;draw();$('stats').click()}))
    finding.onPhoto=()=>{
      if(frame!==f||!photo||!box)return
      const [x,y,w,h]=box
      const initial=Math.min(canvas.width/photo.width,canvas.height/photo.height)
      if(initial>0){
        zoom=Math.max(1,Math.min(8,100/(Math.max(w,h)*initial)))
        offset=[(photo.width/2-x-w/2)*zoom*initial,(photo.height/2-y-h/2)*zoom*initial]
      }
      render()
    }
    render()
  }
  function showIssues(issues){
    const row=table(['Kadar','Nalaz','Oznaka i predlog','Preklapanje'])
    for(const issue of issues){
      const f=byKey.get(issue.key)
      if(f)row(button(frameLabel(f),()=>inspect(issue)),kinds[issue.kind]||'Replay',describe(issue),
        issue.iou?pct(issue.iou,1):'—')
    }
  }
  function audit(){
    const predictions=new Map(result?.frames.map(f=>[f.key,f.new]))
    const all=analysis.audit(frames,predictions,+$('minScore').value/100)
    const issues=all.filter(i=>!$('issueKind').value||i.kind===$('issueKind').value)
    const done=frames.filter(f=>f.complete)
    info('Nalaza '+issues.length+' · Završeni kadrovi '+done.length+' · Provereno desnim modelom '+done.filter(f=>predictions.has(f.key)).length+
      (result?' ('+stamp(result.new)+')':'')+
      '. Preklapanja se proveravaju u celoj kolekciji. Model daje predloge samo za kadrove iz izabranog replay-a. Oznake menjaš ručno.')
    showIssues(issues)
  }
  function compare(){
    if(!result){info('Pokreni analizu ili izaberi sačuvani replay.');return}
    const rows=result.frames.filter(f=>f.part!=='unlabeled'&&($('part').value==='all'||f.part===$('part').value))
    const same=result.old===result.new
    info(rows.length+' kadrova · Levo '+stamp(result.old)+' · Desno '+stamp(result.new)+
      ' · Oznake iz izvoza desnog modela · Pouzdanost ≥ 40% · IoU ≥ 50%. '+
      'Poređenje uključuje sve klase, čak i one koje stariji model nije učio. Za nezavisnu ocenu koristi test.'+
      (same?' Izabran je isti model na obe strane.':''))
    if(!rows.length){info('U ovom replay-u nema kadrova za izabrani skup. Izaberi drugi skup ili pokreni analizu svih paketa.');return}
    if(page==='matrix'){
      const {matrix,counts}=analysis.evaluate(rows,$('matrixSide').value)
      const ids=[...counts.keys()].sort((a,b)=>label(a).localeCompare(label(b),'sr'))
      ids.push('')
      const row=table(['Oznaka ↓ / Model →',...ids.map(id=>label(id)||'')])
      body.firstChild.className='confusion'
      for(const id of ids){
        row(id?label(id):'Bez oznake',...ids.map(pred=>{
          const matches=matrix.get(id)?.get(pred)
          if(!matches)return '·'
          const b=button(matches.length,()=>{
            body.replaceChildren(button('← Matrica',renderStats))
            showIssues(matches)
          })
          b.className=id===pred?'correct':'mistake'
          b.title=(id?label(id):'Bez oznake')+' → '+(pred?label(pred):'Nije otkriveno')
          return b
        }))
      }
      body.firstChild.tHead.rows[0].lastChild.textContent='Nije otkriveno'
      return
    }
    const left=analysis.evaluate(rows,'old').counts,right=analysis.evaluate(rows,'new').counts
    const row=table(['Znak','Oznake','Levo · preciznost','Levo · odziv','Desno · preciznost','Desno · odziv','Tačno levo → desno'])
    const metrics=m=>[pct(m?.correct,m?.found),pct(m?.correct,m?.total)]
    for(const c of catalog){
      const l=left.get(c.id),r=right.get(c.id)
      if(l||r)row(c.title,r?.total||0,...metrics(l),...metrics(r),(l?.correct||0)+' → '+(r?.correct||0))
    }
  }

  function renderStats(){
    body.replaceChildren()
    $('dataOptions').hidden=page!=='data'
    $('analysisOptions').hidden=page==='data'
    $('partLabel').hidden=page==='audit'
    $('sideLabel').hidden=page!=='matrix'
    $('issueLabel').hidden=$('scoreLabel').hidden=page!=='audit'
    for(const b of $('statTabs').children)b.classList.toggle('active',b.dataset.page===page)
    if(page==='data')distribution()
    else if(page==='audit')audit()
    else compare()
  }
  async function load(){
    const seq=++sequence
    body.replaceChildren();info('Učitavanje…')
    try{
      if(page==='data'){
        const id=$('snapshot').value
        const data=id?await api('jobs/manifest/'+id):null
        if(seq!==sequence)return
        manifest=data
      }else{
        const id=replay.value
        const data=id?await api('replay/result/'+id):null
        if(seq!==sequence)return
        result=data
      }
      renderStats()
    }catch(e){if(seq===sequence)error(e)}
  }
  function fill(select,options,fallback){
    const prev=select.value
    select.replaceChildren(...options)
    select.value=prev&&options.some(o=>o.value===prev)?prev:fallback
  }
  async function pollAnalysis(){
    clearTimeout(timer)
    try{
      const state=await api('replay/list')
      if(!panel.open)return
      const {active,history}=state
      const running=active?.running
      models=state.models
      const options=()=>models.map(m=>new Option(title(m),m.id))
      const newest=models[0]
      if($('candidate').options[0]?.value!==newest?.id){
        $('candidate').replaceChildren(...options())
        $('baseline').replaceChildren(...options())
        $('baseline').value=models.find(m=>m.id===newest?.parent)?.id||models[1]?.id||newest?.id||''
      }
      const model=id=>models.find(m=>m.id===id)?.sha256.slice(0,8)||id
      fill(replay,[new Option('Bez modela · samo okviri',''),...history.map(h=>
        new Option((h.batch?'#'+h.batch:'Svi paketi')+' · '+date(h.started)+' · '+model(h.old)+' → '+model(h.new),h.id))],
        result===null?'':history[0]?.id||'')
      $('compute').disabled=!!running||!models.length||!state.packages.length
      $('cancelCompute').hidden=!running||watch!==active.id
      txt('analysisProgress',running?'Replay · '+active.processed+' / '+(active.total||'…'):
        active?.error||(!models.length?'Potreban je završen model.':'Za analizu jednim modelom izaberi istu verziju u oba polja.'))
      if(running)timer=setTimeout(pollAnalysis,1800)
      else if(watch&&history.some(h=>h.id===watch)){
        replay.value=watch;watch=null;await load()
      }
    }catch(e){error(e)}
  }
  $('stats').onclick=async()=>{
    modal('statistics');info('Učitavanje…')
    try{
      await saveQueue
      if(failed)throw Error('Prvo sačuvaj izmene.')
      byKey=new Map(frames.map(f=>[f.key,f]))
      const list=await api('jobs/list')
      fill($('snapshot'),[new Option('Samo kolekcija',''),...list.datasets.map(d=>new Option(stamp(d.id),d.id))],list.datasets[0]?.id||'')
      await pollAnalysis()
      await load()
    }catch(e){error(e)}
  }
  $('compute').onclick=async()=>{
    $('compute').disabled=true
    try{
      const job=await api('replay/start',{batch:0,old:$('baseline').value,new:$('candidate').value})
      watch=job.id
      await pollAnalysis()
    }catch(e){$('compute').disabled=false;error(e)}
  }
  $('cancelCompute').onclick=async()=>{
    try{await api('replay/stop/'+watch,{});watch=null;await pollAnalysis()}catch(e){error(e)}
  }
  panel.onclose=()=>{clearTimeout(timer);sequence++}
  for(const b of $('statTabs').children)b.onclick=()=>{page=b.dataset.page;load()}
  replay.onchange=$('snapshot').onchange=load
  for(const id of ['rare','rareOnly','part','matrixSide','minScore','issueKind'])$(id).onchange=renderStats
})()
