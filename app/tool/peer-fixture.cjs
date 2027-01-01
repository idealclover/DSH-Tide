// Test harness only. Resolve Together's host-provided peer imports from
// the same ASAR CLI as this disposable instance. Do not change installed files.
const { registerHooks } = require('node:module')
const { pathToFileURL } = require('node:url')
const { realpathSync } = require('node:fs')
// Module parent URLs resolve macOS /var and linked packages to their real paths.
const root = process.env.TIDE_TEST_TOGETHER && pathToFileURL(realpathSync(process.env.TIDE_TEST_TOGETHER) + '/').href
registerHooks({
  resolve(specifier, context, next) {
    if (specifier === 'dsh-tide' && process.env.TIDE_MOBILE_ENTRY) {
      return {shortCircuit:true,url:pathToFileURL(process.env.TIDE_MOBILE_ENTRY).href}
    }
    if (root && context.parentURL?.startsWith(root) && specifier.startsWith('@deepseek-ai/')) {
      return next(specifier, { ...context, parentURL: pathToFileURL(process.argv[1]).href })
    }
    return next(specifier, context)
  },
})
