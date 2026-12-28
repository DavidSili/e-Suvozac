(() => {
  if(location.origin!=='http://127.0.0.1:8765') return
  el('offline').hidden=true
  el('online').hidden=false
  el('route').hidden=false
  let testing=false
  const panel=document.querySelector('#lab details'), movie=el('movie')
  const progress=el('progress'), results=el('results')
  panel.open=true
  panel.ontoggle=()=>{if(!panel.open) movie.pause()}
  let generation=0, url, source, review, name, busy=false, queued=false, output

  function reset(){
    generation++
    source=review=output=null
    queued=false
    results.hidden=movie.hidden=el('capture').hidden=true
    movie.pause()
    movie.removeAttribute('src')
    movie.load()
    if(url) URL.revokeObjectURL(url)
    url=null
    panel.open=true
    progress.textContent='Učitavam…'
    return generation
  }
  async function openMedia(file){
    const id=reset()
    name=file.name || 'Slika'
    if(file.type.startsWith('video/')){
      movie.src=url=URL.createObjectURL(file)
      movie.hidden=false
      source=movie
      return
    }
    try{
      const bitmap=await createImageBitmap(file)
      if(id!==generation) return bitmap.close()
      source=bitmap
      request()
    }catch{if(id===generation) progress.textContent='Slika nije podržana.'}
  }
  el('media').onchange=e=>{
    const file=e.target.files[0]
    e.target.value=''
    if(file) openMedia(file)
  }
  window.addEventListener('paste',e=>{
    const file=Array.from(e.clipboardData.files).find(f=>f.type.startsWith('image/'))
    if(file&&!testing){e.preventDefault();openMedia(file)}
  })
  el('frame').onclick=()=>{
    if(!image||loading) return alert('Prvo otvori fasciklu i izaberi kadar.')
    reset()
    source=review=image
    name=dirs[index].name
    request()
  }
  movie.onerror=()=>{if(source===movie) progress.textContent='Pregledač ne može da pročita ovaj video.'}
  movie.onloadeddata=movie.onseeked=movie.onpause=movie.ontimeupdate=()=>{
    if(source===movie && !movie.seeking && movie.readyState>=2) request()
  }
  el('light').onchange=()=>{
    generation++
    output=null
    results.hidden=el('capture').hidden=true
    request()
  }
  el('threshold').oninput=()=>{
    el('percent').value=el('threshold').value+'%'
    render()
  }

  function surface(w,h){
    const c=document.createElement('canvas')
    c.width=w
    c.height=h
    return c
  }
  function prepare(frame,n,pad){
    const ctx=surface(n,n).getContext('2d')
    const scale=n/Math.max(frame.width,frame.height)
    const w=pad?Math.round(frame.width*scale):n,h=pad?Math.round(frame.height*scale):n
    const x=Math.floor((n-w)/2), y=Math.floor((n-h)/2)
    ctx.fillStyle='#727272'
    ctx.fillRect(0,0,n,n)
    ctx.drawImage(frame,x,y,w,h)
    return {pixels:ctx.getImageData(0,0,n,n).data,x,y,w,h}
  }
  function overlaps(a,b){
    const [x,y,w,h]=a,[u,v,p,q]=b
    const area=Math.max(0,Math.min(x+w,u+p)-Math.max(x,u))*
      Math.max(0,Math.min(y+h,v+q)-Math.max(y,v))
    return area>.45*(w*h+p*q-area)
  }
  function project(hits,transform,frame){
    const {x,y,w,h}=transform, kept=[]
    const clip=t=>Math.min(1,Math.max(0,t))
    for(const hit of hits){
      const [cx,cy,bw,bh]=hit.box
      const left=clip((cx-bw/2-x)/w),top=clip((cy-bh/2-y)/h)
      const right=clip((cx+bw/2-x)/w),bottom=clip((cy+bh/2-y)/h)
      const box=[left*frame.width,top*frame.height,(right-left)*frame.width,(bottom-top)*frame.height]
      if(Math.min(box[2],box[3])<1 || kept.some(s=>overlaps(s.box,box))) continue
      kept.push({...hit,box})
    }
    return kept
  }
  function snapshot(source,brightness){
      const w=source.videoWidth||source.width,h=source.videoHeight||source.height
      if(!w||!h) throw Error('Kadar nije dostupan.')
      const scale=Math.min(1,1920/Math.max(w,h))
      const frame=surface(Math.max(1,Math.round(w*scale)),Math.max(1,Math.round(h*scale)))
      const ctx=frame.getContext('2d')
      ctx.filter='brightness('+brightness+')'
      ctx.drawImage(source,0,0,frame.width,frame.height)
      return frame
  }
  async function detect(frame){
      const inputs=[prepare(frame,768,true),prepare(frame,640,false)]
      const response=await fetch('/detect',{method:'POST',
        body:new Blob(inputs.map(i=>i.pixels),{type:'application/octet-stream'})})
      if(!response.ok) throw Error(response.status===429?'Server je zauzet.':'Greška pri analizi.')
      const data=await response.json()
      return {frame,models:data.map((d,i)=>project(d.hits,inputs[i],frame)),
        times:data.map(d=>d.ms),hashes:data.map(d=>d.sha256)}
  }
  async function request(){
    if(testing||!source || (source===movie && movie.readyState<2)) return
    if(busy){queued=true;return}
    busy=true
    const id=generation
    try{
      const frame=snapshot(source,el('light').value)
      const title=name+(source===movie?' · '+movie.currentTime.toFixed(2)+' s':'')
      if(!output) progress.textContent='Analiziram '+title
      const result=await detect(frame)
      if(id!==generation) return
      output={...result,title}
      el('capture').hidden=!!review||el('light').value!=='1'
      progress.textContent=title+' · YOLO26s '+result.times[0]+' ms · D-FINE '+result.times[1]+' ms'
      render()
    }catch(error){
      if(id===generation) progress.textContent='Proveri lokalni server. '+error.message
    }finally{
      busy=false
      if(queued){queued=false;request()}
    }
  }
  setupRoute({
    detect,snapshot,
    capture(){movie.pause();return output},
    lock(value){
      if(value && busy)return false
      testing=value
      if(value)movie.pause()
      el('lab').inert=value
      return true
    }
  })
  function render(){
    if(!output) return
    results.hidden=false
    const {frame,models}=output
    models.forEach((hits,i)=>{
      const card=results.children[i], canvas=card.querySelector('canvas'), list=card.querySelector('div')
      canvas.width=frame.width
      canvas.height=frame.height
      const ctx=canvas.getContext('2d'), unit=Math.max(1,frame.width/640)
      ctx.drawImage(frame,0,0)
      ctx.lineWidth=2*unit
      ctx.font='bold '+14*unit+'px system-ui'
      const color=i?'#5bf5df':'#ffcf38'
      list.replaceChildren()
      const visible=hits.filter(s=>s.score>=el('threshold').value/100)
      if(!visible.length) list.textContent='Nema detekcija iznad praga.'
      visible.forEach(({label,score,box},j)=>{
        const [x,y,w,h]=box
        ctx.strokeStyle=color
        ctx.strokeRect(...box)
        const top=Math.max(0,y-20*unit),left=Math.min(x,frame.width-32*unit)
        ctx.fillStyle=color
        ctx.fillRect(left,top,32*unit,20*unit)
        ctx.fillStyle='#102939'
        ctx.fillText(j+1,left+4*unit,top+15*unit)
        const speed=/^\d+$/.test(label)
        const caption=speed?label+' km/h':({UNKNOWN:'Znak',TRAFFIC_LIGHT:'Semafor'})[label]||label
        const row=document.createElement('div')
        row.textContent=(j+1)+'. '+caption+' · '+Math.round(score*100)+'% '
        if(review){
          const button=document.createElement('button')
          button.textContent='+ Za proveru'
          button.onclick=()=>{
            if(loading||review!==image) return alert('Kadar je promenjen. Ponovo uzmi kadar iz pregleda.')
            const rect=box.map((v,k)=>Math.round(v*(k%2?image.height/frame.height:image.width/frame.width)))
            const existing=signs.findIndex(s=>overlaps(s.box,rect))
            if(existing>=0){select(existing);button.textContent='Već označeno';return}
            signs.push({id:null,box:rect,code:speed?'RS:II-30':label,value:speed?label:'',group:'',status:'pending'})
            changed()
            select(signs.length-1)
            button.textContent='Dodato'
          }
          row.append(button)
        }
        list.append(row)
      })
    })
  }
})()
