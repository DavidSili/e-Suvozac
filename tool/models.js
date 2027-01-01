'use strict'
;(()=>{
  const panel=$('models'),dataset=$('dataset'),parent=$('parentModel')
  let list,active,timer,busy=false,request=0,offline=false
  const connection=document.createElement('p')
  connection.className='error'
  connection.setAttribute('role','status')
  connection.hidden=true
  $('jobMessage').before(connection)
  const stamp=id=>id.slice(0,10)+' '+id.slice(11,19).replaceAll('-',':')+' UTC'
  const pct=x=>Number.isFinite(x)?(100*x).toFixed(2)+'%':'—'
  const message=e=>txt('jobMessage',e.message||String(e))
  function updateForm(){
    const d=list.datasets.find(d=>d.id===dataset.value)
    txt('datasetInfo',!list.installed?'Prvo pokreni tool/setup-trainer.cmd.':
      !d?'Završi kadrove iz najmanje dve vožnje i klikni „Izvezi za YOLO”.':
      ['train','val','test'].map(k=>k+' · '+d.count[k]+' kadrova / '+d.objects[k]+' oznaka').join('   |   ')+
      (d.ready?'':' · Nedostaju oznake za trening ili validaciju, ili se katalog promenio. Napravi novi izvoz.'))
    $('train').disabled=offline||busy||!!active||!list.installed||!d?.ready
    $('stopTrain').disabled=offline
    $('stopTrain').hidden=!active
    for(const node of [dataset,parent,$('epochs'),$('batch'),$('patience')])node.disabled=busy||!!active
  }
  const metricColumns=[
    ['precision','Preciznost','#9946ab'],
    ['recall','Odziv','#ae5312'],
    ['map50','mAP50','#245ab6'],
    ['map','mAP50–95','#007466']
  ]
  function table(entries){
    const result=document.createElement('table')
    function row(cells){
      const tr=result.insertRow()
      for(const value of cells)tr.insertCell().textContent=value
    }
    row(['Merenje',...metricColumns.map(([,name])=>name)])
    for(const [name,metrics] of entries)if(metrics)
      row([name,...metricColumns.map(([key])=>pct(metrics[key]))])
    return result
  }
  function change(previous,current){
    const delta=Math.round((current-previous)*10000)
    return (delta>0?'+':'')+(delta/100).toFixed(2)+' p.p.'
  }
  function comparisonDetails(v){
    const {rows}=v.comparison
    const details=document.createElement('details')
    details.id='comparison-'+v.id
    details.open=!!$(details.id)?.open
    const title=document.createElement('summary')
    title.textContent='Poređenje po znakovima · AP50–95 ('+rows.length+')'
    const note=document.createElement('small')
    note.textContent='Prikazane su kategorije sa oznakama u ovom skupu. Kod malog broja primera rezultat može znatno da varira. Razlika je u procentnim poenima.'
    const result=document.createElement('table')
    const header=result.insertRow()
    for(const name of ['Znak','Oznake','Prethodna','Nova','Razlika']){
      const th=document.createElement('th')
      th.scope='col';th.textContent=name;header.append(th)
    }
    for(const row of rows){
      const tr=result.insertRow()
      for(const value of [classes.get(row.code)?.title||row.code,row.count,pct(row.previous),pct(row.current)])
        tr.insertCell().textContent=value
      const delta=tr.insertCell()
      delta.textContent=change(row.previous,row.current)
      if(delta.textContent.startsWith('+'))delta.className='gain'
      if(delta.textContent.startsWith('-'))delta.className='loss'
    }
    details.append(title,note,result)
    return details
  }
  function chart(history,best){
    const plot=document.createElement('figure')
    plot.className='learning'
    const caption=document.createElement('figcaption')
    const svg=document.createElementNS('http://www.w3.org/2000/svg','svg')
    svg.setAttribute('viewBox','0 0 740 175')
    svg.setAttribute('role','img')
    svg.setAttribute('aria-label','Rezultati validacije po epohama. Tabela je ispod grafikona.')
    const x=n=>45+674*(n-1)/Math.max(1,history.at(-1).epoch-1)
    const y=n=>146-135*n
    function add(tag,attrs,label=''){
      const node=document.createElementNS(svg.namespaceURI,tag)
      for(const [k,v] of Object.entries(attrs))node.setAttribute(k,v)
      node.textContent=label;svg.append(node);return node
    }
    for(const n of [0,.25,.5,.75,1]){
      add('line',{x1:45,x2:719,y1:y(n),y2:y(n),stroke:'#d6e2e7'})
      add('text',{x:2,y:y(n)+4},n*100+'%')
    }
    for(const n of new Set([1,history.at(-1).epoch]))add('text',{x:x(n),y:167,'text-anchor':'middle'},n)
    add('line',{x1:x(best),x2:x(best),y1:10,y2:147,stroke:'#556879','stroke-dasharray':'4 3'})
    for(const [key,name,color] of metricColumns){
      const points=history.filter(h=>Number.isFinite(h[key]))
      const legend=document.createElement('span')
      legend.style.color=color;legend.textContent=name+' '+pct(history.at(-1)[key]);caption.append(legend)
      add('polyline',{points:points.map(h=>x(h.epoch)+','+y(h[key])).join(' '),stroke:color,fill:'none','stroke-width':key==='map'?3:1.5})
      const last=points.at(-1)
      if(last)add('circle',{cx:x(last.epoch),cy:y(last[key]),r:3,fill:color})
    }
    plot.append(caption,svg)
    return plot
  }
  async function download(v){
    try{
      const res=await fetch('/training/jobs/download/'+v.id,{headers:{'X-Lab':'training'}})
      if(!res.ok)throw Error('Preuzimanje nije uspelo.')
      const a=document.createElement('a')
      a.href=URL.createObjectURL(await res.blob())
      a.download='e-Suvozac-'+v.sha256.slice(0,12)+'.esmodel'
      a.click()
      setTimeout(()=>URL.revokeObjectURL(a.href),30000)
    }catch(e){message(e)}
  }
  function card(v){
    const div=document.createElement('article')
    function line(tag,value){
      const node=document.createElement(tag)
      node.textContent=value;div.append(node);return node
    }
    line('b',date(v.started)+' · '+(v.stage||'Prekinuto')+' · '+v.epoch+' / '+v.epochs+' epoha')
    line('small',(v.device||'')+' · Skup '+stamp(v.source)+' · Osnova '+(v.parent?stamp(v.parent):'YOLO11n'))
    if(v.status==='running'){
      const progress=line('progress','')
      progress.max=v.epochs;progress.value=v.epoch
    }
    if(v.error)line('p',v.error).className='error'
    if(v.current){
      line('p',v.split==='test'?'Provera na izdvojenim testnim kadrovima':'Provera na validacionim kadrovima · nema označenog testnog skupa')
      line('strong','Sve kategorije'+(v.objects!=null?' · '+v.objects+' oznaka':''))
      div.append(table([['Prethodna',v.previous],['Nova',v.current]]))
      const c=v.comparison
      if(c){
        if(!v.previous){
          line('p','Zajedničke kategorije · '+c.objects+' od '+v.objects+' oznaka na istim kadrovima')
          div.append(table([['Prethodna',c.previous],['Nova',c.current]]))
        }else line('small','Obe verzije imaju isti katalog. Ukupni i uporedni rezultati su isti.')
        line('p','Promena mAP50–95 na zajedničkim kategorijama · '+change(c.previous.map,c.current.map))
        div.append(comparisonDetails(v))
      }else if(v.comparisonNote)line('small',v.comparisonNote)
    }
    if(v.history?.length){
      const best=v.bestEpoch||v.history.reduce((a,b)=>b.map>a.map?b:a).epoch
      line('p',(v.earlyStopped?'Rano zaustavljeno · ':'')+'Najbolja validacija u epohi '+best+
        (v.patience?' · Bez poboljšanja '+v.stale+' / '+v.patience:' · Rano zaustavljanje isključeno'))
      div.append(chart(v.history,best))
      const details=line('details','')
      details.id='epochs-'+v.id
      details.open=!!$(details.id)?.open
      const title=document.createElement('summary')
      title.textContent='Validacija po epohama'
      details.append(title,table(v.history.map(m=>[m.epoch,m])))
    }
    if(v.status==='done'){
      line('p','Model '+v.sha256.slice(0,12)+' · '+(v.size/1e6).toFixed(1)+' MB')
      div.append(button('Preuzmi za Android',()=>download(v)))
      const usb=button('Kopiraj na USB telefon',async()=>{
        usb.disabled=true
        try{
          const result=await api('jobs/usb/'+v.id,{})
          usb.textContent='Kopirano u Download · '+result.name
        }catch(e){message(e)}
        finally{usb.disabled=false}
      })
      div.append(usb)
    }
    return div
  }
  async function refresh(initial=false){
    clearTimeout(timer)
    const id=++request
    let data
    try{
      data=await api('jobs/list',undefined,AbortSignal.timeout(10000))
    }catch(e){
      if(id!==request)return
      offline=true
      $('train').disabled=$('stopTrain').disabled=true
      connection.textContent='Status treninga nije dostupan. Ponovo proveravam za 3 sekunde. '+(list?'Prikazani su poslednji poznati podaci.':'')
      connection.hidden=false
      timer=setTimeout(()=>refresh(initial),3000)
      return
    }
    if(id!==request)return
    offline=false
    connection.hidden=true
    try{
      list=data
      active=list.versions.find(v=>v.status==='running')
      const previousDataset=dataset.value,previousParent=parent.value
      dataset.replaceChildren(...list.datasets.map(d=>new Option(stamp(d.id),d.id)))
      parent.replaceChildren(new Option('YOLO11n · početni model',''),
        ...list.versions.filter(v=>v.status==='done').map(v=>new Option(stamp(v.id)+' · '+v.sha256.slice(0,8),v.id)))
      if(initial&&parent.options.length>1)parent.selectedIndex=1
      if(!initial){dataset.value=previousDataset;parent.value=previousParent}
      if(active){
        dataset.value=active.source
        parent.value=active.parent||''
        $('epochs').value=active.epochs
        $('batch').value=active.batch
        $('patience').value=active.patience
      }
      $('versions').replaceChildren(...list.versions.map(card))
      txt('jobs',active?'Trening · '+active.epoch+'/'+active.epochs:'Trening i modeli')
      updateForm()
      if(active)timer=setTimeout(()=>refresh(),2500)
    }catch(e){message(e)}
  }
  dataset.onchange=updateForm
  $('jobs').onclick=()=>{message('');modal('models');refresh(true)}
  $('train').onclick=async()=>{
    if(busy||active||!$('epochs').reportValidity()||!$('patience').reportValidity())return
    busy=true;updateForm();message('')
    try{
      await api('jobs/start',{source:dataset.value,parent:parent.value||null,
        epochs:+$('epochs').value,batch:+$('batch').value,patience:+$('patience').value})
    }catch(e){message(e)}
    finally{busy=false;await refresh()}
  }
  $('stopTrain').onclick=async()=>{
    if(!active)return
    try{
      await api('jobs/stop/'+active.id,{})
      message('Prekid je zatražen. Sačekaj kraj trenutnog koraka.')
    }catch(e){message(e)}
  }
  refresh(true)
})()
