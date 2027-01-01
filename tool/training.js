'use strict'
const $=id=>document.getElementById(id)
const button=(title,click)=>{const b=document.createElement('button');b.textContent=title;b.onclick=click;return b}
const txt=(id,value)=>$(id).textContent=value
const date=s=>new Date(s).toLocaleString('sr-Latn')
const clone=structuredClone
const norm=t=>t.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g,'').replaceAll('đ','dj')
let frames=[],queue=[],frame,photo,selected=-1,zoom=1,scale=1,offset=[0,0],drag,space=false,drawMode=false
let finding=null
let historyStack=[],generation=0,saveQueue=Promise.resolve(),saving=0,failed=false,category='',wasRunning=false
const canvas=$('photo'),ctx=canvas.getContext('2d')
const current=()=>frame?.items[selected]
const clamp=(v,max)=>Math.min(max,Math.max(0,v))
async function api(action,body,signal){
  const res=await fetch('/training/'+action,{method:body?'POST':'GET',headers:{'X-Lab':'training'},body:body?JSON.stringify(body):undefined,signal})
  if(!res.ok)throw Error((await res.json()).error||'Greška laboratorije.')
  return action.startsWith('image/')?res.blob():res.json()
}
function error(e){txt('notice',e.message||String(e))}
function modal(id){if(!$(id).open)$(id).showModal()}
function show(title,text){
  txt('heading',title);txt('info',text);modal('popup')
}
for(const dialog of document.querySelectorAll('dialog')){
  dialog.querySelector('.dismiss').onclick=()=>dialog.close()
  dialog.addEventListener('click',e=>{
    if(e.target!==dialog)return
    const r=dialog.getBoundingClientRect()
    if(e.clientX<r.left||e.clientX>=r.right||e.clientY<r.top||e.clientY>=r.bottom)dialog.close()
  })
}
function icon(c){
  if(!c)return ''
  const red='#d31825',blue='#1354a0'
  const disk=(fill,stroke='none',w=0)=>'<circle cx="32" cy="32" r="27" fill="'+fill+'" stroke="'+stroke+'" stroke-width="'+w+'"/>'
  const text=(s,size=25,color='black',y=41)=>'<text x="32" y="'+y+'" text-anchor="middle" fill="'+color+'" font-family="Arial" font-size="'+size+'" font-weight="bold">'+s+'</text>'
  const rect=(fill,y=3,h=58)=>'<rect x="3" y="'+y+'" width="58" height="'+h+'" rx="3" fill="'+fill+'" stroke="#203242" stroke-width="2"/>'
  const slash='<path d="M8 56L56 8" stroke="#20262a" stroke-width="5"/>'
  let svg
  switch(c.shape){
    case 'truckBusBan':
      svg=disk('white',red,7)+
        '<path d="M18 17H36V27H18ZM37 20H42L46 24V27H37Z"/><path fill="white" d="M38 21H41L44 24H38Z"/>'+
        '<rect x="16" y="34" width="32" height="10" rx="2"/><path d="M18 37H46" stroke="white" stroke-width="3" stroke-dasharray="4 1"/>'+
        '<circle cx="24" cy="28" r="2.5"/><circle cx="41" cy="28" r="2.5"/><circle cx="23" cy="45" r="2.5"/><circle cx="41" cy="45" r="2.5"/>'
      break
    case 'motorcycleBan':case 'mopedBan':
      svg=disk('white',red,7)+
        '<g stroke="black" fill="none" stroke-width="3"><circle cx="19" cy="38" r="6"/><circle cx="45" cy="38" r="6"/><path d="M45 38L38 23H34M19 38H32"/></g>'
      svg+=c.shape==='motorcycleBan'
        ? '<path d="M13 27H26Q32 23 38 27L40 31L33 40H26L22 32H16Z"/><circle cx="43" cy="27" r="3"/>'
        : '<path d="M14 29H27L30 36H34L39 26" fill="none" stroke="black" stroke-width="3"/><path d="M16 26H27V30H16Z"/>'
      break
    case 'towAway':
      svg=rect('white',15,34)+
        '<path d="M7 40V31L11 26H20V36H32V40Z"/><path fill="white" d="M10 32L13 28H17V32Z"/>'+
        '<path d="M23 36L37 21H42" fill="none" stroke="black" stroke-width="3"/><path d="M41 21V31" stroke="black" stroke-width="2"/>'+
        '<circle cx="14" cy="41" r="3"/><circle cx="27" cy="41" r="3"/>'+
        '<g transform="rotate(15 46 36)"><path d="M34 39V34L39 33L42 28H51L55 33L58 34V39Z"/><path fill="white" d="M41 33L43 30H50L53 33Z"/><circle cx="39" cy="40" r="2.5"/><circle cx="53" cy="40" r="2.5"/></g>'
      break
    case 'deadEnd':
      svg=rect(blue)+(c.text==='ahead'
        ? '<path fill="white" d="M27 55V23H15V9H49V23H37V55Z"/><rect x="17" y="11" width="30" height="10" fill="'+red+'"/>'
        : '<g transform="'+(c.text==='left'?'translate(64 0) scale(-1 1)':'translate(0 0)')+'"><path fill="white" d="M14 9H24V27H42V15H56V49H42V37H24V55H14Z"/><rect x="44" y="17" width="10" height="30" fill="'+red+'"/></g>')
      break
    case 'cyclePath':case 'cyclePathEnd':
      svg=disk(blue)+'<g fill="none" stroke="white" stroke-width="2.3" stroke-linejoin="round" stroke-linecap="round"><circle cx="19" cy="38" r="8"/><circle cx="45" cy="38" r="8"/><path d="M19 38L26 26H40L31 38H19M31 38L24 21M20 21H27M45 38L38 18H44L46 20"/></g>'
      if(c.shape==='cyclePathEnd')svg+='<path d="M13 51L51 13" stroke="'+red+'" stroke-width="5"/>'
      break
    case 'turnBan':
      svg=disk('white',red,6)+'<path transform="'+(c.text==='right'?'translate(64 0) scale(-1 1)':'translate(0 0)')+'" d="M34 50V27H28V34L14 23L28 12V19H42V50Z"/>'+
        '<path d="M13 13L51 51" stroke="'+red+'" stroke-width="5"/>'
      break
    case 'busStop':svg='<rect x="10" y="2" width="44" height="60" rx="3" fill="#1354a0"/><rect x="14" y="6" width="36" height="38" fill="white"/><path d="M17 33V19Q17 16 20 16H44L47 24V33Z"/><path stroke="white" stroke-width="6" stroke-dasharray="5 2" d="M19 22H45"/><circle cx="23" cy="34" r="3"/><circle cx="41" cy="34" r="3"/>';break
    case 'speed':case 'ring':svg=disk('white',red,7)+text(c.text,c.text.length>=3?21:27);break
    case 'stop':svg='<path d="M20 2H44L62 20V44L44 62H20L2 44V20Z" fill="'+red+'"/>'+text('STOP',18,'white',39);break
    case 'yield':svg='<path d="M6 10H58L32 55Z" fill="white" stroke="'+red+'" stroke-width="7" stroke-linejoin="round"/>';break
    case 'entry':svg=disk(red)+'<path d="M12 32H52" stroke="white" stroke-width="10"/>';break
    case 'priority':svg='<path d="M32 3L61 32L32 61L3 32Z" fill="#ffcf32" stroke="#233" stroke-width="2"/>';break
    case 'blue':svg=rect(blue)+text(c.text,36,'white',45);break
    case 'disc':svg=disk(blue)+text(c.text,c.text.length>1?22:38,'white',44);break
    case 'bump':svg=rect(blue)+'<path d="M32 9L57 51H7Z" fill="white"/><path d="M14 47Q32 23 50 47Z"/>';break
    case 'taxiStop':svg=rect(blue)+text('TAXI',20,'white',39);break
    case 'fuelStation':
      svg='<rect x="9" y="2" width="46" height="60" rx="3" fill="'+blue+'"/><rect x="13" y="6" width="38" height="40" fill="white"/>'+
        '<rect x="20" y="12" width="16" height="28" rx="2"/><rect x="23" y="15" width="10" height="8" fill="white"/>'+
        '<path d="M18 40H38M35 26Q40 26 40 31V35C40 39 46 39 46 35V20L40 14" fill="none" stroke="black" stroke-width="3"/><path d="M42 17V24L46 26V20Z"/>'
      break
    case 'oneWay':svg=rect(blue,19,26)+'<path fill="white" transform="rotate('+(c.text==='left'?180:0)+' 32 32)" d="M8 28H40V22L56 32L40 42V36H8Z"/>';break
    case 'roundaboutAhead':case 'cyclists':case 'roadWork':
    case 'triangle':svg='<path d="M32 5L60 56H4Z" stroke-linejoin="round" fill="white" stroke="'+red+'" stroke-width="6"/>'
      if(c.shape==='roundaboutAhead'){
        svg+=[0,120,240].map(angle=>'<g transform="rotate('+angle+' 32 39)"><path d="M42 40A10 10 0 0 0 34 29.2" fill="none" stroke="black" stroke-width="3.2"/><path d="M36 25L28 29L36 33Z"/></g>').join('')
        break
      }
      if(c.shape==='cyclists'){
        svg+='<g fill="none" stroke="black" stroke-width="2.2" stroke-linejoin="round" stroke-linecap="round"><circle cx="22" cy="43" r="6"/><circle cx="42" cy="43" r="6"/><path d="M22 43L28 33H38L31 43H22M31 43L27 29M25 29H30M42 43L36 28H33"/></g>'
        break
      }
      svg+=
      (c.shape==='roadWork'?'<circle cx="36" cy="24" r="3"/><path d="M34 28L26 33L24 41L18 49M26 34L32 40L33 49M33 29L35 35L39 36" stroke="black" fill="none" stroke-width="3.5" stroke-linejoin="round"/><path d="M22 29L45 44" stroke="black" stroke-width="2"/><path d="M36 50L42 42L46 43L51 50Z"/>':text(c.text,24,'black',46));break
    case 'school':case 'schoolEnd':svg=rect('#ffed66')+text('ZONA',13,'black',20)+text('ŠKOLE',13,'black',35)+text('⚑',19,'black',54)+(c.shape==='schoolEnd'?slash:'');break
    case 'parkingBan':case 'stoppingBan':svg=disk(blue,red,6)+'<path d="M13 13L51 51'+(c.shape==='stoppingBan'?'M13 51L51 13':'')+'" stroke="red" stroke-width="6"/>';break
    case 'end':case 'endAll':svg=disk('white','#555',3)+(c.shape==='end'?text('50',24,'#888'):'')+slash;break
    case 'cross':svg='<path d="M4 15L60 49M4 49L60 15" stroke="'+red+'" stroke-width="8"/>';break
    case 'lamp':svg='<rect x="19" width="26" height="64" rx="8" fill="#203242"/>'+['red','gold','lime'].map((v,i)=>'<circle cx="32" cy="'+(12+i*20)+'" r="8" fill="'+(c.text.includes(String(i))||c.text==='3'?v:'#526474')+'"/>').join('');break
    case 'directionSignal':{
      const [angle,lit]=c.text.split(':')
      svg='<rect x="19" width="26" height="64" rx="8" fill="#203242"/>'
      ;['#ff4242','#ffd400','#48ff85'].forEach((color,i)=>{
        svg+='<g transform="translate(32 '+(12+20*i)+') rotate('+angle+')"><circle r="9" fill="#101921"/>'
        if(lit.includes(String(i)))svg+='<path fill="'+color+'" d="M-7 -2H0V-6L8 0L0 6V2H-7Z"/>'
        svg+='</g>'
      })
      break
    }
    case 'arrowSignal':
      svg='<rect x="6" y="6" width="52" height="52" rx="9" fill="#203242"/>'+disk('#101921','#526474',2)
      if(c.text!=='off')svg+='<path transform="rotate('+(c.text==='left'?180:0)+' 32 32)" fill="#48ff85" d="M13 28H35V18L52 32L35 46V36H13Z"/>'
      break
    default:svg=rect('white',14,36)+text(c.text)
  }
  return '<svg viewBox="0 0 64 64" aria-hidden="true">'+svg+'</svg>'
}
function renderCatalog(){
  const term=norm($('search').value.trim())
  $('groups').replaceChildren(...['',...new Set(catalog.map(c=>c.group))].map(group=>{
    const b=button(group||'Sve',()=>{category=group;renderCatalog()})
    b.classList.toggle('active',category===group);return b
  }))
  const items=catalog.filter(c=>(!category||c.group===category)&&norm(c.title+' '+c.id+(c.group==='Opasnost'?' upozorenje':'')+(c.id==='ROUNDABOUT_AHEAD'?' kružni tok':'')).includes(term))
  $('catalog').replaceChildren(...items.map(c=>{
    const b=button(c.title,()=>{
      if(!current())return
      edit(()=>{
        Object.assign(current(),{code:c.id,status:'confirmed',value:current().code===c.id?current().value:''})
        if(advanceAfterChoice)selectNextPending()
      })
      $('picker').close()
    })
    b.insertAdjacentHTML('afterbegin',icon(c))
    return b
  }))
  if(!items.length)txt('catalog','Nema rezultata.')
}
let advanceAfterChoice=false
function choose(advance=false){
  if(!current())return
  advanceAfterChoice=advance===true
  category='';$('search').value='';renderCatalog();modal('picker');$('search').focus()
}
$('choose').onclick=choose
$('value').oninput=e=>{
  if(!current()||failed)return
  const value=e.target.value
  edit(()=>{current().value=value})
}
$('value').onkeydown=e=>{if(e.key==='Enter')e.target.blur()}
$('search').oninput=renderCatalog
$('search').onkeydown=e=>{if(e.key==='Enter'&&$('catalog').children.length===1)$('catalog').firstElementChild.click()}

