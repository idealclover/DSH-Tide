import { createHash } from 'node:crypto'
import { createRequire } from 'node:module'
import { closeSync, constants, fstatSync, lstatSync, openSync, readFileSync } from 'node:fs'
import { join, isAbsolute } from 'node:path'
import { homedir } from 'node:os'

const engines = new Set(['codex','antigravity','claude','cursor','opencode','zcode','kimi','grok','copilot'])
const maxBytes = 512 * 1024

// Correlation on the already authorised session stream. Do not publish the
// sidecar, real native identifiers, paths or model/account information.
export function bindingTags(document, owner) {
  if (document?.schema !== 'dsh.federated.state.v1' || document.dshSessionId !== owner ||
    !document.bindings || typeof document.bindings !== 'object' || Array.isArray(document.bindings)) return null
  const tags = []
  for (const [engine, binding] of Object.entries(document.bindings)) {
    const id = binding?.nativeSessionId
    if (!engines.has(engine) || typeof id !== 'string' || !id || id.length > 1024) continue
    tags.push(createHash('sha256').update(JSON.stringify([engine,id])).digest('hex'))
  }
  return tags.sort()
}

export function linksFor(root, id) {
  if (!isAbsolute(root) || !id || id==='.' || id==='..' || id.length>512) return null
  let fd
  try {
    const dir=join(root,encodeURIComponent(id))
    if (!lstatSync(dir).isDirectory()) return null
    fd = openSync(join(dir,'state.v1.json'),constants.O_RDONLY | (constants.O_NOFOLLOW??0) | (constants.O_NONBLOCK??0))
    const info=fstatSync(fd)
    if (!info.isFile() || info.size > maxBytes) return null
    return bindingTags(JSON.parse(readFileSync(fd,'utf8')),id)
  } catch(e) {
    return e?.code==='ENOENT'?[]:null
  } finally {
    if (fd!==undefined) closeSync(fd)
  }
}

function resolveSchema() {
  // The CLI distribution already includes the same schema runtime as Cordis.
  for (const anchor of [
    process.env.DSH_INSTALL_DIR && join(process.env.DSH_INSTALL_DIR,'package.json'),
    process.argv[1], import.meta.url
  ]) {
    if (!anchor) continue
    try { return createRequire(anchor)('zod').z } catch {}
  }
}

export function installLinks(ctx) {
  if (typeof ctx.inject !== 'function') return
  ctx.inject(['sessionProjections','federatedHarness'],async scope=>{
    const z = resolveSchema()
    if(!z) return
    const configured=scope.federatedHarness?.state?.root
    const root=configured ?? join(process.env.DSH_HOME || join(homedir(),'.dsh'),'federated-harness','sessions')
    if(typeof root!=='string'||!isAbsolute(root))return
    const views=new WeakMap()
    await scope.sessionProjections.register({
      key:'tideLinks', stateVersion:1,
      stateSchema:z.object({id:z.string()}),
      init:header=>({id:header.id}),
      apply:(state,event)=>['turn/end','command/run','turn/start'].includes(event.type)?{...state}:state,
      wire:{
        viewSchema:z.array(z.string().length(64)).nullable(),
        view(state){
          const now=Date.now()
          const last=views.get(state)
          if(last&&now-last.at<2000)return last.value
          const tags=linksFor(root,state.id)
          const value=last&&JSON.stringify(last.value)===JSON.stringify(tags)?last.value:tags
          views.set(state,{at:now,value})
          return value
        }
      }
    })
  })
}

