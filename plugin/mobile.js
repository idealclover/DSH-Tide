import { createRequire } from 'node:module'
import { join } from 'node:path'
import { homedir } from 'node:os'
import { constants } from 'node:fs'
import { open } from 'node:fs/promises'
import { createHash } from 'node:crypto'

import { attachmentInput, attachmentReader } from './attachments.js'

const namespace = 'tideMobile'
const names = {
  dsh: 'DeepSeek Harness',
  codex: 'Codex',
  antigravity: 'Antigravity CLI',
  claude: 'Claude Code',
  opencode: 'OpenCode',
  cursor: 'Cursor',
  copilot: 'Copilot',
  grok: 'Grok',
  kimi: 'Kimi',
  zcode: 'ZCode',
}
const external = (id) => typeof id === 'string' && id !== 'dsh' && Object.hasOwn(names, id)
const object = (x) => x !== null && typeof x === 'object' && !Array.isArray(x)
const string = (v, n) => typeof v === 'string' && v.length <= n
const folder = (path) => path?.split(/[\\/]/).filter(Boolean).at(-1) || '默认目录'

export function pageInput(v) {
  if (
    !object(v) ||
    !['all', 'unread', 'running'].includes(v.tab) ||
    !string(v.query, 512) ||
    !string(v.engine, 96) ||
    !string(v.workspace, 512) ||
    typeof v.extra !== 'boolean' ||
    typeof v.fresh !== 'boolean' ||
    (v.cursor !== undefined &&
      (!object(v.cursor) ||
        !Number.isSafeInteger(v.cursor.at) ||
        !string(v.cursor.id, 1024) ||
        !v.cursor.id))
  )
    throw TypeError('Invalid Tide page')
  return v
}

function modelInput(v) {
  if (!object(v) || !external(v.engine) || typeof v.refresh !== 'boolean')
    throw TypeError('Invalid Tide catalog')
  return v
}

export function catalogRows(rows) {
  const found = new Map()
  for (const item of rows ?? []) {
    const id = typeof item === 'string' ? item : item?.id
    if (
      !string(id, 256) ||
      !id ||
      /[\s\x00-\x1f\x7f]/u.test(id) ||
      ['plan', 'default', '@native'].includes(id)
    )
      continue
    const label = item?.name || item?.label || item?.displayName
    if (!found.has(id))
      found.set(id, { id, name: string(label, 256) && label.trim() ? label.trim() : id })
    if (found.size === 512) break
  }
  return [...found.values()]
}

// Registration and a historical session are not evidence that a CLI exists.
// Use Together's own passive discovery. No command or login probe on page load.
export async function detectedAgents(c) {
  const runtime = c.get('federatedHarness')
  if (!runtime) return null
  const host = c.get('togetherHost')
  if (!host?.listLocalHarnesses) return []
  const local = await host.listLocalHarnesses()
  return Object.keys(names).filter(
    (id) =>
      external(id) &&
      local.includes(id) &&
      runtime.provider(id) != null &&
      host.isHarnessAvailable(id, local),
  )
}

// Together's public discovery API doesn't yet export favorites. Limit the
// optional local read to Together's fixed settings file. Never return the
// settings document, command paths, account information or prompt text.
async function preferences(providers) {
  if (!providers) return {}
  let file
  try {
    const root = process.env.DSH_HOME || join(homedir(), '.dsh')
    file = await open(
      join(root, 'federated-harness', 'settings.json'),
      constants.O_RDONLY | (constants.O_NOFOLLOW ?? 0) | (constants.O_NONBLOCK ?? 0),
    )
    const stat = await file.stat()
    if (!stat.isFile() || stat.size > 2 * 1024 * 1024) return {}
    const { favoriteModels, modelAvailability } = JSON.parse(await file.readFile('utf8'))
    return { favoriteModels, modelAvailability }
  } catch {
    return {}
  } finally {
    if (file) await file.close()
  }
}

export function visibleFavorites(prefs, providers) {
  if (!Array.isArray(prefs.favoriteModels)) return []
  const result = [],
    keys = new Set()
  for (const entry of prefs.favoriteModels) {
    const engine = entry?.harness
    if (engine !== 'dsh' && !providers?.includes(engine)) continue
    const model = catalogRows([entry])[0]
    if (!model || prefs.modelAvailability?.[engine]?.[model.id] === false) continue
    const provider =
      engine === 'dsh' && string(entry.provider, 256) && entry.provider ? entry.provider : undefined
    const key = JSON.stringify([engine, provider, model.id])
    if (keys.has(key)) continue
    keys.add(key)
    result.push({ engine, ...model, ...(provider ? { provider } : {}) })
    if (result.length === 96) break
  }
  return result
}

