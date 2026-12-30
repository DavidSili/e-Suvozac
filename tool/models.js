'use strict'
;(()=>{
  const panel=$('models'),dataset=$('dataset'),parent=$('parentModel')
  let list,active,timer,busy=false
  const stamp=id=>id.slice(0,10)+' '+id.slice(11,19).replaceAll('-',':')+' UTC'
  const pct=x=>Number.isFinite(x)?(100*x).toFixed(2)+'%':'—'
  const message=e=>txt('jobMessage',e.message||String(e))
  function updateForm(){
    const d=list.datasets.find(d=>d.id===dataset.value)
    txt('datasetInfo',!list.installed?'Prvo pokreni tool/setup-trainer.cmd.':
      !d?'Završi kadrove iz najmanje dve vožnje i klikni „Izvezi za YOLO”.':
      ['train','val','test'].map(k=>k+' · '+d.count[k]+' kadrova / '+d.objects[k]+' oznaka').join('   |   ')+
      (d.ready?'':' · Nedostaju oznake za trening ili validaciju, ili se katalog promenio. Napravi novi izvoz.'))
    $('train').disabled=busy||!!active||!list.installed||!d?.ready
    $('stopTrain').hidden=!active
    for(const node of [dataset,parent,$('epochs'),$('batch'),$('patience')])node.disabled=busy||!!active
  }
  function table(entries){
    const result=document.createElement('table')
    function row(cells){
      const tr=result.insertRow()
      for(const value of cells)tr.insertCell().textContent=value
    }
    row(['Merenje','Preciznost','Odziv','mAP50','mAP50–95'])
    for(const [name,metrics] of entries)if(metrics)
      row([name,...['precision','recall','map50','map'].map(key=>pct(metrics[key]))])
    return result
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
      div.append(table([['Prethodna',v.previous],['Nova',v.current]]))
    }
    if(v.history?.length){
      const best=v.bestEpoch||v.history.reduce((a,b)=>b.map>a.map?b:a).epoch
      line('p',(v.earlyStopped?'Rano zaustavljeno · ':'')+'Najbolja validacija u epohi '+best+
        (v.patience?' · Bez poboljšanja '+v.stale+' / '+v.patience:' · Rano zaustavljanje isključeno'))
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
    try{
      list=await api('jobs/list')
      active=list.versions.find(v=>v.status==='running')
      const previousDataset=dataset.value,previousParent=parent.value
      dataset.replaceChildren(...list.datasets.map(d=>new Option(stamp(d.id),d.id)))
      parent.replaceChildren(new Option('YOLO11n · početni model',''),
        ...list.versions.filter(v=>v.status==='done').map(v=>new Option(stamp(v.id)+' · '+v.sha256.slice(0,8),v.id)))
      if(initial&&parent.options.length>1)parent.selectedIndex=1
      if(!initial){dataset.value=previousDataset;parent.value=previousParent}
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
