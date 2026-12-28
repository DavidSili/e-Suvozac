'use strict'

function intersectionOverUnion([x,y,w,h],[u,v,p,q]){
  const area=Math.max(0,Math.min(x+w,u+p)-Math.max(x,u))*
    Math.max(0,Math.min(y+h,v+q)-Math.max(y,v))
  return area/(w*h+p*q-area)
}

function signLabel(s){
  return s.code==='RS:II-30'?String(s.value??'').trim():s.code
}

function canClassify(label,generic){
  return generic||!['UNKNOWN','TRAFFIC_LIGHT',''].includes(label)
}

function errorLabel(error){
  return error.expected?signLabel(error.expected):error.hit.label
}

function labelText(label){
  if(/^\d+$/.test(label))return label+' km/h'
  if(label==='UNKNOWN')return 'Znak'
  if(label==='TRAFFIC_LIGHT')return 'Semafor'
  return label||'Ograničenje bez broja'
}

function summarizeSigns(frames,modelIndex){
  const rows=new Map()
  const get=label=>{
    if(!rows.has(label))rows.set(label,{label,expected:0,missed:0,extra:0,wrong:0,confusions:new Map()})
    return rows.get(label)
  }
  for(const frame of frames){
    for(const s of frame.expected)get(signLabel(s)).expected++
    for(const error of frame.scores[modelIndex].errors){
      const row=get(errorLabel(error))
      if(!error.expected)row.extra++
      else if(!error.hit)row.missed++
      else{
        row.wrong++
        const predicted=error.hit.label
        row.confusions.set(predicted,(row.confusions.get(predicted)??0)+1)
      }
    }
  }
  return Array.from(rows.values(),row=>({
    ...row,found:row.expected-row.missed,
    correct:canClassify(row.label,modelIndex===1)?row.expected-row.missed-row.wrong:null,
    confusions:Array.from(row.confusions,([label,count])=>({label,count})).sort((a,b)=>b.count-a.count)
  })).sort((a,b)=>b.missed+b.wrong+b.extra-a.missed-a.wrong-a.extra||a.label.localeCompare(b.label,'sr',{numeric:true}))
}

// Match in descending confidence order. A box can explain only one object.
function scoreFrame(expected,hits,threshold,generic){
  const unmatched=new Set(expected)
  const errors=[]
  let found=0, extra=0, classified=0, wrong=0
  const light=label=>['GREEN_SIGNAL','RED_SIGNAL','TRAFFIC_LIGHT'].includes(label)
  const category=label=>light(label)?'TRAFFIC_LIGHT':'UNKNOWN'
  for(const hit of [...hits].sort((a,b)=>b.score-a.score)){
    if(hit.score<threshold)continue
    let best, overlap=.5
    for(const s of unmatched){
      const iou=intersectionOverUnion(s.box,hit.box)
      if(iou>=overlap){best=s;overlap=iou}
    }
    if(!best){
      extra++
      errors.push({kind:'Višak',hit})
      continue
    }
    unmatched.delete(best)
    found++
    const label=signLabel(best)
    if(!canClassify(label,generic))continue
    classified++
    if(generic?category(label)!==category(hit.label):label!==hit.label){
      wrong++
      errors.push({kind:'Pogrešna oznaka',expected:best,hit})
    }
  }
  for(const s of unmatched)errors.push({kind:'Propušteno',expected:s})
  return {found,missed:unmatched.size,extra,classified,wrong,errors}
}

function compareThresholds(frames){
  return Array.from({length:19},(_,i)=>{
    const threshold=(i+1)/20
    const totals=[0,1].map(model=>{
      const sum={found:0,missed:0,extra:0,wrong:0,classified:0}
      for(const f of frames){
        const score=scoreFrame(f.expected,f.hits[model],threshold,model===1)
        for(const key of Object.keys(sum))sum[key]+=score[key]
      }
      return sum
    })
    return {threshold,totals}
  })
}

const lightingNames={dark:'Tamno',normal:'Umereno',bright:'Svetlo'}