// Retain only a summary. Never cache transcript text, provider config, answers,
// attachments, account information, native bindings or the whole projection.
export function summaries(rows) {
  const seen = new Set(),
    result = []
  for (const row of rows) {
    const id = row.sessionId
    if (
      !string(id, 1024) ||
      !id ||
      seen.has(id) ||
      row.parentSessionId != null ||
      id.startsWith('fedsa-') ||
      row.origin === 'subagent'
    )
      continue
    seen.add(id)
    const values = row.projections?.values ?? {}
    const title = typeof values.title === 'string' ? values.title.trim().slice(0, 1024) : ''
    if (row.blank && !row.running && !title) continue
    const prefix = id.includes(':') ? id.split(':')[0] : row.origin
    const native = ['acp', 'agy'].includes(prefix)
      ? 'antigravity'
      : external(prefix) || ['pi', 'hermes', 'gemini', 'qwen'].includes(prefix)
        ? prefix
        : null
    const selected = values.federatedHarness?.selected?.harness
    const engine = native || (external(selected) ? selected : 'dsh')
    const tags = Array.isArray(values.tideLinks)
      ? values.tideLinks.filter((t) => typeof t === 'string' && /^[a-f0-9]{64}$/.test(t)).slice(0, 12)
      : []
    const tag = native
      ? createHash('sha256')
          .update(JSON.stringify([native, id.slice(id.indexOf(':') + 1)]))
          .digest('hex')
      : null
    result.push({
      engine,
      tag,
      tags,
      item: {
        sessionId: id,
        updatedAt: Number.isSafeInteger(row.updatedAt) ? row.updatedAt : 0,
        running: row.running === true,
        blank: row.blank === true,
        cwd: folder(row.cwd).slice(0, 256),
        ...(native ? { origin: native } : {}),
        engine,
        projections: {
          asOfSeq: row.projections?.asOfSeq ?? -1,
          kind: row.projections?.kind ?? 'cached',
          values: { title, tideLinks: tags },
        },
      },
    })
  }
  return result.sort(
    (a, b) => b.item.updatedAt - a.item.updatedAt || (a.item.sessionId < b.item.sessionId ? -1 : 1),
  )
}

// Keyset pagination is stable when a new session arrives above the cursor.
// Apply visibility and duplicate suppression across the whole index FIRST.
export function pageOf(
  index,
  request,
  { allowed, archive, spaces, unread, providers, pins = [], favorites = [] },
) {
  const labels = new Map()
  for (const w of spaces) {
    for (const id of w.sessionIds) labels.set(id, w)
  }
  const visible = index.filter(({ item: { sessionId: id } }) => !archive.has(id) && allowed(id))
  const tags = new Set()
  if (!request.extra) for (const row of visible) if (!row.tag) for (const tag of row.tags) tags.add(tag)
  const { engine, workspace, tab, cursor } = request
  const query = request.query.trim().toLowerCase()
  // A pin can be years away from page one. Only send up to four visible
  // summaries, independently of (and without advancing) the page cursor.
  const wanted = new Set(!query && !cursor && tab === 'all' ? pins : [])
  const pinRows = new Map()
  const available = new Set(),
    items = []
  let more = false,
    unreadCount = 0
  for (const row of visible) {
    if (tags.has(row.tag)) continue
    const { item } = row,
      id = item.sessionId,
      space = labels.get(id)
    available.add(row.engine)
    if ((workspace && space?.id !== workspace) || (engine && row.engine !== engine)) continue
    const fresh = unread.has(id)
    if (fresh) unreadCount++
    if (wanted.has(id)) pinRows.set(id, item)
    if (more || (tab === 'unread' && !fresh) || (tab === 'running' && !item.running)) continue
    if (cursor && (item.updatedAt > cursor.at || (item.updatedAt === cursor.at && id <= cursor.id)))
      continue
    if (
      query &&
      ![
        item.projections.values.title || '新会话',
        space?.title || folder(space?.path || item.cwd),
        names[row.engine],
        row.engine,
      ]
        .join(' ')
        .toLowerCase()
        .includes(query)
    )
      continue
    if (items.length === 30) more = true
    else items.push(item)
  }
  const last = items.at(-1)
  const pinned = []
  for (const id of wanted) {
    const item = pinRows.get(id)
    if (item && !items.includes(item)) pinned.push(item)
    if (pinned.length === 4) break
  }
  return {
    items,
    engines: [...available],
    providers,
    ...(cursor ? {} : { pinned, favorites }),
    unreadCount,
    next: more ? { at: last.updatedAt, id: last.sessionId } : null,
  }
}

