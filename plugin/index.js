import { createReadStream } from 'node:fs'
import { installMobile } from './mobile.js'
import { installLinks } from './links.js'
import { stat } from 'node:fs/promises'
import { pipeline } from 'node:stream/promises'

export const name = 'dsh-tide'
export const inject = ['webServer']

// DSH performs its normal authenticated admission. No new listener or generic file route.
export function apply(ctx) {
  installLinks(ctx)
  installMobile(ctx)
  for (const [id, file, type] of [
    ['android', 'DSH-Tide-arm64.apk', 'application/vnd.android.package-archive'],
    ['source', 'DSH-Tide-source.zip', 'application/zip'],
  ]) {
    const url = new URL('./downloads/' + file, import.meta.url)
    ctx.effect(
      () =>
        ctx.webServer.register({
          kind: 'exact',
          path: '/tide/download/' + id,
          async handler(req, res) {
            if (!['GET', 'HEAD'].includes(req.method)) {
              res.writeHead(405, { Allow: 'GET, HEAD' })
              res.end()
              return
            }
            try {
              const info = await stat(url)
              if (!info.isFile()) throw Error('missing')
              res.writeHead(200, {
                'Content-Type': type,
                'Content-Length': info.size,
                'Content-Disposition': 'attachment; filename="' + file + '"',
                'X-Content-Type-Options': 'nosniff',
                'Cache-Control': 'private, no-store',
              })
              if (req.method === 'HEAD') {
                res.end()
                return
              }
              await pipeline(createReadStream(url), res)
            } catch {
              if (res.headersSent) {
                res.destroy()
                return
              }
              res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' })
              res.end('当前为源码版。请使用已打包的潮信插件，或按 README 构建。')
            }
          },
        }),
      'tide: ' + id,
    )
  }
}
