// Export the attributed Together marks at 4x. Run from the repo with sharp available.
const sharp = require('sharp')
const fs = require('node:fs')
const path = require('node:path')
async function exportBrands(){
  const dir=path.join(__dirname,'brands')
  const marks={}
  const pictures=[]
  for (const [i,file] of fs.readdirSync(dir).filter(f=>f.endsWith('.svg')).sort().entries()){
    const name=file.split('.')[0]
    const data=await sharp(path.join(dir,file),{density:288}).resize(192,192).png().toBuffer()
    const stats=await sharp(await sharp(data).extract({left:40,top:40,width:112,height:112}).png().toBuffer()).stats()
    if (stats.channels.slice(0,3).every(c=>c.min>218))throw Error('Empty mark: '+name)
    fs.writeFileSync(path.resolve(__dirname,'../app/assets/agents',name+'.png'),data)
    if(['dsh','codex','antigravity'].includes(name))marks[name]='data:image/png;base64,'+data.toString('base64')
    pictures.push({input:await sharp(data).resize(76).toBuffer(),top:Math.floor(i/5)*90+7,left:(i%5)*90+7})
  }
  if(pictures.length!==10)throw Error('Expected ten agent marks')
  const source=path.resolve(__dirname,'../plugin/client.js')
  let body=fs.readFileSync(source,'utf8')
  for(const [id,url] of Object.entries(marks)){
    body=body.replace(new RegExp('('+id+':\\s*)[\'"]data:image/[^\'"]+[\'"]'),(_,key)=>key+"'"+url+"'")
  }
  fs.writeFileSync(source,body)
  if(fs.existsSync('.scratch'))await sharp({create:{width:450,height:180,channels:3,background:'#0d1b22'}}).composite(pictures).png().toFile('.scratch/agent-sheet.png')
}
exportBrands().catch(e=>{console.error(e);process.exitCode=1})
