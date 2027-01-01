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
  let page='quality',result,manifest,watch,timer,sequence=0,models=[],byKey
  let quality,diversity=false
  const stars=new Set(['SPEED_30','SPEED_40','SPEED_50','SCHOOL','SCHOOL_END','YELLOW_SIGNAL'])
  const target=$('qualityTarget')
  try{
    const prefs=JSON.parse(localStorage.getItem('qualityPrefs'))
    if(Array.isArray(prefs?.stars)){
      stars.clear()
      for(const id of prefs.stars)stars.add(id)
      target.value=prefs.target||50
    }
  }catch{}
  function saveQuality(){
    try{localStorage.setItem('qualityPrefs',JSON.stringify({stars:[...stars],target:+target.value}))}
    catch{info('Pregledač ne dozvoljava čuvanje prioriteta.')}
  }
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
  function showQuality(){
    if(!quality)return
    const {rows,parts,missingGPS,annotated,missingImage}=quality
    const goal=+target.value,mode=$('qualityFilter').value,term=norm($('qualitySearch').value)
    const entries=catalog.map(c=>({c,train:0,val:0,test:0,frames:0,...rows[c.id],star:stars.has(c.id)}))
    entries.sort((a,b)=>Number(b.star)-Number(a.star)||a.train-b.train||a.c.title.localeCompare(b.c.title,'sr'))
    const filtered=entries.filter(r=>norm(r.c.title+' '+r.c.id).includes(term)&&
      ({all:true,priority:r.star,missing:r.train<goal,val:!r.val,test:!r.test,repeat:r.repeated>0})[mode])
    info('Završeni kadrovi · trening '+parts.train+' · validacija '+parts.val+' · test '+parts.test+
      '   |   Ispod cilja '+entries.filter(r=>r.train<goal).length+' / '+entries.length+
      (diversity?'   |   Bez pouzdanog GPS-a '+missingGPS+' / '+annotated+(missingImage?' · Bez slike '+missingImage:''):''))
    const recommendations=document.createElement('div')
    recommendations.className='qualityNext'
    const title=document.createElement('b')
    title.textContent='Za sledeću vožnju'
    recommendations.append(title)
    for(const r of entries.filter(r=>r.train<goal).slice(0,5)){
      const chip=button(r.c.title+' · još '+(goal-r.train),()=>selectClass(r.c.id))
      chip.disabled=!r.frames
      recommendations.append(chip)
    }
    if(recommendations.children.length===1)recommendations.append('Cilj je dostignut za sve znakove.')
    body.append(recommendations)
    if(!filtered.length){body.append('Nema znakova za izabrani filter.');return}
    const row=table(diversity?
      ['Znak','Kadrovi','Grupe','Lokacije','Tamno / normalno / svetlo / bez podatka','Mali / srednji / veliki','Slični kadrovi']:
      ['Znak','Trening','Validacija','Test','Do cilja','Zastupljenost u treningu'])
    for(const r of filtered){
      const id=r.c.id,cell=document.createElement('div')
      cell.className='qualityName'
      const star=button(r.star?'★':'☆',()=>{
        if(stars.has(id))stars.delete(id);else stars.add(id)
        renderStats();saveQuality()
      })
      star.setAttribute('aria-pressed',String(r.star))
      star.title=(r.star?'Ukloni iz prioriteta · ':'Dodaj u prioritete · ')+r.c.title
      star.setAttribute('aria-label',star.title)
      const open=button(r.c.title,()=>selectClass(id))
      open.insertAdjacentHTML('afterbegin',icon(r.c))
      open.disabled=!r.frames&&!frames.some(f=>f.items.some(t=>matchesSign(t,id)))
      cell.append(star,open)
      if(diversity){
        row(cell,r.frames,r.groups||0,r.places||'—',r.frames?[r.dark,r.normal,r.bright,r.unknown].join(' / '):'—',
          r.frames?[r.small,r.medium,r.large].join(' / '):'—',r.repeated||0)
      }else{
        const level=[20,50,100,300,Infinity].findIndex(n=>r.train<n)
        const badge=document.createElement('span')
        badge.className='qualityLevel q'+level
        badge.textContent=['Kritično','Nedovoljno','Za početak','Dobro','Proveri raznovrsnost'][level]
        const tr=row(cell,r.train,r.val,r.test,Math.max(0,goal-r.train),badge)
        if(!r.val)tr.cells[2].className='qualityGap'
        if(!r.test)tr.cells[3].className='qualityGap'
      }
    }
  }
  $('qualitySearch').oninput=()=>{body.scrollTop=0;renderStats()}
  $('qualityFilter').onchange=()=>{body.scrollTop=0;renderStats()}
  $('qualityView').onclick=()=>{
    diversity=!diversity
    txt('qualityView',diversity?'Zastupljenost':'Raznovrsnost')
    renderStats()
  }
  target.onchange=()=>{
    target.value=Math.min(10000,Math.max(1,Math.round(+target.value||50)))
    renderStats();saveQuality()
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
    $('qualityOptions').hidden=page!=='quality'
    $('analysisOptions').hidden=page==='data'||page==='quality'
    $('partLabel').hidden=page==='audit'
    $('sideLabel').hidden=page!=='matrix'
    $('issueLabel').hidden=$('scoreLabel').hidden=page!=='audit'
    for(const b of $('statTabs').children)b.classList.toggle('active',b.dataset.page===page)
    if(page==='quality')showQuality()
    else if(page==='data')distribution()
    else if(page==='audit')audit()
    else compare()
  }
  async function load(){
    const seq=++sequence
    body.replaceChildren();info('Učitavanje…')
    try{
      if(page==='quality'){
        info('Računam kvalitet kolekcije. Prva provera slika može potrajati…')
        const data=await api('quality')
        if(seq!==sequence)return
        quality=data
      }else if(page==='data'){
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