function updateList(){
  const done=frames.filter(f=>f.complete).length
  txt('progress',done+' / '+frames.length+' završeno · '+frames.filter(f=>f.detected).length+' sa detekcijama')
  $('bar').max=frames.length||1;$('bar').value=done
  const idx=queue.indexOf(frame)
  const start=Math.max(0,Math.min(idx-18,queue.length-60))
  txt('queueInfo',queue.length?(idx+1)+' / '+queue.length:'Nema kadrova')
  const rows=queue.slice(start,start+60).map(f=>{
    const b=button('',()=>openFrame(f))
    const label=document.createElement('b')
    label.textContent=frameLabel(f)
    const time=document.createElement('small')
    time.textContent=date(f.time).split(' ').pop()
    const status=document.createElement('span')
    status.textContent=f.complete?'✓':f.revision?'✎':f.detected?'AI':'–'
    status.className=f.complete?'done':'wait'
    b.append(label,time,status)
    b.title=f.archive+' · '+date(f.time)+' · '+f.id
    b.classList.toggle('active',frame===f)
    return b
  })
  const before=start?[button('↑ Prethodnih 60',()=>openFrame(queue[Math.max(0,start-42)]))]:[]
  const after=start+60<queue.length?[button('↓ Sledećih 60',()=>openFrame(queue[start+60]))]:[]
  $('frames').replaceChildren(...before,...rows,...after)
  if(idx>=0)$('frames').scrollTop=rows[idx-start].offsetTop-rows[0].offsetTop-$('frames').clientHeight/2
  $('prev').disabled=idx<=0;$('next').disabled=idx<0||idx===queue.length-1
}
function frameLabel(f){return '#'+f.batch+' - '+f.number}
function matchesFrame(f,q){
  if(!q||q===f.id)return true
  const code=q.trim().replace(/^#/,'').replaceAll(/\s/g,'')
  return code===String(f.number)||code===f.batch+'-'+f.number
}
const reviewKeys=new Set(new URLSearchParams(location.hash.slice(1)).get('nacrti')?.split(',').filter(k=>/^[a-f0-9]{64}$/.test(k)))
if(reviewKeys.size){
  $('filter').add(new Option('Nacrti iz pregleda','review'))
  $('filter').value='review'
}
const signOptions=[...catalog,{id:'UNKNOWN',title:'Nepoznat znak'}]
  .sort((a,b)=>a.title.localeCompare(b.title,'sr-Latn',{numeric:true}))
const initialSign=new URLSearchParams(location.search).get('znak')
for(const {id,title} of signOptions)$('signFilter').add(new Option(title,id,false,id===initialSign))
function matchesSign(item,code){
  return item.code===code&&item.status!=='rejected'
}
const signalReasons={first:'Prvi kadar',change:'Promena svetla',arrow:'Dopunska strelica',before:'Pre promene',after:'Posle promene',redYellow:'Crveno i žuto',waiting:'Stajanje',approach:'Prilazak'}
function showSignal(f){
  $('signalStrip').hidden=!f?.signal
  if(!f?.signal)return
  const stamp=Date.parse(f.time),s=f.signal
  const titles=g=>g.signal.items.map(i=>classes.get(i.code)?.title||i.code).join(', ')
  const reason=g=>signalReasons[g.reason]||'Semafor'
  txt('signalDetails',[reason(f),s.full?'Ceo kadar':'Isečak',s.speed==null?'Bez brzine':s.speed+' km/h',
    date(f.time)+'.'+String(stamp%1000).padStart(3,'0'),'Telefon: '+titles(f)].join(' · '))
  const nearby=frames.filter(g=>g.signal&&g.group===f.group&&Math.abs(Date.parse(g.time)-stamp)<=2000)
  $('signalTimeline').replaceChildren(...nearby.map(g=>{
    const diff=Date.parse(g.time)-stamp
    const b=button(diff?(diff>0?'+':'')+diff+' ms':'Sada',()=>{
      if(failed)return
      if(!queue.includes(g)){
        $('filter').value='signals';$('number').value='';$('signFilter').value=''
        filter(g.key)
      }else openFrame(g)
    })
    b.classList.toggle('active',g===f)
    b.title=reason(g)+' · '+titles(g)
    return b
  }))
  $('signalTimeline').querySelector('.active')?.scrollIntoView({block:'nearest',inline:'center'})
}
function filteredPool(){
  const group=$('route').value,mode=$('filter').value,q=$('number').value.trim().replace(/^#/,'')
  return frames.filter(f=>(!group||f.group===group)&&matchesFrame(f,q)&&
    ({signals:!!f.signal,transitions:f.signal&&['change','arrow','redYellow'].includes(f.reason),drafts:f.revision>0&&!f.complete,review:reviewKeys.has(f.key)&&f.revision>0&&!f.complete,pending:!f.complete,detected:f.detected,empty:!f.detected,done:f.complete,order:true,all:true})[mode])
}
function updateSignCounts(pool){
  const select=$('signFilter'),counts=new Map()
  for(const f of pool){
    const codes=new Set(f.items.filter(item=>item.status!=='rejected').map(item=>item.code))
    for(const id of codes)counts.set(id,(counts.get(id)||0)+1)
  }
  signOptions.forEach(({id,title},i)=>{
    select.options[i+1].text=title+' ('+(counts.get(id)||0)+')'
  })
}
function rebuildQueue(){
  const pool=filteredPool(),code=$('signFilter').value,mode=$('filter').value
  updateSignCounts(pool)
  queue=code?pool.filter(f=>f.items.some(item=>matchesSign(item,code))):pool
  if(mode==='all'||mode==='pending')queue.sort((a,b)=>Number(b.detected)-Number(a.detected))
}
function filter(keep){
  rebuildQueue()
  const match=queue.find(f=>f.key===keep)
  const first=$('signFilter').value?queue[0]:queue.find(f=>!f.complete)||queue[0]
  openFrame(match||first)
}
async function openFrame(f){
  if(failed)return
  if(frame&&f!==frame&&$('signFilter').value&&queue.includes(frame))rebuildQueue()
  const id=++generation
  drag=null;frame=f
  showSignal(f)
  if(!f||finding?.key!==f.key){finding=null;$('finding').hidden=true}
  const code=$('signFilter').value
  selected=f?.items.findIndex(i=>code?matchesSign(i,code):i.status==='pending')??-1
  if(selected===-1&&f?.items.length)selected=0
  historyStack=[];drawMode=false;zoom=1;offset=[0,0]
  photo?.close();photo=null
  $('empty').hidden=false
  txt('empty',f?'Učitavam sliku…':'Nema kadrova za ovaj izbor.')
  txt('title',f?'Kadar '+frameLabel(f):'Pregled')
  txt('meta',f?date(f.time)+' · '+f.width+' × '+f.height+' · '+(f.reason==='interval'?'Interval':f.reason==='detection'?'Detekcija':f.source):'')
  txt('notice','')
  updateList();render()
  if(!f)return
  localStorage.setItem('training-current',f.key)
  try{
    const bitmap=await createImageBitmap(await api('image/'+f.key))
    if(id!==generation){bitmap.close();return}
    photo=bitmap;$('empty').hidden=true;render()
    finding?.onPhoto?.()
  }catch(e){if(id===generation)error(e)}
}
async function refresh(){
  await saveQueue
  if(failed)return
  const list=await api('list')
  if(saving||drag||document.querySelector('dialog[open]'))return
  frames=list.sort((a,b)=>a.time.localeCompare(b.time))
  const groups=new Map()
  for(const f of frames)groups.set(f.group,(groups.get(f.group)||0)+1)
  const old=$('route').value
  $('route').replaceChildren(new Option('Sve vožnje',''),...[...groups].map(([key,count])=>new Option(
    (key.startsWith('route-')?date(key.slice(6)):'Ostalo · '+key.slice(6))+' ('+count+')',key)))
  if(groups.has(old))$('route').value=old
  const number=new URLSearchParams(location.search).get('kadar')
  filter(frame?.key||(number&&frames.find(f=>matchesFrame(f,number))?.key)||localStorage.getItem('training-current'))
}
function step(n){
  const f=queue[queue.indexOf(frame)+n]
  if(f)openFrame(f)
}
$('prev').onclick=()=>step(-1);$('next').onclick=()=>step(1)
for(const id of ['route','filter','signFilter','number'])$(id).oninput=()=>filter()
async function poll(){
  try{
    const s=await api('status')
    txt('importInfo',s.progress+(s.errors.length?' · '+s.errors.join(' · '):''))
    $('scan').disabled=s.running
    if(s.running&&!frames.length&&s.total>s.pending)await refresh()
    if(!s.running&&(wasRunning||!frames.length)){
      if(saving||drag||document.querySelector('dialog[open]')){setTimeout(poll,1000);return}
      await refresh()
    }
    wasRunning=s.running
    if(s.running)setTimeout(poll,1800)
  }catch(e){error(e)}
}
$('scan').onclick=async()=>{
  try{await api('scan',{});wasRunning=true;await poll()}catch(e){error(e)}
}

const unsaved=new Set()
function persist(target=frame){
  const data=clone({items:target.items,complete:target.complete})
  saving++;txt('saveState','Čuvam…')
  saveQueue=saveQueue.then(async()=>{
    if(failed){unsaved.add(target);return}
    const saved=await api('save/'+target.key,{...data,revision:target.revision})
    target.revision=saved.revision
    unsaved.delete(target)
  }).catch(e=>{
    failed=true;unsaved.add(target)
    txt('notice',frameLabel(target)+' · Čuvanje nije uspelo. '+e.message)
  }).finally(()=>{
    saving--
    if(!saving)$('recovery').hidden=!failed
    if(!saving){txt('saveState',failed?'Nije sačuvano':'✓ Sačuvano');updateSignCounts(filteredPool());updateList()}
  })
  return saveQueue
}
$('retrySave').onclick=async()=>{
  if(saving||!failed)return
  failed=false;$('recovery').hidden=true;txt('notice','')
  const finished=frame?.complete&&unsaved.has(frame)
  for(const target of unsaved)persist(target)
  await saveQueue
  if(!failed&&finished)advance()
}
$('reloadSaved').onclick=()=>{
  if(!saving&&confirm('Odbaci nesačuvane izmene na '+unsaved.size+' kadrova i učitaj sačuvane oznake?')){
    failed=false;location.reload()
  }
}
window.onbeforeunload=e=>{if(saving||failed){e.preventDefault();e.returnValue=''}}
function snapshot(){return clone({items:frame.items,complete:frame.complete,selected})}
function edit(change,previous=snapshot()){
  if(failed)return
  historyStack.push(previous)
  if(historyStack.length>40)historyStack.shift()
  frame.complete=false;change();txt('notice','');render();return persist()
}
$('undo').onclick=()=>{
  if(!historyStack.length||failed)return
  const last=historyStack.pop()
  selected=last.selected;frame.items=last.items;frame.complete=last.complete;render();persist()
}
function selectNextPending(){
  const items=frame.items
  for(let step=1;step<items.length;step++){
    const next=(selected+step)%items.length
    if(items[next].status==='pending'){
      selected=next
      drawMode=false
      return
    }
  }
}
$('accept').onclick=()=>{
  if(!current())return
  if(!classes.has(current().code))return choose(true)
  edit(()=>{current().status='confirmed';selectNextPending()})
}
$('reject').onclick=()=>{
  if(!current())return
  edit(()=>{
    if(current().status==='rejected'){current().status='pending';return}
    current().status='rejected'
    selectNextPending()
  })
}
$('finish').onclick=async()=>{
  if(!frame||!photo||failed)return
  const pending=frame.items.findIndex(i=>i.status==='pending')
  if(pending>=0){selected=pending;render();txt('notice','Potvrdi, ispravi ili odbaci sve žute okvire.');return}
  const id=generation
  await edit(()=>{frame.complete=true})
  if(id!==generation||failed||!frame.complete)return
  advance()
}
function advance(){
  const before=queue.indexOf(frame)
  if($('signFilter').value){
    const next=queue[before+1]
    rebuildQueue()
    if(next&&queue.includes(next))openFrame(next)
    else{
      if(queue.includes(frame))updateList()
      else openFrame(queue.at(-1))
      txt('notice','Pregled izabranog znaka je završen.')
    }
    return
  }
  const next=queue.slice(before+1).find(f=>!f.complete)||queue.find(f=>!f.complete)
  if(['pending','drafts','review'].includes($('filter').value))filter(next?.key)
  else if(next)openFrame(next)
  else txt('notice','Svi prikazani kadrovi su završeni.')
}
function render(){
  const items=frame?.items||[],item=current()
  txt('amount','· '+items.length)
  $('objects').replaceChildren(...items.map((o,i)=>{
    const c=classes.get(o.code)
    const b=button('',()=>{selected=i;drawMode=false;render()})
    b.classList.toggle('active',selected===i)
    b.classList.toggle('rejected',o.status==='rejected')
    b.insertAdjacentHTML('afterbegin',icon(c))
    const title=document.createElement('div')
    title.textContent=(i+1)+'. '+(c?.title||'Izaberi vrstu znaka')
    const detail=document.createElement('small')
    detail.textContent=({confirmed:'✓ Potvrđeno',pending:'Za proveru',rejected:'Odbačeno'})[o.status]+
      (o.model==null?' · Ručno':' · '+['YOLO','D-FINE','Telefon'][o.model]+(o.score==null?'':' '+Math.round(o.score*100)+'%'))
    title.append(detail);b.append(title);return b
  }))
  $('editor').hidden=!item
  $('objects').querySelector('.active')?.scrollIntoView({block:'nearest'})
  $('undo').disabled=!historyStack.length
  $('draw').classList.toggle('active',drawMode)
  $('finish').disabled=!photo
  txt('finish',items.some(o=>o.status!=='rejected')?'Završi i nastavi →':'Bez znakova · završi →')
  if(item){
    $('value').hidden=!['HEIGHT_LIMIT','OTHER','SUPPLEMENT','NO_TRUCK','NO_TRUCK_BUS','END_SPEED'].includes(item.code)
    if($('value').value!==(item.value||''))$('value').value=item.value||''
    txt('choose',classes.has(item.code)?'Promeni znak':'Izaberi znak')
    txt('reject',item.status==='rejected'?'Vrati':'✕ Nije znak')
    $('accept').disabled=item.status==='confirmed'
  }
  draw()
}
function draw(){
  const w=canvas.width,h=canvas.height
  ctx.clearRect(0,0,w,h)
  if(!photo)return
  scale=Math.min(w/photo.width,h/photo.height)*zoom
  const x=(w-photo.width*scale)/2+offset[0],y=(h-photo.height*scale)/2+offset[1]
  ctx.drawImage(photo,x,y,photo.width*scale,photo.height*scale)
  if(finding?.hit){
    const [a,b,c,d]=finding.hit.box
    ctx.save();ctx.strokeStyle='#ff88ed';ctx.lineWidth=3;ctx.setLineDash([6,4])
    ctx.strokeRect(x+a*scale-3,y+b*scale-3,c*scale+6,d*scale+6)
    ctx.restore()
  }
  txt('reset',Math.round(zoom*100)+'%')
  frame.items.forEach((item,i)=>{
    if(item.status==='rejected')return
    const [a,b,c,d]=item.box
    const left=x+a*scale,top=y+b*scale
    const color=item.status==='confirmed'?'#52f8c7':'#ffce43'
    ctx.strokeStyle=color;ctx.fillStyle=color;ctx.lineWidth=i===selected?3:1.5
    ctx.strokeRect(left,top,c*scale,d*scale)
    ctx.fillRect(left,Math.max(0,top-17),19,17)
    ctx.fillStyle='#102838';ctx.font='bold 12px system-ui';ctx.fillText(i+1,left+3,Math.max(0,top-17)+13)
    if(i===selected){
      ctx.fillStyle='#fff'
      for(const u of [left,left+c*scale])for(const v of [top,top+d*scale])ctx.fillRect(u-3,v-3,6,6)
    }
  })
  const item=current()
  if(item){
    const [a,b,c,d]=item.box,s=Math.min(296/c,142/d,8),crop=$('crop').getContext('2d')
    crop.clearRect(0,0,320,160)
    crop.drawImage(photo,a,b,c,d,160-c*s/2,80-d*s/2,c*s,d*s)
  }
}
new ResizeObserver(()=>{
  canvas.width=canvas.clientWidth;canvas.height=canvas.clientHeight;draw()
}).observe($('stage'))
function point(e){
  return [clamp((e.offsetX-canvas.width/2-offset[0])/scale+photo.width/2,photo.width),
    clamp((e.offsetY-canvas.height/2-offset[1])/scale+photo.height/2,photo.height)]
}
function magnify(n,x=canvas.width/2,y=canvas.height/2){
  if(!photo||drag)return
  const z=Math.min(12,Math.max(1,zoom*n)),k=z/zoom
  offset=z===1?[0,0]:[x-canvas.width/2,y-canvas.height/2].map((v,i)=>v-(v-offset[i])*k)
  zoom=z;draw()
}
$('reset').onclick=()=>magnify(1/zoom)
$('plus').onclick=()=>magnify(1.4)
$('minus').onclick=()=>magnify(1/1.4)
canvas.onwheel=e=>{e.preventDefault();magnify(e.deltaY>0?.8:1.25,e.offsetX,e.offsetY)}
$('draw').onclick=()=>{drawMode=!drawMode;render()}
canvas.onpointerdown=e=>{
  if(!photo||failed||drag||e.button===2)return
  canvas.setPointerCapture(e.pointerId)
  if(space||e.button===1){drag={pan:true,x:e.offsetX,y:e.offsetY,offset};return}
  const [x,y]=point(e),old=snapshot()
  const [l,t,w,h]=current()?.box||[0,0,0,0]
  const corner=!drawMode&&current()&&current().status!=='rejected'&&
    Math.min(Math.abs(x-l),Math.abs(x-l-w))*scale<7&&Math.min(Math.abs(y-t),Math.abs(y-t-h))*scale<7
  if(corner){
    drag={old,x:x<l+w/2?l+w:l,y:y<t+h/2?t+h:t}
    return
  }
  selected=drawMode?-1:frame.items.findLastIndex(({status,box:[l,t,w,h]})=>status!=='rejected'&&x>=l&&x<=l+w&&y>=t&&y<=t+h)
  if(selected<0){
    selected=frame.items.length;frame.items.push({code:'UNKNOWN',box:[x,y,1,1],status:'pending'})
    drag={old,x,y,added:true}
  }else drag={old,x,y,move:[...current().box]}
  drawMode=false;draw()
}
canvas.onpointermove=e=>{
  if(!drag)return
  if(drag.pan){offset=[drag.offset[0]+e.offsetX-drag.x,drag.offset[1]+e.offsetY-drag.y];draw();return}
  const [x,y]=point(e),a=drag.x,b=drag.y
  if(drag.move){
    const [l,t,w,h]=drag.move
    current().box=[clamp(l+x-a,photo.width-w),clamp(t+y-b,photo.height-h),w,h]
  }else current().box=[Math.min(x,a),Math.min(y,b),Math.max(1,Math.abs(x-a)),Math.max(1,Math.abs(y-b))]
  drag.changed=true;draw()
}
function cancelDrag(){
  if(drag?.old){frame.items=drag.old.items;selected=drag.old.selected}
  drag=null;render()
}
canvas.onpointercancel=cancelDrag
canvas.onpointerup=()=>{
  if(!drag)return
  if(drag.pan){drag=null;return}
  if(!drag.changed||Math.min(...current().box.slice(2))<3){
    if(drag.added)return cancelDrag()
    frame.items=drag.old.items;drag=null;render();return
  }
  const action=drag;drag=null
  edit(()=>{},action.old)
  if(action.added)choose()
}

$('help').onclick=()=>show('Rad sa kadrovima',
  '← / →    Prethodni i sledeći kadar\nTab    Sledeći okvir na slici\nK    Katalog i ispravka oznake\nP    Potvrdi predlog\nX    Odbaci ili vrati okvir\nN    Nacrtaj novi okvir i preko postojećeg\nCtrl+Z    Poništi izmenu na ovom kadru\nEnter    Završi pregled i pređi na sledeći\nEsc    Zatvori prozor ili prekini crtanje\n\nZa pomeranje okvira prevuci njegovu unutrašnjost. Za promenu veličine prevuci beli ugao izabranog okvira. Točkić zumira oko kursora. Razmak i prevlačenje pomeraju sliku.\n\nŽuti okvir je predlog. Zeleni je potvrđena oznaka. Rezultat uz model se odnosi na prvobitni predlog. Sve izmene se lokalno čuvaju kao nacrt do završetka kadra.')
$('export').onclick=()=>{
  const n=frames.filter(f=>f.complete).length
  show('Izvoz za YOLO','Broj završenih kadrova u celoj kolekciji · '+n+
    '\n\nIzvoz uključuje fotografije i potvrđene okvire. Odbijeni predlozi i nedovršeni kadrovi se preskaču. Svaka vožnja ostaje u jednoj grupi. Za trening i validaciju označi kadrove iz najmanje dve vožnje, a za izdvojeni test iz tri.')
  const start=button('Napravi novi skup',async()=>{
    start.disabled=true
    await saveQueue
    if(failed){txt('info','Greška pri čuvanju. Proveri nacrte.');return}
    try{
      const {dir,count,objects}=await api('export',{})
      const message=Object.entries(count).map(([part,n])=>part+' · '+n+' kadrova · '+objects[part]+' oznaka').join('\n')
      show('Izvoz je spreman',message+'\n\n'+dir+'\\data.yaml'+
        (!objects.train||!objects.val?'\n\nPre treninga dopuni oznake u grupama train i val.':'\n\nSkup je pripremljen. Otvori „Trening i modeli” za pokretanje.'))
    }catch(e){show('Izvoz nije uspeo',e.message)}
  })
  start.disabled=!n
  $('info').append(document.createElement('br'),start)
}
window.addEventListener('keydown',e=>{
  if(document.querySelector('dialog[open]')||e.target.matches('input,select,textarea')||!photo)return
  if(e.key==='Escape'){drawMode=false;cancelDrag();return}
  if(drag)return
  if(e.code==='Space'){space=true;e.preventDefault();return}
  const shortcuts={ArrowLeft:'prev',ArrowRight:'next',KeyK:'choose',KeyP:'accept',KeyX:'reject',KeyN:'draw',Enter:'finish'}
  const id=e.ctrlKey&&e.code==='KeyZ'?'undo':e.ctrlKey||e.metaKey||e.altKey?null:shortcuts[e.code]
  if(id){
    e.preventDefault()
    if(!e.repeat)$(id).click()
  }
  if(e.key==='Tab'&&frame.items.length){
    e.preventDefault();selected=(selected+1)%frame.items.length;render()
  }
})
window.addEventListener('keyup',e=>{if(e.code==='Space')space=false})
window.addEventListener('blur',()=>{space=false})
async function initialize(){
  await api('scan',{})
  await refresh()
  if(location.search)history.replaceState(null,'',location.pathname)
  await poll()
}
initialize().catch(error)