// Keep the sampling stride and cutoffs in sync with lib/collection_stats.dart.
function estimateLighting(pixels){
  let total=0,n=0
  for(let i=0;i+2<pixels.length;i+=4*251){
    total+=pixels[i]+2*pixels[i+1]+pixels[i+2]
    n++
  }
  const avg=total/(4*n)
  return avg<65?'dark':avg<150?'normal':'bright'
}

function suggestThresholds(comparison){
  return [0,1].map(i=>{
    let best=null
    for(const {threshold,totals} of comparison){
      const {found,missed,extra}=totals[i]
      if(!found)continue
      const f1=2*found/(2*found+missed+extra)
      const distance=t=>Math.abs(Math.round(t*100)-40)
      if(!best||f1>best.f1||(f1===best.f1&&
          (found>best.found||(found===best.found&&distance(threshold)<distance(best.threshold))))){
        best={threshold,f1,found,missed,extra}
      }
    }
    return best
  })
}

function summarizeFrames(frames){
  const comparison=compareThresholds(frames)
  return {count:frames.length,objects:frames.reduce((n,f)=>n+f.expected.length,0),
    comparison,suggestions:suggestThresholds(comparison)}
}

function compareLighting(frames){
  const groups={}
  for(const light of Object.keys(lightingNames)){
    const subset=frames.filter(f=>f.lighting===light)
    if(!subset.length)continue
    groups[light]=summarizeFrames(subset)
  }
  return groups
}

function summarizeRoute(frames){
  const interval=frames.filter(f=>f.captureReason==='interval')
  return {...summarizeFrames(frames),byLighting:compareLighting(frames),
    interval:interval.length?{...summarizeFrames(interval),byLighting:compareLighting(interval)}:null}
}

function validateThresholds(previous,current){
  if(!Array.isArray(previous?.frames)||!previous.frames.length||
    previous.frames.some(f=>typeof f?.id!=='string'||!f.id)||!previous.byLighting)
    throw Error('Izaberi JSON izveštaj završenog testa sa predlozima pragova.')
  if(previous.stopped||current.stopped)throw Error('Završi oba testa pre poređenja.')
  if(previous.iou!==current.iou||current.models.some((name,i)=>
      previous.models?.[i]!==name||!current.sha256[i]||previous.sha256?.[i]!==current.sha256[i]))
    throw Error('Izveštaji moraju koristiti iste verzije modela i isto pravilo za uparivanje okvira.')
  const ids=new Set(previous.frames.map(f=>f.id))
  const rides=new Set([previous.routeId,...previous.frames.map(f=>f.routeId)].filter(Boolean))
  if(rides.has(current.routeId)||current.frames.some(f=>ids.has(f.id)||rides.has(f.routeId)))
    throw Error('Izveštaji dele vožnju ili kadrove. Izaberi drugu vožnju.')
  const source=previous.intervalOnly?previous.interval:previous
  const rows=[]
  for(const target of [current,current.interval].filter(Boolean)){
   for(const [light,group] of Object.entries(target.byLighting)){
    for(const [i,model] of current.models.entries()){
      const choice=source?.byLighting?.[light]?.suggestions?.[i]
      const row={light,model,intervalOnly:target===current.interval,count:group.count,
        baseline:group.comparison.find(c=>c.threshold===.4).totals[i]}
      if(choice!=null){
        const match=group.comparison.find(c=>c.threshold===choice.threshold)
        if(!match)throw Error('Neispravan prag u izveštaju.')
        row.threshold=match.threshold
        row.result=match.totals[i]
      }
      rows.push(row)
    }
   }
  }
  if(!rows.some(r=>r.result))throw Error('Prethodni izveštaj nema predloge za ovo osvetljenje.')
  return {source:previous.route,sourceStarted:previous.started,sourceRouteId:previous.routeId,
    sourceIntervalOnly:!!previous.intervalOnly,baselineThreshold:.4,rows}
}

if(typeof module!=='undefined')module.exports={scoreFrame,intersectionOverUnion,compareThresholds,estimateLighting,compareLighting,summarizeRoute,suggestThresholds,validateThresholds,summarizeSigns}

