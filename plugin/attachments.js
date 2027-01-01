import { randomUUID } from 'node:crypto'

// A file chip identifies one committed user message. The phone never supplies
// an attachment path, byte length or storage reference for the Host to trust.
export function attachmentInput(v) {
  const valid = (v, n) => typeof v === 'string' && v.length > 0 && v.length <= n
  const natural = v => Number.isSafeInteger(v) && v >= 0
  if (!v || typeof v !== 'object' || Array.isArray(v) ||
      !valid(v.sessionId, 1024) || !natural(v.seq) || !natural(v.index) ||
      !valid(v.attachmentId, 256) || !natural(v.offset) ||
      (v.token !== undefined && !valid(v.token, 64)) ||
      (v.cancel !== undefined && typeof v.cancel !== 'boolean') ||
      (!v.token && (v.offset !== 0 || v.cancel)) ||
      Object.keys(v).some(key => !['sessionId','seq','index','attachmentId','offset','token','cancel'].includes(key))) {
    throw TypeError('Invalid attachment request')
  }
  return v
}

async function reference(ctx, req, signal) {
  // DSH 0.4 renamed the passive history reader. Never retry a denied read.
  const controller = ctx.sessionController
  const events = controller.events ?? controller.page
  const page = await events.call(controller, {
    address: { kind: 'session', sessionId: req.sessionId },
    throughSeq: req.seq,
    maxMessages: 1,
  }, signal)
  const event = page.records.find(r => r.type === 'event' && r.event?.seq === req.seq)?.event
  const parts = event?.type === 'user/message' && event.data?.source?.kind === 'user' && event.data.content
  const ref = Array.isArray(parts) && parts.filter(p => p?.type === 'file')[req.index]?.attachment
  if (!ref || ref.attachmentId !== req.attachmentId ||
      !Number.isSafeInteger(ref.bytes) || ref.bytes < 0) return null
  return ref
}

// Keep the DSH integrity-verifying iterator alive between bounded RPCs. Only
// report EOF after readFileStream finishes, including its final digest check.
export function attachmentReader() {
  const pending = new Map()
  function close(id) {
    const item = pending.get(id)
    if (!item) return
    pending.delete(id)
    clearTimeout(item.timer)
    item.controller.abort()
    if (item.stream?.return) void Promise.resolve(item.stream.return()).catch(() => {})
  }
  const dispose = () => { for (const token of pending.keys()) close(token) }
  const allowed = (ctx, id) => ctx.remoteAccess.allows({ kind: 'session', id })
  async function read(ctx, input) {
    const req = attachmentInput(input)
    const { sessionId, seq, index, attachmentId, offset } = req
    const key = JSON.stringify([sessionId, seq, index, attachmentId])
    const token = req.token ?? randomUUID()
    let item = pending.get(token)
    if (req.token && (!item || item.key !== key)) return { error: 'expired' }
    if (!allowed(ctx, sessionId)) {
      close(token)
      return { error: 'denied' }
    }
    if (req.cancel) {
      close(token)
      return { canceled: true }
    }
    if (!item) {
      if (pending.size >= 8) return { error: 'busy' }
      item = { key, offset: 0, controller: new AbortController() }
      pending.set(token, item)
    }
    if (item.busy || item.offset !== offset) return { error: 'expired' }
    item.busy = true
    clearTimeout(item.timer)
    item.timer = setTimeout(() => close(token), 45000)
    item.timer.unref?.()
    const signal = item.controller.signal
    const fail = error => { close(token); return { error } }
    try {
      if (!item.stream) {
        const ref = await reference(ctx, req, signal)
        if (!ref) return fail('missing')
        const store = ctx.get('attachments', false)
        if (!store?.readFileStream) return fail('unavailable')
        item.total = ref.bytes
        item.stream = store.readFileStream(ref, signal)[Symbol.asyncIterator]()
      }
      const parts = []
      const limit = 256 * 1024
      let count = 0
      let eof = false
      while (count < limit) {
        if (!item.rest?.length) {
          const next = await item.stream.next()
          if (next.done) { eof = true; break }
          item.rest = Buffer.from(next.value)
        }
        const n = Math.min(item.rest.length, limit - count)
        if (!n || item.offset + count + n > item.total) return fail('changed')
        parts.push(item.rest.subarray(0, n))
        item.rest = item.rest.subarray(n)
        count += n
      }
      signal.throwIfAborted()
      if (!allowed(ctx, sessionId)) return fail('denied')
      item.offset += count
      if (eof && item.offset !== item.total) return fail('changed')
      const data = Buffer.concat(parts,count).toString('base64')
      if (eof) close(token)
      return { data, total: item.total, offset, eof, ...(eof ? {} : {token}) }
    } catch (e) {
      return fail(e?.code === 'ATTACHMENT_CORRUPT' ? 'changed' : 'missing')
    } finally {
      item.busy = false
    }
  }
  return { read, dispose }
}
