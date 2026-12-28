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
if(typeof module!=='undefined')module.exports={overlaps,project}