const codec = (key, parse) => ({
  mode: 'strict',
  typeSymbol: 'dsh-tide#' + key,
  create: () => ({ parse }),
})
const methods = { page: pageInput, models: modelInput, attachment: attachmentInput }
const manifest = {
  package: 'dsh-tide',
  face: 'host',
  schemas: [],
  model: {
    services: [
      {
        key: namespace,
        exportName: 'TideCatalog',
        description: 'Read mobile session pages, model names and session attachments',
        tags: [],
        members: Object.keys(methods).map((name) => ({
          kind: 'method',
          name,
          signature: name + '(request: object): Promise<object>',
        })),
        types: [],
      },
    ],
    events: [],
    objects: [],
  },
  invocations: Object.entries(methods).map(([method, parse]) => ({
    id: 'dsh-tide#' + namespace + '/' + method,
    service: namespace,
    namespace,
    method,
    invocation: { kind: 'direct' },
    parameters: [
      { name: 'request', wire: 'request', source: 'json', codec: codec(method + 'Input', parse) },
    ],
    result: codec(method + 'Result', (x) => {
      if (!object(x)) throw TypeError('Invalid Tide result')
      return x
    }),
  })),
}

function protocol() {
  for (const anchor of [
    process.env.DSH_INSTALL_DIR && join(process.env.DSH_INSTALL_DIR, 'package.json'),
    process.argv[1],
    import.meta.url,
  ]) {
    if (!anchor) continue
    try {
      return createRequire(anchor)('@deepseek-ai/dsh-typert-protocol')
    } catch {}
  }
}

export function installMobile(ctx) {
  if (typeof ctx.inject !== 'function') return
  ctx.inject(['typert', 'sessionController', 'workspaceRegistry', 'remoteAccess'], (scope) => {
    const api = protocol()
    if (!api?.TypertRemoteService || !api.principalOf) return
    // Only owner calls can populate or read the short-lived, process-local
    // index. Still apply DSH's session-level checks to each result.
    let cache, pending
    function owner(c) {
      if (api.principalOf(c.invocation) !== undefined) throw Error('Owner required')
    }
    const files = attachmentReader()
    scope.effect(() => () => files.dispose(), 'tide: cancel unfinished attachment downloads')
    class TideCatalog extends api.TypertRemoteService {
      async attachment(request) {
        owner(this.ctx)
        return files.read(this.ctx, request)
      }
      async page(request) {
        const c = this.ctx
        owner(c)
        const signal = AbortSignal.timeout(20000)
        if (!cache || request.fresh || Date.now() - cache.time > 30000) {
          pending ??= Promise.resolve(c.sessionController.list({}, signal))
            .then(({ items }) => {
              cache = { index: summaries(items), time: Date.now() }
            })
            .finally(() => {
              pending = undefined
            })
          await pending
        }
        const unread = new Set()
        const status = c.get('sessionStatus')
        if (status) {
          for await (const frame of status.follow(signal)) {
            for (const row of frame.items)
              if (row.manualUnread || row.completedTurn > row.readTurn) unread.add(row.sessionId)
            break
          }
        }
        const providers = await detectedAgents(c)
        const prefs = request.cursor ? {} : await preferences(providers)
        return pageOf(cache.index, request, {
          allowed: (id) => c.remoteAccess.allows({ kind: 'session', id }),
          archive: new Set(c.workspaceRegistry.archivedSessionIds),
          spaces: c.workspaceRegistry.list(),
          unread,
          providers,
          pins: c.workspaceRegistry.pinnedSessionIds,
          favorites: visibleFavorites(prefs, providers),
        })
      }
      async models(request) {
        const c = this.ctx
        owner(c)
        const service = c.get('federatedHarnessModels')
        const providers = await detectedAgents(c)
        if (!service || !providers?.includes(request.engine)) return { available: false, models: [] }
        const result = await service.models(request.engine, request.refresh ? true : 'if-stale')
        const prefs = await preferences(providers)
        const allowed = prefs.modelAvailability?.[request.engine]
        return {
          available: result.ok === true,
          models: result.ok
            ? catalogRows(result.models).filter((row) => allowed?.[row.id] !== false)
            : [],
        }
      }
    }
    new TideCatalog(scope, namespace)
    scope.effect(() => scope.typert.register(manifest), 'tide: read-only mobile catalog')
  })
}