function setupRoute({detect,snapshot,capture,lock}){
  const state=el('state'), models=['YOLO26s','D-FINE']
  let stopped=false,report,routeRoot
  const write=async(dir,file,data)=>{
    const out=await (await dir.getFileHandle(file,{create:true})).createWritable()
    await out.write(data)
    await out.close()
  }
  el('capture').onclick=async()=>{
    if(loading||dirty)return alert('Prvo sačuvaj pregled kadra.')
    const {frame,title}=capture()
    if(!frame)return
    el('capture').disabled=true
    try{
      const root=await window.showDirectoryPicker({mode:'readwrite',id:'route',startIn:routeRoot})
      if(loading||dirty)return
      const folders=[]
      for await(const entry of root.values()){
        if(entry.kind!=='directory'||!entry.name.startsWith('frame-'))continue
        if(!(await read(entry,'sample.json')).desktop)
          throw Error('Izaberi posebnu fasciklu za kadrove sa računara.')
        folders.push(entry)
      }
      const png=await new Promise(resolve=>frame.toBlob(resolve))
      if(!png)throw Error('Kadar nije dostupan.')
      const id='frame-'+Date.now()+'-'+crypto.randomUUID()
      const dir=await root.getDirectoryHandle(id,{create:true})
      await write(dir,'frame.png',png)
      await write(dir,'sample.json',JSON.stringify({id,desktop:true,image:'frame.png',
        model:title,startedUtc:new Date().toISOString(),signs:[]}))
      folders.push(dir)
      folders.sort((a,b)=>a.name.localeCompare(b.name))
      routeRoot=root
      await load(folders,folders.indexOf(dir))
      if(dirs===folders){
        setRoot(root,folders)
        el('workspace').scrollIntoView()
        tell('Kadar je sačuvan. Prevuci okvir preko svakog znaka ili izaberi „Uzmi kadar iz pregleda”.')
      }
    }catch(error){if(error.name!=='AbortError')alert('Čuvanje kadra nije uspelo. '+error.message)}
    finally{el('capture').disabled=false}
  }

  const rides=el('rides')
  el('scan').onclick=async()=>{
    if(loading||!allDirs.length)return state.textContent='Otvori fasciklu sa kadrovima.'
    if(!rides.hidden)return
    loading=true
    const groups=new Map()
    try{
      for(const [i,dir] of allDirs.entries()){
        if(i%25===0)state.textContent='Tražim vožnje · '+(i+1)+' / '+allDirs.length
        const data=await read(dir,'sample.json')
        if(data.source!=='route'||!data.routeId)continue
        if(!groups.has(data.routeId))groups.set(data.routeId,[])
        groups.get(data.routeId).push(dir)
      }
      state.textContent='Pronađeno vožnji · '+groups.size
      if(!groups.size)return
      rides.replaceChildren(new Option('Svi kadrovi',''))
      for(const [id,items] of [...groups].reverse()){
        rides.add(new Option(new Date(id).toLocaleString('sr-Latn')+' · '+items.length+' kadrova',id))
      }
      rides.hidden=false
      let previous=''
      rides.onchange=async()=>{
        const id=rides.value,items=groups.get(id)||allDirs
        rides.disabled=true
        await load(items,0)
        rides.disabled=false
        if(dirs!==items){rides.value=previous;return}
        previous=id
        el('scores').replaceChildren()
        el('issues').replaceChildren()
        el('download').hidden=true
        state.textContent='Izabrano kadrova · '+items.length
      }
    }catch{state.textContent='Proveri datoteke sample.json u izvozu.'}
    finally{loading=false}
  }
  const percent=(a,b)=>b?Math.round(100*a/b)+'%':'—'
  function status(folders){
    state.textContent=(report.stopped?'Prekinuto':'Završeno')+' · '+report.route+' · original · prag '+
      Math.round(report.threshold*100)+'% · testirano '+report.frames.length+' / '+folders.length+
      ' · preskočeno '+report.skipped.length
  }
  function useThreshold(threshold){
    el('threshold').value=Math.round(threshold*100)
    el('threshold').dispatchEvent(new Event('input'))
    el('threshold').dispatchEvent(new Event('change'))
    el('scores').scrollIntoView({block:'nearest'})
  }
  function thresholds(folders,selected){
    const details=document.createElement('details')
    const title=document.createElement('summary')
    title.textContent='Poredi pragove od 5% do 95%'
    const hint=document.createElement('p')
    hint.textContent='Klikni na prag da ažuriraš rezultate i spisak grešaka iz iste analize. Brojevi se odnose na objekte u pregledanim kadrovima.'
    const table=document.createElement('table')
    details.append(title,hint,table)
    const header=table.insertRow()
    for(const label of ['Prag',...models]){
      const th=document.createElement('th')
      th.textContent=label
      th.colSpan=label==='Prag'?1:4
      header.append(th)
    }
    const labels=table.insertRow()
    labels.insertCell()
    for(const model of models){
      for(const text of ['Nađeno','Promašaji','Višak','Pogrešna oznaka']){
        labels.insertCell().textContent=text
      }
    }
    for(const {threshold,totals} of selected.comparison){
      const row=table.insertRow()
      const button=document.createElement('button')
      button.textContent=Math.round(threshold*100)+'%'
      button.setAttribute('aria-pressed',String(threshold===report.threshold))
      button.onclick=()=>useThreshold(threshold)
      row.insertCell().append(button)
      for(const s of totals){
        for(const n of [s.found,s.missed,s.extra,s.wrong])row.insertCell().textContent=n
      }
    }
    el('threshold').onchange=()=>{
      if(folders!==dirs||el('download').hidden||!report.frames.length)return
      report.threshold=Number(el('threshold').value)/100
      for(const f of report.frames){
        f.scores=f.hits.map((hits,i)=>({
          ...scoreFrame(f.expected,hits,report.threshold,i===1),ms:f.scores[i].ms
        }))
      }
      status(folders)
      display(folders)
    }
    return details
  }
  function validationPanel(folders){
    const box=document.createElement('div')
    box.className='validation'
    const load=document.createElement('button'), input=document.createElement('input')
    input.type='file'
    input.accept='.json,application/json'
    input.hidden=true
    load.textContent='Proveri pragove iz druge vožnje'
    load.onclick=()=>input.click()
    load.disabled=report.stopped
    const info=document.createElement('p')
    info.textContent='Izaberi raniji JSON izveštaj. Uporedićemo prag od 40% sa predlozima po osvetljenju na trenutno prikazanim kadrovima.'
    info.setAttribute('role','status')
    box.append(load,input,info)
    input.onchange=async()=>{
      const file=input.files[0]
      if(!file)return
      try{
        const previous=JSON.parse(await file.text())
        if(!box.isConnected)return
        report.validation=validateThresholds(previous,report)
        display(folders)
      }catch(e){
        info.textContent=e instanceof SyntaxError?'Datoteka nije ispravan JSON.':e.message
        input.value=''
      }
    }
    const check=report.validation
    if(!check)return box
    const title=document.createElement('p')
    title.textContent='Izvor · '+check.source+' · '+new Date(check.sourceStarted).toLocaleString('sr-Latn')+
      (check.sourceIntervalOnly?' · periodični kadrovi':' · svi pregledani kadrovi')+
      '. Brojevi prikazuju rezultat pri 40% → rezultat sa predloženim pragom.'
    const table=document.createElement('table')
    const header=table.insertRow()
    for(const label of ['Osvetljenje','Model','Kadrovi','Predlog','Propušteno','Višak','Pogrešna oznaka']){
      const th=document.createElement('th')
      th.textContent=label
      header.append(th)
    }
    for(const r of check.rows){
      if(r.intervalOnly!==report.intervalOnly||
        (report.lightingFilter!=='all'&&r.light!==report.lightingFilter))continue
      const tr=table.insertRow()
      for(const value of [lightingNames[r.light],r.model,r.count,r.result?Math.round(100*r.threshold)+'%':'Bez predloga']){
        tr.insertCell().textContent=value
      }
      for(const key of ['missed','extra','wrong']){
        const fmt=s=>key==='wrong'?s.wrong+' / '+s.classified:s[key]
        tr.insertCell().textContent=r.result?fmt(r.baseline)+' → '+fmt(r.result):'—'
      }
    }
    const clear=document.createElement('button')
    clear.textContent='Ukloni poređenje'
    clear.onclick=()=>{delete report.validation;display(folders)}
    box.append(title,table,clear)
    return box
  }
  function signPanel(frames,issues){
    const panel=document.createElement('details')
    panel.className='sign-breakdown'
    panel.open=!!el('scores').querySelector('.sign-breakdown')?.open
    const title=document.createElement('summary')
    title.textContent='Rezultati po vrsti znaka'
    const hint=document.createElement('p')
    hint.textContent='Izaberi oznaku za pregled grešaka ispod tabele. D-FINE ocenjujemo samo po tome da li razlikuje znak od semafora. Višak se vodi pod prijavljenom oznakom.'
    const table=document.createElement('table')
    const header=table.insertRow()
    for(const label of ['Model','Oznaka','Označeno','Nađeno','Propušteno','Tačno','Pogrešno','Pročitano kao','Višak']){
      const cell=document.createElement('th')
      cell.textContent=label
      header.append(cell)
    }
    const clear=document.createElement('button')
    clear.textContent='Prikaži sve greške'
    clear.hidden=true
    const buttons=[]
    function filter(active){
      clear.hidden=!active
      for(const b of buttons)b.setAttribute('aria-pressed',String(b===active))
      for(const issue of issues.children){
        issue.hidden=!!active&&!issue.errorKeys.has(active.key)
        issue.textContent=issue.caption(active?.key)
      }
      issues.scrollTop=0
      if(active)issues.scrollIntoView({block:'nearest'})
    }
    clear.onclick=()=>filter(null)
    panel.ontoggle=()=>{if(panel.isConnected&&!panel.open)filter(null)}
    report.bySign=models.map((model,i)=>{
      const rows=summarizeSigns(frames,i)
      for(const row of rows){
        const tr=table.insertRow()
        tr.insertCell().textContent=model
        const button=document.createElement('button')
        button.textContent=labelText(row.label)
        button.disabled=!(row.wrong+row.missed+row.extra)
        button.key=i+'|'+row.label
        button.onclick=()=>filter(button)
        buttons.push(button)
        tr.insertCell().append(button)
        const mistakes=row.confusions.map(c=>labelText(c.label)+' × '+c.count).join(', ')
        for(const value of [row.expected,row.found,row.missed,row.correct??'—',row.correct===null?'—':row.wrong,mistakes||'—',row.extra])
          tr.insertCell().textContent=value
      }
      return {model,rows}
    })
    panel.append(title,hint,table,clear)
    return panel
  }
  function display(folders){
    const filter=report.lightingFilter
    const scope=report.intervalOnly?report.interval:report
    const selected=scope.byLighting[filter]??scope
    const frames=report.frames.filter(f=>(!report.intervalOnly||f.captureReason==='interval')&&
      (filter==='all'||f.lighting===filter))
    const interval=document.createElement('button')
    interval.textContent='Samo periodični kadrovi · '+(report.interval?.count??0)
    interval.disabled=!report.interval
    interval.setAttribute('aria-pressed',String(report.intervalOnly))
    interval.onclick=()=>{
      report.intervalOnly=!report.intervalOnly
      if(report.intervalOnly&&!report.interval.byLighting[filter])report.lightingFilter='all'
      display(folders)
    }
    const picker=document.createElement('nav')
    picker.setAttribute('aria-label','Osvetljenje kadrova')
    for(const [key,label] of Object.entries({all:'Svi kadrovi',...lightingNames})){
      const button=document.createElement('button')
      const count=key==='all'?scope.count:scope.byLighting[key]?.count??0
      button.textContent=label+' · '+count
      button.disabled=!count
      button.setAttribute('aria-pressed',String(filter===key))
      button.onclick=()=>{
        report.lightingFilter=key
        display(folders)
        el('scores').querySelector('nav [aria-pressed=true]').focus({preventScroll:true})
      }
      picker.append(button)
    }
    const summary=document.createElement('p')
    const objects=frames.reduce((n,f)=>n+f.expected.length,0)
    const estimated=frames.filter(f=>f.lightingSource==='desktop').length
    summary.textContent='Broj kadrova · '+frames.length+' · Broj označenih objekata · '+objects+'. '+
      'Grupe prate svetlinu slike bez obzira na doba dana.'+
      (estimated?' Broj procena osvetljenja na računaru · '+estimated+'.':'')+
      (objects?'':' Bez označenih objekata možeš proveriti samo višak detekcija.')
    const table=document.createElement('table')
    function row(values,tag='td'){
      const tr=table.insertRow()
      for(const value of values){
        const cell=document.createElement(tag)
        cell.textContent=value
        tr.append(cell)
      }
    }
    row(['Model','Nađeno','Propušteno','Višak','Odziv','Preciznost','Tačna oznaka*','Prosek'],'th')
    const issues=el('issues')
    issues.replaceChildren()
    for(const [i,model] of models.entries()){
      const sum=key=>frames.reduce((n,f)=>n+f.scores[i][key],0)
      const found=sum('found'), missed=sum('missed'),extra=sum('extra'), total=sum('classified')
      row([model,found,missed,extra,percent(found,found+missed),percent(found,found+extra),
        (total-sum('wrong'))+' / '+total,Math.round(sum('ms')/frames.length)+' ms'])
    }
    const note=document.createElement('small')
    note.textContent='* Od pronađenih objekata sa poznatom oznakom. YOLO proverava vrstu i broj, D-FINE samo znak ili semafor. Okviri se uparuju pri IoU ≥ 50%. Klik na grešku otvara kadar.'
    const expanded=el('scores').querySelector('details')?.open
    const tips=document.createElement('div')
    tips.className='suggestions'
    const description=document.createElement('p')
    description.textContent='Najbolji F1 za pronalaženje objekata u ovom uzorku. F1 kombinuje preciznost i odziv. Tačnost čitanja broja proveri odvojeno. Klik menja zajednički prag samo u laboratoriji.'
    tips.append(description)
    selected.suggestions.forEach((best,i)=>{
      const button=document.createElement('button')
      button.disabled=!best
      button.textContent=models[i]+(best?' · Probaj '+Math.round(best.threshold*100)+'% · F1 '+
        (best.f1*100).toFixed(1)+'% · Propušteno '+best.missed+' · Višak '+best.extra:' · Bez pogotka za predlog')
      if(best)button.onclick=()=>useThreshold(best.threshold)
      tips.append(button)
    })
    const comparison=thresholds(folders,selected)
    comparison.open=!!expanded
    el('scores').replaceChildren(interval,picker,summary,table,note,tips,comparison,validationPanel(folders),signPanel(frames,issues))
    for(const f of frames){
      for(const [i,score] of f.scores.entries()){
        if(!score.errors.length)continue
        const button=document.createElement('button')
        const key=e=>i+'|'+errorLabel(e)
        button.errorKeys=new Set(score.errors.map(key))
        button.caption=filter=>'Kadar '+(f.index+1)+' · '+lightingNames[f.lighting]+' · '+models[i]+' · '+
          score.errors.filter(e=>!filter||key(e)===filter).map(e=>
            e.kind+' '+[e.expected&&labelText(signLabel(e.expected)),e.hit&&labelText(e.hit.label)].filter(Boolean).join(' → ')).join(', ')
        button.textContent=button.caption()
        button.onclick=async()=>{
          if(folders!==dirs)return alert('Otvori originalnu rutu i ponovi test.')
          await load(folders,f.index)
          if(index===f.index){
            el('light').value='1'
            el('frame').click()
            el('lab').scrollIntoView()
          }
        }
        issues.append(button)
      }
    }
  }

  el('stop').onclick=()=>{stopped=true}
  el('download').onclick=()=>{
    const a=document.createElement('a')
    a.href=URL.createObjectURL(new Blob([JSON.stringify(report,null,2)],{type:'application/json'}))
    a.download='test-rute-'+Date.now()+'.json'
    a.click()
    setTimeout(()=>URL.revokeObjectURL(a.href),30000)
  }
  el('run').onclick=async()=>{
    if(!dirs.length)return state.textContent='Otvori fasciklu sa kadrovima.'
    if(dirty)return state.textContent='Prvo sačuvaj pregled kadra.'
    if(loading||!lock(true))return state.textContent='Sačekaj završetak analize kadra i ponovi test.'
    stopped=false
    const folders=dirs
    const threshold=Number(el('threshold').value)/100
    report={route:el('routeName').textContent,routeId:rides.value||null,started:new Date().toISOString(),models,threshold,
      brightness:1,iou:.5,frames:[],skipped:[]}
    el('scores').replaceChildren()
    el('issues').replaceChildren()
    el('download').hidden=true
    el('stop').hidden=false
    rides.disabled=el('scan').disabled=el('run').disabled=el('open').disabled=el('receipt').disabled=el('workspace').inert=true
    try{
      for(const [i,dir] of folders.entries()){
        if(stopped)break
        state.textContent='Testiram originalne kadrove · '+(i+1)+' / '+folders.length
        let bitmap,expected,captureReason,lighting,routeId
        try{
          const saved=await read(dir,'review.json')
          const data=await read(dir,'sample.json')
          captureReason=data.captureReason
          routeId=data.routeId
          lighting=data.lighting
          if(saved.frame!==data.id||!saved.complete||saved.signs.some(s=>!['confirmed','corrected','rejected'].includes(s.status)))
            throw Error('Nepotpun pregled')
          bitmap=await createImageBitmap(await (await dir.getFileHandle(data.image||'frame.png')).getFile())
          expected=saved.signs.filter(s=>s.status!=='rejected').map(({code,value,box})=>{
            if(!Array.isArray(box)||box.length!==4||!box.every(Number.isFinite)||Math.min(box[2],box[3])<=0)
              throw Error('Neispravan okvir')
            return {code:code.trim(),value,box}
          })
        }catch(error){
          bitmap?.close()
          report.skipped.push({id:dir.name,reason:error.name==='NotFoundError'?'Nedostaje fajl':error.message})
          continue
        }
        const frame=snapshot(bitmap,1)
        const fromPhone=typeof lighting==='string'&&Object.hasOwn(lightingNames,lighting)
        if(!fromPhone)lighting=estimateLighting(frame.getContext('2d').getImageData(0,0,frame.width,frame.height).data)
        const scale=[frame.width/bitmap.width,frame.height/bitmap.height]
        bitmap.close()
        for(const s of expected)s.box=s.box.map((v,k)=>v*scale[k%2])
        const {models:hits,times,hashes}=await detect(frame)
        report.sha256=hashes
        const scores=hits.map((list,j)=>({...scoreFrame(expected,list,threshold,j===1),ms:times[j]}))
        report.frames.push({id:dir.name,index:i,routeId,captureReason,lighting,lightingSource:fromPhone?'phone':'desktop',
          width:frame.width,height:frame.height,expected,hits,scores})
      }
      report.stopped=stopped
      status(folders)
      if(report.frames.length){
        Object.assign(report,summarizeRoute(report.frames))
        report.intervalOnly=false
        report.lightingFilter='all'
        display(folders)
      }
      else state.textContent+=' · Označi potpuno pregledane kadrove i sačuvaj pregled.'
      el('download').hidden=false
    }catch(error){state.textContent='Test je prekinut. '+error.message}
    finally{
      el('stop').hidden=true
      rides.disabled=el('scan').disabled=el('run').disabled=el('open').disabled=el('workspace').inert=false
      el('receipt').disabled=!!sample.desktop
      lock(false)
    }
  }
}
