import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import vm from 'node:vm'
import http from 'node:http'
import { apply } from '../plugin/index.js'

function client({ extra = false, previous = false, clipboard } = {}) {
  const endpoints = ['tideMobile/attachment', 'tideMobile/models', 'tideMobile/page', ...(extra ? ['unrelated/write'] : [])]
  let granted = previous ? [{ packageName: 'dsh-tide', endpoints: endpoints.slice(1) }] : []
  const manual = []
  const settings = () => ({
    writable: true,
    config: { remoteRpcPluginGrants: granted, remoteRpcAllowlist: manual },
    remoteRpcPlugins: [{ packageName: 'dsh-tide', endpoints }],
  })
  let module,
    injection,
    fake,
    current,
    installs = 0
  vm.runInNewContext(fs.readFileSync(new URL('../plugin/client.js', import.meta.url), 'utf8'), {
    navigator: { clipboard },
    window: {
      __ModuleLoader__: {
        load(entry) {
          module = entry
        },
      },
    },
    crypto,
    AbortSignal,
  })
  const plugin = module.factory((name) => {
    assert.equal(name, 'react')
    return {}
  })
  const expected = ['ds-harness-remote', 'dsh-harness-together']
  const reply = (value) => ({ ok: true, value })
  const slots = {
    inject(key, fn) {
      assert.equal(key, 'plugins.bundle.config')
      fn()
    },
    register(plan, comp) {
      assert.equal(typeof comp, 'function')
      assert.equal(plan.key, 'dsh-tide')
      injection = plan.inject()
    },
  }
  plugin.apply({
    slots,
    get(key) {
      if (key === 'remote.pluginManager') return fake
      if (key === 'remote.federatedHarnessModels')
        return {
          runtimeStatus: (id, probe) => {
            assert.equal(probe, false)
            return reply({ registered: id === 'codex', profileEnabled: true })
          },
        }
    },
    connection: {
      rpc: {
        call: async (prefix, op, payload) => {
          assert.equal(prefix, '/ds-harness-remote')
          if (op === 'status')
            return reply({ host: { online: true, authorized: true, connectedClients: ['mock'] } })
          if (op === 'settings.get') return reply(settings())
          current = op
          if (op === 'settings.remoteRpcPlugin.set') {
            assert.equal(payload.packageName, 'dsh-tide')
            assert.deepEqual([...payload.endpoints], ['tideMobile/attachment', 'tideMobile/models', 'tideMobile/page'])
            granted = payload.enabled
              ? [{ packageName: payload.packageName, endpoints: payload.endpoints }]
              : []
            return reply(settings())
          }
          throw Error('Unexpected mutation')
        },
      },
    },
  })
  return {
    api: injection.api,
    connect() {
      fake = {
        listBundles: () => reply(expected.map((name) => ({ name, enabled: true, version: '1.0.0' }))),
        inspect: (name) =>
          reply({ name, status: 'accepted', kind: 'registry', bundle: true, version: '1.2.3' }),
        installBundle: (spec, opt) => {
          assert.equal(spec, expected[0] + '@1.2.3')
          assert.equal(opt.expected.version, '1.2.3')
          installs++
          return reply({ application: 'applied' })
        },
      }
    },
    current: () => current,
    manual, clear: () => {granted=[]},
    installs: () => installs,
  }
}
test('late pluginManager and read-only status', async () => {
  const env = client()
  await assert.rejects(env.api.inspect(), /插件管理/)
  env.connect()
  const s = await env.api.inspect()
  assert.equal(s.connected, true)
  assert.equal(s.agents[0], 'Codex · 已注册')
  assert.equal(s.count, 1)
  assert.equal(env.current(), undefined)
})
test('read-only agent check uses local runtime and does not change Remote permissions', async () => {
  const env = client()
  env.connect()
  const result = await env.api.inspect()
  assert.equal(result.agents[1], 'Antigravity CLI · 待配置')
  assert.equal(env.current(), undefined)
})
test('inspect pins version, installation is separate', async () => {
  const env = client()
  env.connect()
  await assert.rejects(env.api.prepare('other'))
  const plan = await env.api.prepare('ds-harness-remote')
  assert.equal(env.installs(), 0)
  await env.api.install(plan)
  assert.equal(env.installs(), 1)
})
test('only the two fixed authenticated downloads are registered', async (t) => {
  const routes = new Map()
  apply({
    effect(fn) {
      fn()
    },
    webServer: {
      register(route) {
        assert.equal(route.kind, 'exact')
        assert.equal(route.auth, undefined)
        routes.set(route.path, route)
      },
    },
  })
  assert.deepEqual([...routes.keys()], ['/tide/download/android', '/tide/download/source'])
  const host = http.createServer((req, res) => routes.get(req.url)?.handler(req, res))
  await new Promise((resolve) => host.listen(0, '127.0.0.1', resolve))
  t.after(() => host.close())
  for (const [path, route] of routes) {
    const url = 'http://127.0.0.1:' + host.address().port + route.path
    const type = path.endsWith('android') ? 'DSH-Tide-arm64.apk' : 'DSH-Tide-source.zip'
    const file = new URL('../plugin/downloads/' + type, import.meta.url)
    assert.equal((await fetch(url, { method: 'POST' })).status, 405)
    const head = await fetch(url, { method: 'HEAD' })
    if (!fs.existsSync(file)) {
      assert.equal(head.status, 404)
      assert.notEqual(process.env.TIDE_DISTRIBUTION, '1', 'Release downloads are required')
      continue
    }
    assert.equal(head.status, 200)
    assert.equal(Number(head.headers.get('content-length')), fs.statSync(file).size)
    const payload = await fetch(url)
    assert.equal(payload.headers.get('content-disposition'), 'attachment; filename="' + type + '"')
    assert.ok(Buffer.from(await payload.arrayBuffer()).equals(fs.readFileSync(file)))
  }
})

