'use strict'
const fs=require('node:fs')
const file=require.resolve('./catalog.js')
let version
module.exports=function currentCatalog(){
  const modified=fs.statSync(file,{bigint:true}).mtimeNs
  if(modified!==version){
    delete require.cache[file]
    const next=require(file)
    version=modified
    return next
  }
  return require(file)
}