import { bindingTags, linksFor } from '../plugin/links.js'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
test('only engine-bound fingerprints are exposed, with strict owner isolation', (t) => {
  const root = fs.mkdtempSync(join(tmpdir(), 'tide-links-'))
  t.after(() => fs.rmSync(root, { recursive: true, force: true }))
  const record = {
    schema: 'dsh.federated.state.v1',
    dshSessionId: 'owner',
    bindings: {
      codex: { nativeSessionId: 'opaque', transcriptPath: '/private/path' },
      antigravity: { nativeSessionId: 'opaque' },
      junk: { nativeSessionId: 'ignored' },
    },
  }
  const tags = bindingTags(record, 'owner')
  assert.equal(tags.length, 2)
  assert.notEqual(tags[0], tags[1])
  assert.ok(tags.every((e) => /^[0-9a-f]{64}$/.test(e)))
  assert.equal(bindingTags(record, 'other'), null)
  assert.equal(linksFor(root, '..'), null)
  assert.deepEqual(linksFor(root, 'new'), [])
  fs.mkdirSync(join(root, 'owner'))
  fs.writeFileSync(join(root, 'owner', 'state.v1.json'), JSON.stringify(record))
  assert.deepEqual(linksFor(root, 'owner'), tags)
  fs.symlinkSync(join(root, 'owner'), join(root, 'outside'))
  assert.equal(linksFor(root, 'outside'), null)
})

import {
  catalogRows,
  nativePreferences,
  desktopSelection,
  quotaWindows,
  summaries,
  pageOf,
  pageInput,
  detectedAgents,
  visibleFavorites,
} from '../plugin/mobile.js'

test('only grant or revoke exactly the three Tide read endpoints after a user action', async () => {
  const env = client()
  env.connect()
  assert.equal((await env.api.inspect()).access, 'available')
  assert.equal(env.current(), undefined)
  await env.api.access(true, 'available')
  assert.equal((await env.api.inspect()).access, 'granted')
  assert.match(await env.api.access(false, 'granted'), /无法加载会话列表/)
  assert.equal((await env.api.inspect()).access, 'available')
  const unexpected = client({ extra: true })
  unexpected.connect()
  await assert.rejects(unexpected.api.access(true, 'available'))
  assert.equal(unexpected.current(), undefined)
})

const basic = { query: '', engine: '', workspace: '', tab: 'all', fresh: true, extra: false }
const scope = {
  allowed: () => true,
  archive: new Set(),
  unread: new Set(),
  providers: ['codex'],
  spaces: [],
}
function fixture(i) {
  return {
    sessionId: 's' + String(i).padStart(5, '0'),
    updatedAt: 1786000000000 - Math.floor(i / 4),
    running: i % 2 === 0,
    cwd: '/private/folder/garden',
    projections: {
      kind: 'cached',
      asOfSeq: i,
      values: {
        title: '文章 ' + i,
        privateValue: 'hidden',
        federatedHarness: { selected: { harness: i % 2 ? 'dsh' : 'codex' }, answers: ['secret'] },
      },
    },
  }
}
test('10k summaries limit responses to 30, search beyond the Remote cap and page stable ties', () => {
  const index = summaries(Array.from({ length: 10000 }, (_, i) => fixture(9999 - i)))
  const opts = {
    ...scope,
    archive: new Set(['s00013']),
    allowed: (id) => id !== 's00012',
    unread: new Set(['s09876', 's00001', 's00012']),
  }
  const one = pageOf(index, basic, opts)
  assert.equal(one.unreadCount, 2)
  assert.equal(one.items.length, 30)
  assert.equal(one.items.at(-1).sessionId, 's00031')
  assert.equal(one.items[0].sessionId, 's00000')
  assert.doesNotMatch(JSON.stringify(one), /secret|private|answers|hidden/)
  const two = pageOf([summaries([fixture(-4)])[0], ...index], { ...basic, cursor: one.next }, opts)
  assert.equal(two.items[0].sessionId, 's00032')
  const deep = pageOf(index, { ...basic, engine: 'codex', query: '文章 9876', tab: 'unread' }, opts)
  assert.equal(deep.next, null)
  assert.equal(deep.unreadCount, 1)
  assert.deepEqual(
    deep.items.map((x) => x.sessionId),
    ['s09876'],
  )
  const focused = pageOf(
    index,
    { ...basic, workspace: 'w', query: '博客' },
    {
      ...opts,
      spaces: [{ id: 'w', title: '博客', sessionIds: ['s04900'] }],
    },
  )
  assert.deepEqual(
    focused.items.map((x) => x.sessionId),
    ['s04900'],
  )
  assert.throws(() => pageInput({ ...basic, cursor: { at: 'invalid' } }))
})
test('a visible owner beyond page 1 folds only linked copies', () => {
  const entries = Array.from({ length: 80 }, (_, i) => fixture(i))
  entries[79].projections.values.tideLinks = bindingTags(
    {
      schema: 'dsh.federated.state.v1',
      dshSessionId: 's00079',
      bindings: { codex: { nativeSessionId: 'linked' } },
    },
    's00079',
  )
  entries[0].sessionId = 'codex:linked'
  entries[1].sessionId = 'codex:independent'
  const index = summaries(entries)
  const visible = (options, access = scope) =>
    pageOf(index, options, access)
      .items.filter((x) => x.origin === 'codex')
      .map((x) => x.sessionId)
  assert.deepEqual(visible(basic), ['codex:independent'])
  assert.deepEqual(visible({ ...basic, extra: true }), ['codex:independent', 'codex:linked'])
  assert.deepEqual(visible(basic, { ...scope, allowed: (id) => id !== 's00079' }), [
    'codex:independent',
    'codex:linked',
  ])
})
test('reasoning choices respect disabled variants and reject non-token fields', () => {
  const row = { id: 'main', name: 'Main', reasoningEfforts: [
    { id: 'low', name: 'Low', description: 'private' },
    { id: 'medium' }, { id: 'low', name: 'duplicate' },
    { id: 'high' }, { id: '@native' }, { id: 'low plan' }, {id: 'a\nb'}
  ], defaultReasoningEffort: 'medium',
  reasoningModelAliases: [{ id: 'm-high', effort: 'high' }] }
  const [value] = catalogRows([row], { 'm-high': false })
  assert.deepEqual(value, {id:'main', name:'Main', reasoningEfforts:[
    { id:'low', name:'Low' }, { id:'medium', name:'medium' }
  ], defaultReasoningEffort:'medium'})
  assert.equal(catalogRows([{...row, defaultReasoningEffort:'bogus'}])[0].defaultReasoningEffort, undefined)
})
test('Tide reveals only supported saved levels for requested desktop models', () => {
  const prefs = {
    modelEfforts: {'codex/one':'max','codex/two':'invalid','codex/three':'low',
      'dsh/vega/model':'off','dsh/model':'high','dsh/never/shown':'secret','dsh/p/bad':'a b'},
    modelAvailability:{dsh:{hidden:false}},
    private:'not-returned'
  }
  const rows = ['one','two'].map(id=>({id, reasoningEfforts:[{id:'low'},{id:'max'}]}))
  const result=catalogRows(rows,undefined,'codex',prefs)
  assert.equal(result[0].rememberedEffort,'max')
  assert.equal(Object.hasOwn(result[1],'rememberedEffort'),false)
  assert.doesNotMatch(JSON.stringify(result),/secret|not-returned|never|three|invalid/)
  const request={engine:'dsh',refresh:false,native:[
    {id:'model',provider:'vega'}, {id:'model',provider:'other'},
    {id:'hidden',provider:'p'}, {id:'bad',provider:'p'}]}
  assert.deepEqual(nativePreferences(prefs,request),{efforts:['off','high',null,null]})
  assert.throws(()=>nativePreferences(prefs,{...request,native:new Array(257).fill(request.native[0])}))
  assert.throws(()=>nativePreferences(prefs,{...request,native:[{id:'bad',provider:''}]}))
})
test('desktop preview is opt-in to remembered selection, provider aware and minimal', () => {
  const lastSelection={harness:'codex',mode:'plan',model:'main',effort:'max',other:'hidden'}
  assert.deepEqual(desktopSelection({lastSelection},['codex']),{engine:'codex',id:'main',effort:'max'})
  assert.equal(desktopSelection({lastSelection, rememberSelection:false},['codex']),undefined)
  assert.equal(desktopSelection({lastSelection},['antigravity']),undefined)
  assert.equal(desktopSelection({lastSelection,modelAvailability:{codex:{main:false}}},['codex']),undefined)
  assert.deepEqual(desktopSelection({lastSelection:{harness:'dsh'}},[],()=>({provider:'p',model:'main',reasoningEffort:'off',key:'secret'})), {engine:'dsh',id:'main',provider:'p',effort:'off'})
})
test('catalog only returns IDs and names and excludes reserved syntax', () => {
  assert.deepEqual(
    catalogRows([
      { id: 'vendor/model', name: 'Fast', key: 'never' },
      'vendor/model',
      '@native',
      'default',
      'plan',
      'foo\nbar',
      '',
    ]),
    [{ id: 'vendor/model', name: 'Fast' }],
  )
})

test('the mobile panel uses the Tide mark and the plugin list gets the same whale without a tile', () => {
  const read = (file) => fs.readFileSync(new URL('../' + file, import.meta.url), 'utf8')
  const client = read('plugin/client.js')
  const logo = read('docs/branding/tide.svg')
  const glyph = read('plugin/icon.svg')
  const inline = client.match(/tide:\s*['"]data:image\/svg\+xml;base64,([\w+/=]+)/)
  assert.ok(inline)
  assert.equal(Buffer.from(inline[1], 'base64').toString(), logo)
  const outlines = (svg) => [...svg.matchAll(/<path [^>]* d="([^"]+)"/g)].map((match) => match[1])
  assert.equal(outlines(logo).length, 11)
  assert.deepEqual(outlines(glyph), outlines(logo))
  assert.ok(logo.includes('fill="#d2f3f1"'))
  assert.ok(!glyph.includes('#d2f3f1'))
  for (const svg of [logo, glyph]) {
    assert.match(svg, /<title>潮信 · 摇尾<\/title>/)
    assert.equal(svg.match(/stroke-linecap="round"/g)?.length, 2)
    for (const color of ['#3188fb', '#134dc7', '#062448', '#79e5d7']) assert.ok(svg.includes(color))
    const id = svg.match(/<clipPath id="([^"]+)">/)?.[1]
    assert.ok(id && svg.includes('clip-path="url(#' + id + ')"'))
  }
  assert.match(glyph, /viewBox="0 0 36 36"/)
  assert.doesNotMatch(
    glyph.replace(/<defs>.*<\/defs>/s, ''),
    /<(?:rect|image|script|text|foreignObject)\b/i,
  )
})

test('only detected, enabled and registered adapters can be selected', async () => {
  const runtime = { provider: (id) => (id === 'cursor' ? null : {}) }
  const host = {
    listLocalHarnesses: async () => ['claude', 'codex', 'antigravity', 'cursor', 'foreign'],
    isHarnessAvailable: (id) => id !== 'claude',
  }
  const get = (name) => ({ federatedHarness: runtime, togetherHost: host })[name]
  assert.deepEqual(await detectedAgents({ get }), ['codex', 'antigravity'])
  assert.deepEqual(
    await detectedAgents({ get: (name) => (name === 'federatedHarness' ? runtime : null) }),
    [],
  )
  assert.equal(await detectedAgents({ get: () => null }), null)
})
test('favorites preserve provider boundaries, no settings leak', () => {
  const settings = {
    key: 'hidden',
    favoriteModels: [
      { harness: 'dsh', id: 'one', provider: 'A', token: 'secret' },
      { harness: 'dsh', id: 'one', provider: 'B' },
      { harness: 'codex', id: 'unavailable' },
      { harness: 'codex', id: 'ok', name: 'Good', account: 'secret' },
      { harness: 'codex', id: 'ok' },
      { harness: 'claude', id: 'not-detected' },
    ],
    modelAvailability: { codex: { unavailable: false } },
  }
  assert.deepEqual(visibleFavorites(settings, ['codex']), [
    { engine: 'dsh', id: 'one', provider: 'A', name: 'one' },
    { engine: 'dsh', id: 'one', provider: 'B', name: 'one' },
    { engine: 'codex', id: 'ok', name: 'Good' },
  ])
})
test('quota default pools are bounded, sanitized and ignore expired windows', () => {
  const quota = {status:'ready', credits:{balance:8}, windows:[
    {usedPercent:32, minutes:300, resetsAt:200, account:'secret'},
    {usedPercent:97, label:'secret', minutes:10080},
    {usedPercent:13, resetsAt:50},
    {usedPercent:0, unlimited:true},
    {usedPercent:null},
  ]}
  assert.deepEqual(quotaWindows(quota,'codex',100), [
    {remaining:68, minutes:300, resetsAt:200},
    {remaining:3, secondary:true, minutes:10080},
  ])
  assert.deepEqual(quotaWindows({status:'not-loaded'},'codex'), [])
  assert.equal(quotaWindows({status:'ready',windows:Array(50).fill({usedPercent:75})},'codex').length,12)
})

test('remote pins outside page one respect session access and do not alter pagination', () => {
  const rows = summaries(Array.from({ length: 105 }, (_, i) => fixture(i)))
  const pins = ['s00001', 's00099', 's00100', 's00098', 's00090', 's00088', 's00070', 's00080', 's00081']
  const context = { ...scope, pins, allowed: (id) => id !== 's00099', archive: new Set(['s00100']) }
  const result = pageOf(rows, basic, context)
  assert.equal(result.items.length, 30)
  const ids = (page) => page.suggestions.map((x) => typeof x === 'string' ? x : x.sessionId)
  for (const tab of ['unread','running']) {
    const filtered = pageOf(rows, {...basic,tab},context)
    assert.deepEqual(ids(filtered), ids(result))
    assert.equal(filtered.suggestions.length, 16)
    assert.ok(filtered.suggestions.every((ref) => typeof ref !== 'string' || filtered.items.some((i) => ref === i.sessionId)))
    assert.doesNotMatch(JSON.stringify(filtered.suggestions), /privateValue|secret|s00099|s00100/)
  }
  assert.deepEqual(
    result.suggestions.slice(12).map((x) => x.sessionId),
    ['s00098', 's00090', 's00088', 's00070'],
  )
  assert.equal(pageOf(rows, { ...basic, cursor: result.next }, context).suggestions, undefined)
  assert.deepEqual(pageOf(rows, { ...basic, query: '文章 9' }, context).suggestions, [])
  assert.deepEqual(
    pageOf(rows, { ...basic, engine: 'dsh' }, context).suggestions.slice(12).map((x) => x.sessionId),
    ['s00081'],
  )
})

import { attachmentInput, attachmentReader } from '../plugin/attachments.js'

test('existing grants are extended explicitly and can be revoked without expanding', async () => {
  for (const enabled of [true, false]) {
    const env = client({previous:true})
    env.connect()
    const before = await env.api.inspect()
    assert.equal(before.access, 'extend')
    assert.equal(env.current(), undefined)
    await env.api.access(enabled,before.access)
    assert.equal((await env.api.inspect()).access,enabled?'granted':'available')
  }
  const stale = client({previous:true})
  stale.connect()
  const before = await stale.api.inspect()
  stale.clear()
  await assert.rejects(stale.api.access(true,before.access))
  assert.equal(stale.current(), undefined)
  stale.manual.push('tideMobile/attachment')
  assert.equal((await stale.api.inspect()).access,'manual')
  await assert.rejects(stale.api.access(true,'available'))
  assert.equal(stale.current(), undefined)
})

function uploaded(t, body, { corrupt = false, method = 'page' } = {}) {
  const request = {sessionId:'example',seq:18,index:0,attachmentId:'fixture',offset:0}
  const reader = attachmentReader()
  t.after(reader.dispose)
  let opened=0,allowed=true,closed=0
  const ref = {attachmentId:'fixture',name:'照片.jpg',bytes:body.length}
  const ctx={
    remoteAccess:{allows:({kind,id})=>allowed && id==='example' && kind==='session'},
    sessionController:{[method]: async request=>{
      assert.deepEqual(request.address, {kind:'session',sessionId:'example'})
      assert.equal(request.maxMessages,1)
      return {records:[{type:'event',event:{type:'user/message',seq:18,data:{source:{kind:'user'},content:[
        {type:'text',text:'data'}, {type:'file',attachment:ref},
      ]}}}]}
    }},
    get(name) {
      assert.equal(name,'attachments')
      return {async *readFileStream(actual){
        assert.equal(actual,ref)
        opened++
        try {
          for(let i=0;i<body.length;i+=37001) yield body.subarray(i,i+37001)
          if(corrupt) throw Object.assign(new Error('integrity failure'), {code:'ATTACHMENT_CORRUPT'})
        } finally {closed++}
      }}
    },
  }
  return {
    read: args=>reader.read(ctx,{...request,...args}),
    revoke:()=>{allowed=false},
    opened:()=>opened, closed:()=>closed,
  }
}

test('DSH 0.4 resolves the attachment from sessionController.events at the requested cut', async t => {
  const source = uploaded(t, Buffer.from('demo'), { method: 'events' })
  const result = await source.read({})
  assert.equal(result.eof, true)
  assert.equal(Buffer.from(result.data, 'base64').toString(), 'demo')
  assert.equal(source.opened(), 1)
})

test('attachment is bound to an allowed user event, never an arbitrary file path',async t=>{
  const f=uploaded(t, Buffer.from('secret'))
  assert.deepEqual(await f.read({sessionId:'other'}), {error:'denied'})
  for(const change of [{seq:19},{attachmentId:'other'},{index:1}]) {
    assert.deepEqual(await f.read(change),{error:'missing'})
  }
  await assert.rejects(f.read({path:'/not-allowed'}))
  assert.throws(()=>attachmentInput({}))
  assert.equal(f.opened(),0)
})

test('attachment streams are bounded, checked to EOF and close on revocation or cancellation',async t=>{
  for(const size of [0, 256*1024, 790009]) {
    const original=Buffer.alloc(size, 133)
    const f=uploaded(t,original)
    const pieces=[]
    let token,offset=0
    for(let i=0;i<10;i++) {
      const row=await f.read({token,offset})
      assert.equal(row.offset,offset)
      const piece=Buffer.from(row.data,'base64')
      assert.ok(piece.length<=256*1024)
      pieces.push(piece)
      offset+=piece.length
      if(row.eof)break
      token=row.token
      assert.ok(token)
    }
    assert.deepEqual(Buffer.concat(pieces),original)
    assert.equal(f.opened(),1)
    assert.equal(f.closed(),1)
  }
  for(const cancel of [false,true]) {
    const f=uploaded(t, Buffer.alloc(520000))
    const {token}=await f.read()
    assert.deepEqual(await f.read({token,offset:17}),{error:'expired'})
    if(!cancel) f.revoke()
    const next=await f.read({token,cancel,offset:262144})
    assert.deepEqual(next,cancel?{canceled:true}:{error:'denied'})
    await new Promise(resolve=>setImmediate(resolve))
    assert.equal(f.closed(),1)
  }
  const bad=uploaded(t, Buffer.alloc(88), {corrupt:true})
  assert.deepEqual(await bad.read(),{error:'changed'})
})

test('0.4 workspace names fall back to the main directory without losing session membership', async () => {
  const { mobileWorkspaces } = await import('../plugin/mobile.js')
  const old = { id: 'old', sessionIds: ['a'], path: '/legacy' }
  const spaces = mobileWorkspaces({
    list: () => [old, { id: 'b', defaultEnvironmentId: 'env', sessionIds: ['b1'] },
      { id: 'c', defaultEnvironmentId: 'gone', sessionIds: ['c1'] }],
    environments: { mainDirectory(id) { if (id !== 'env') throw Error('missing'); return '/modern' } },
  })
  assert.equal(spaces[0].path, '/legacy')
  assert.equal(spaces[1].path, '/modern')
  assert.deepEqual(spaces[2].sessionIds, ['c1'])
  assert.equal(spaces[2].path, undefined)
})

test('the installer prompt copies the release URLs and matches both entry points without changing grants', async () => {
  const read = (path) => fs.readFileSync(new URL('../' + path, import.meta.url), 'utf8')
  const manifest = JSON.parse(read('plugin/package.json'))
  const version = manifest.version
  const expected = read('plugin/INSTALL.txt').trim()
  const release = 'https://github.com/idealclover/DSH-Tide/releases/download/v' + version + '/'
  const writes = []
  const host = client({ clipboard: { writeText: async (value) => writes.push(value) } })
  assert.equal(host.api.installPrompt, expected)
  await host.api.copyPrompt()
  assert.deepEqual(writes, [expected])
  assert.equal(host.api.label('复制安装指令', 'Copy install prompt'), '复制安装指令')
  assert.ok(read('README.md').includes('```text\n' + expected + '\n```'))
  assert.ok(manifest.files.includes('INSTALL.txt'))
  assert.ok(expected.includes(release + 'dsh-tide-plugin.zip'))
  assert.ok(expected.includes(release + 'SHA256SUMS.txt'))
  assert.match(expected, /不降级/)
  assert.match(expected, /配对由我完成/)
  assert.match(expected, /install_bundle/)
  assert.match(read('app/pubspec.yaml'), new RegExp('^version: ' + version.replaceAll('.', '[.]') + '[+]\\d+', 'm'))
  assert.equal(JSON.parse(read('tools/android-release.json')).version, version)
  assert.ok(read('plugin/client.js').includes('安装手机客户端 · ' + version))
})

test('unavailable clipboard keeps the full prompt available for manual copy', async () => {
  const { api } = client()
  await assert.rejects(api.copyPrompt())
  assert.equal(api.installPrompt, fs.readFileSync(new URL('../plugin/INSTALL.txt', import.meta.url), 'utf8').trim())
})
