window.__ModuleLoader__.load({
  id: 'dsh-tide',
  factory(require) {
    const React = require('react'),
      h = React.createElement
    const REMOTE = 'ds-harness-remote',
      TOGETHER = 'dsh-harness-together'
    const installPrompt = `请在当前电脑的 DSH 中安装或升级「潮信」dsh-tide 1.0.0。
先用 plugin_manager 的 list_bundles 检查现状。已有同版就跳过安装，未启用的通过 set_bundle 启用。保留已有配置，不降级，不覆盖自定义版本。
需要安装时，下载以下两份文件，按文件名核对 ZIP 的 SHA-256，校验失败就停止。
https://github.com/idealclover/DSH-Tide/releases/download/v1.0.0/dsh-tide-plugin.zip
https://github.com/idealclover/DSH-Tide/releases/download/v1.0.0/SHA256SUMS.txt
将插件安全解压到持久目录，确认 dsh-tide/package.json 的名称和版本。以解压后 dsh-tide 目录的绝对路径为 target，调用 install_bundle 安装并启用。
检查并启用 DSH Remote（ds-harness-remote），缺少时通过插件管理器安装。仅在我需要切换外部助手时安装或启用 DSH Together（dsh-harness-together）。
复查并报告各插件版本、启用状态和是否需重启。没有管理工具就给我手动安装路径，不直接修改 DSH 配置。手机读取授权和扫码配对由我完成，不索取任何密码或配对码。`
    const marks = {
      tide: 'data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHdpZHRoPSI1MTIiIGhlaWdodD0iNTEyIiB2aWV3Qm94PSIwIDAgMTAwIDEwMCI+Cjx0aXRsZT7mva7kv6Egwrcg5pGH5bC+PC90aXRsZT4KPGRlZnM+PGNsaXBQYXRoIGlkPSJ0aWRlLWczLWFwcCI+PHJlY3Qgd2lkdGg9IjEwMCIgaGVpZ2h0PSIxMDAiIHJ4PSIyNCIvPjwvY2xpcFBhdGg+PC9kZWZzPgo8ZyBjbGlwLXBhdGg9InVybCgjdGlkZS1nMy1hcHApIj4KICA8cmVjdCB3aWR0aD0iMTAwIiBoZWlnaHQ9IjEwMCIgZmlsbD0iI2QyZjNmMSIvPgogIDxwYXRoIGZpbGw9IiMxMzRkYzciIGQ9Ik02OSA2OUM3OCA0NCA4NCAzNSA5OSAzNEM5OSA1MCA4OCA2MiA2OSA2OVoiLz4KICA8cGF0aCBmaWxsPSIjMTM0ZGM3IiBkPSJNODIgNTRDNjkgNDggNjEgMzQgNjUgMTlDNzkgMjEgODUgMzQgODQgNDNDODggMzIgMTAwIDI4IDEwOSAyOUMxMDggNDUgMTAwIDUzIDgyIDU0WiIvPgogIDxwYXRoIGZpbGw9IiMzMTg4ZmIiIGQ9Ik0tNiA2NUMtMiA0NCAxNSAyNCAzOSAyNEM2OCAyNCA4Mi42NSA1NC40IDgyLjY1IDc5TDgzIDk2TDAgMTA1WiIvPgogIDxwYXRoIGZpbGw9IiMyMDdjZWYiIGQ9Ik0zNCAyMEMzMS4zIDE0LjYgMjguNiA4LjMgMjIuMyA3Ljc2QzE3LjI2IDcuMzEgMTUuNzMgMTQuMjQgMTkuODcgMTcuMjFDMjIuMzkgMTkuMSAyOC44NyAxOC4yOSAzNCAyMFoiLz4KICA8cGF0aCBmaWxsPSIjMjA3Y2VmIiBkPSJNMzYuNyAyMEMzNy41MSAxNC44NyAzOS4zNTUgMTAuMSA0My44MSAxMC4xQzQ4LjEzIDEwLjEgNDguNjcgMTUuNTA5IDQ1LjI1IDE3LjMwOUM0My40MDUgMTguMzggMzkuNzYgMTguODMgMzYuNyAyMFoiLz4KICA8cGF0aCBmaWxsPSJub25lIiBzdHJva2U9IiM3N2I5ZmYiIHN0cm9rZS13aWR0aD0iMy40IiBzdHJva2UtbGluZWNhcD0icm91bmQiIHN0cm9rZS1saW5lam9pbj0icm91bmQiIGQ9Ik0xMyA0NUMxNSA0Mi4zIDE4LjggMzkuMiAyMyAzNyIvPgogIDxwYXRoIGZpbGw9IiMwNjI0NDgiIGQ9Ik0yMy41IDU2LjVMMjMuNSA1OC4yNUMyMy41IDU5Ljc2ODc4MyAyMi4yNjg3ODMgNjEgMjAuNzUgNjFMMjAuNzUgNjFDMTkuMjMxMjE3IDYxIDE4IDU5Ljc2ODc4MyAxOCA1OC4yNUwxOCA1NC43NUMxOCA1My4yMzEyMTcgMTkuMjMxMjE3IDUyIDIwLjc1IDUyTDIwLjc1IDUyQzIyLjI2ODc4MyA1MiAyMy41IDUzLjIzMTIxNyAyMy41IDU0Ljc1WiIvPgogIDxwYXRoIGZpbGw9IiMwNjI0NDgiIGQ9Ik01OC41IDU2LjVMNTguNSA1OC4yNUM1OC41IDU5Ljc2ODc4MyA1Ny4yNjg3ODMgNjEgNTUuNzUgNjFMNTUuNzUgNjFDNTQuMjMxMjE3IDYxIDUzIDU5Ljc2ODc4MyA1MyA1OC4yNUw1MyA1NC43NUM1MyA1My4yMzEyMTcgNTQuMjMxMjE3IDUyIDU1Ljc1IDUyTDU1Ljc1IDUyQzU3LjI2ODc4MyA1MiA1OC41IDUzLjIzMTIxNyA1OC41IDU0Ljc1WiIvPgogIDxwYXRoIGZpbGw9Im5vbmUiIHN0cm9rZT0iIzA2MjQ0OCIgc3Ryb2tlLXdpZHRoPSIyLjg1IiBzdHJva2UtbGluZWNhcD0icm91bmQiIHN0cm9rZS1saW5lam9pbj0icm91bmQiIGQ9Ik0zMi42IDU5QzM0LjQgNjMuNyA0MS43IDYzLjcgNDMuNyA1OSIvPgogIDxwYXRoIGZpbGw9IiNmZGZmZmMiIGQ9Ik0tMiA3NEMyNCA2OCA0MyA4OS43NSA3MyA3NC44NUM4NyA2OCA5OCA2OCAxMTAgNzFMMTEwIDEwNUwtNCAxMDVaIi8+CiAgPHBhdGggZmlsbD0iIzc5ZTVkNyIgZD0iTS0zIDc5QzIzIDczIDQ0IDk2LjUgNzQgODBDODcgNzMgOTggNzMgMTEwIDc3TDExMCAxMDVMLTQgMTA1WiIvPgo8L2c+Cjwvc3ZnPgo=',
      codex:
        'data:image/png;base64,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',
      antigravity:
        'data:image/png;base64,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',
      dsh: 'data:image/png;base64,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',
    }
    const logo = (id, width = 26) =>
      h('img', { src: marks[id], width, height: width, alt: '', style: { display: 'block' } })
    const token = (key) => 'var(--dsw-alias-' + key + ')'
    const dim = {
      color: token('label-secondary'),
      fontSize: 13,
      lineHeight: 1.65,
      overflowWrap: 'anywhere',
    }
    const line = { borderTop: '1px solid ' + token('border-l2'), paddingBlock: 17 }
    const flow = { display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 10 }
    const btn = {
      display: 'inline-flex',
      alignItems: 'center',
      justifyContent: 'center',
      minHeight: 34,
      cursor: 'pointer',
      border: '1px solid ' + token('border-l2'),
      color: 'inherit',
      background: 'transparent',
      borderRadius: 9,
      padding: '5px 12px',
      lineHeight: 1.45,
      fontSize: 13,
      fontWeight: 500,
      textDecoration: 'none',
    }
    const plain = (...items) => h('div', { style: dim }, ...items)
    function unpack(result) {
      if (result?.ok !== true) throw Error(result?.error?.code || '服务未响应')
      return result.value
    }
    const endpoints = ['tideMobile/attachment', 'tideMobile/models', 'tideMobile/page']
    function mobileAccess(settings) {
      const live = settings.remoteRpcPlugins?.find((p) => p.packageName === 'dsh-tide')
      if (JSON.stringify(live?.endpoints) !== JSON.stringify(endpoints)) return 'missing'
      const config = settings.config
      if (endpoints.some((id) => config?.remoteRpcAllowlist?.includes(id))) return 'manual'
      const granted = config?.remoteRpcPluginGrants?.find((p) => p.packageName === 'dsh-tide')
      if (
        granted?.endpoints?.length === endpoints.length &&
        endpoints.every((id) => granted.endpoints.includes(id))
      ) {
        return settings.writable ? 'granted' : 'readonly'
      }
      if (granted?.endpoints?.length === 2 &&
          endpoints.slice(1).every((id) => granted.endpoints.includes(id)))
        return settings.writable ? 'extend' : 'manual'
      return settings.writable && !granted ? 'available' : 'manual'
    }
    function panel(ctx) {
      function currentManager() {
        const value = ctx.get('remote.pluginManager')
        if (!value) throw Error('请用具备插件管理权限的 DSH 主窗口打开。')
        return value
      }
      const remote = async (op, args = {}) =>
        unpack(await ctx.connection.rpc.call('/ds-harness-remote', op, args))
      const api = {
        installPrompt,
        label(zh, en) {
          return ctx.get('locale', false)?.resolveText?.({ zh, en }) || zh
        },
        async copyPrompt() {
          await navigator.clipboard.writeText(installPrompt)
        },
        async inspect() {
          const manager = currentManager()
          const rows = unpack(await manager.listBundles({}))
          const item = (name) => rows.find((b) => b.name === name && b.availability !== 'missing')
          const bridge = item(REMOTE),
            together = item(TOGETHER)
          const state = { bridge, together, connected: false, agents: [] }
          if (bridge?.enabled) {
            try {
              const status = await remote('status')
              state.connected = status.host?.online === true
              state.authorized = status.host?.authorized === true
              state.count = status.host?.connectedClients?.length ?? 0
              state.machine = status.deviceName
            } catch {
              state.unreachable = true
            }
            try {
              state.access = mobileAccess(await remote('settings.get'))
            } catch {
              state.access = 'missing'
            }
          }
          if (together?.enabled) {
            const catalog = ctx.get('remote.federatedHarnessModels')
            if (catalog?.runtimeStatus) {
              state.agents = await Promise.all(
                [
                  ['codex', 'Codex'],
                  ['antigravity', 'Antigravity CLI'],
                ].map(async ([id, label]) => {
                  try {
                    const status = unpack(await catalog.runtimeStatus(id, false))
                    return (
                      label +
                      ' · ' +
                      (status.registered
                        ? status.runtime?.status === 'unavailable'
                          ? '未找到程序'
                          : '已注册'
                        : status.profileEnabled
                          ? '待配置'
                          : '未启用')
                    )
                  } catch {
                    return label + ' · 状态未知'
                  }
                }),
              )
            }
          }
          return state
        },
        async access(enabled, expected) {
          const current = mobileAccess(await remote('settings.get'))
          if (current !== expected || (current !== (enabled ? 'available' : 'granted') && current !== 'extend'))
            throw Error('接口或授权已变化，请重新检查。')
          await remote('settings.remoteRpcPlugin.set', { packageName: 'dsh-tide', enabled, endpoints })
          const next = mobileAccess(await remote('settings.get'))
          if (next !== (enabled ? 'granted' : 'available'))
            throw Error('尚未确认权限，请在 Remote 设置中核对。')
          return enabled ? '已授权。请在手机上下拉刷新。' : '已撤销潮信授权。手机刷新后将无法加载会话列表。'
        },
        open(name) {
          const nav = ctx.get('pluginNavigation')
          if (nav?.openBundle) nav.openBundle(name)
          else throw Error('请从插件列表打开 ' + name)
        },
        async prepare(name) {
          if (![REMOTE, TOGETHER].includes(name)) throw Error('无法识别的插件')
          const info = unpack(await currentManager().inspect(name, {}, AbortSignal.timeout(20000)))
          if (
            info.status !== 'accepted' ||
            info.kind !== 'registry' ||
            info.name !== name ||
            !info.bundle ||
            !/^\d+\.\d+\.\d+(?:[-+][a-zA-Z0-9.+-]+)?$/.test(info.version)
          )
            throw Error('无法核实软件包。请在「添加插件」中检查 ' + name)
          return { name, version: info.version, registry: info.registry }
        },
        async install(plan) {
          const change = unpack(
            await currentManager().installBundle(plan.name + '@' + plan.version, {
              enabled: true,
              saveExact: true,
              requestId: crypto.randomUUID(),
              ...(plan.registry ? { registry: plan.registry } : {}),
              expected: { name: plan.name, version: plan.version },
            }),
          )
          if (change.application === 'restart-required') return '已安装，请重启 DSH 后重新检查。'
          if (change.application !== 'applied') throw Error('安装没有生效，请在插件管理中查看详情。')
          return '已安装并启用。'
        },
      }
      return api
    }
    function AgentInstall({ api }) {
      const [result, setResult] = React.useState('')
      const [show, setShow] = React.useState(false)
      const field = React.useRef(null)
      const label = api.label
      React.useEffect(() => {
        if (result === 'manual' && show) {
          field.current?.focus()
          field.current?.select()
        }
        if (result !== 'copied') return
        const id = setTimeout(() => setResult(''), 2600)
        return () => clearTimeout(id)
      }, [result, show])
      async function copy() {
        try {
          await api.copyPrompt()
          setResult('copied')
        } catch {
          setShow(true)
          setResult('manual')
          field.current?.focus()
          field.current?.select()
        }
      }
      return h(
        'div',
        { style: line },
        h('div', { style: flow },
          h('strong', { style: { flex: '1 1 180px' } },
            label('在另一台电脑上安装', 'Install on another computer')),
          h('button', { type: 'button', style: btn, onClick: copy },
            result === 'copied'
              ? label('已复制', 'Copied')
              : label('复制安装指令', 'Copy install prompt')),
        ),
        plain(label('把指令发给那台电脑上的 DSH Agent。授权和配对仍由你完成。',
          'Paste the prompt into DSH on that computer. You control access and pairing.')),
        h('div', { role: 'status', style: dim },
          result === 'manual' ? label('无法自动复制，请手动复制下方指令。', 'Copy the selected text manually.')
            : result === 'copied' ? label('安装指令已复制。', 'Install prompt copied.') : null),
        h('button', {
          type: 'button',
          style: { ...dim, padding: '4px 0', background: 'transparent', border: 0, cursor: 'pointer', textDecoration: 'underline' },
          'aria-expanded': show,
          onClick: () => { setShow(!show); setResult('') },
        }, show ? label('收起指令', 'Hide prompt') : label('查看指令', 'View prompt')),
        show ? h('textarea', {
          ref: field, readOnly: true, rows: 7, value: api.installPrompt,
          'aria-label': label('潮信安装指令', 'Tide install prompt'),
          style: { display: 'block', boxSizing: 'border-box', width: '100%', padding: 10,
            font: 'inherit', lineHeight: 1.55, color: 'inherit', background: 'transparent',
            border: '1px solid ' + token('border-l2'), borderRadius: 9, resize: 'vertical' },
        }) : null,
      )
    }
    function Manager({ api, view }) {
      const [state, set] = React.useState(null),
        [pending, busy] = React.useState(''),
        [note, say] = React.useState('')
      const [decision, decide] = React.useState(null),
        [failure, fail] = React.useState(false)
      const decisionBox = React.useRef(null)
      const [assets, available] = React.useState({})
      const [attempt, retry] = React.useState(0)
      React.useEffect(() => {
        const controller = new AbortController()
        for (const id of ['android', 'source']) {
          fetch('./tide/download/' + id, {
            method: 'HEAD',
            signal: controller.signal,
            credentials: 'same-origin',
          })
            .then((r) => r.ok && (r.headers.get('content-disposition') || '').startsWith('attachment;'))
            .catch(() => false)
            .then((ok) => {
              if (!controller.signal.aborted) available((prev) => ({ ...prev, [id]: ok }))
            })
        }
        return () => controller.abort()
      }, [api, attempt])
      React.useEffect(() => {
        if (decision) decisionBox.current?.focus()
      }, [decision])
      const alive = React.useRef(false),
        guard = React.useRef(false)
      async function run(title, job, refresh = true) {
        if (guard.current) return
        guard.current = true
        busy(title)
        say('')
        fail(false)
        try {
          const text = await job?.()
          if (!alive.current) return
          if (text) say(text)
          if (refresh) {
            const next = await api.inspect()
            if (alive.current) set(next)
          }
        } catch (e) {
          if (alive.current) {
            fail(true)
            say(e.message || '操作没有完成，请重新检查。')
          }
        } finally {
          guard.current = false
          if (alive.current) busy('')
        }
      }
      React.useEffect(() => {
        alive.current = true
        run('正在检查')
        return () => {
          alive.current = false
        }
      }, [api])
      if (view === 'summary') return plain('连接手机，查看 Remote 与 Together 的状态。')
      const action = (text, fn) =>
        h(
          'button',
          {
            type: 'button',
            style: { ...btn, opacity: pending ? 0.55 : 1 },
            disabled: !!pending,
            onClick: fn,
          },
          text,
        )
      function dependency(name, label, description, bundle) {
        const stateText = bundle
          ? (bundle.enabled ? '已启用' : '未启用') + ' · ' + (bundle.version || name)
          : '未安装'
        return h(
          'div',
          { style: line },
          h(
            'div',
            { style: flow },
            name === REMOTE
              ? logo('dsh')
              : h(
                  'span',
                  { style: { display: 'flex', gap: 2 } },
                  logo('codex', 20),
                  logo('antigravity', 20),
                ),
            h('strong', { style: { flex: '1 1 130px' } }, label),
            plain(stateText),
            bundle
              ? action(bundle.enabled ? '打开设置' : '前往启用', () =>
                  run('正在打开', () => api.open(name), false),
                )
              : action('检查安装包', () =>
                  run(
                    '正在核对版本',
                    async () => {
                      decide(await api.prepare(name))
                    },
                    false,
                  ),
                ),
          ),
          plain(description),
          h('code', { style: dim }, name),
        )
      }
      const status = state?.unreachable
        ? '无法读取 Remote 状态'
        : state?.connected
          ? (state.machine || '这台电脑') + ' 已上线 · ' + state.count + ' 台设备连接中'
          : state?.authorized
            ? '主机离线，请在 Remote 检查连接。'
            : '主机未连接'
      return h(
        'section',
        {
          style: {
            paddingBlock: 8,
            maxWidth: 700,
            lineHeight: 1.6,
            fontSize: 14,
            color: token('label-primary'),
          },
        },
        h(
          'div',
          { style: flow },
          logo('tide', 42),
          h(
            'div',
            { style: { flex: '1 1 160px' } },
            h('strong', { style: { fontSize: 17 } }, '潮信 · DSH-Tide'),
            plain(state ? status : '检查电脑上的连接服务'),
          ),
          action('重新检查', () => {
            decide(null)
            retry((n) => n + 1)
            run('正在检查')
          }),
        ),
        pending
          ? h(
              'div',
              { role: 'status' },
              plain(pending + '…'),
              h('progress', { style: { width: '100%', height: 4 } }),
            )
          : null,
        note
          ? h('p', { role: failure ? 'alert' : 'status', style: { overflowWrap: 'anywhere' } }, note)
          : null,
        !state && failure
          ? plain(
              '手动安装可从「插件 → 添加插件」分别输入 ds-harness-remote 和 dsh-harness-together。后者用于切换 Agent。',
            )
          : null,
        state
          ? h(
              React.Fragment,
              null,

              dependency(
                REMOTE,
                'DSH Remote',
                '负责安全连接。启用后，在 Remote 中开启主机模式。',
                state.bridge,
              ),
              dependency(
                TOGETHER,
                'DSH Together',
                '可选。在电脑上配置好 Codex 或 Antigravity CLI，手机即可沿用相同的工作区和会话。',
                state.together,
              ),
              state.bridge?.enabled
                ? h(
                    'div',
                    { style: line },
                    h(
                      'div',
                      { style: flow },
                      h('strong', { style: { flex: '1 1 180px' } }, '会话、模型与附件'),
                      state.access === 'available'
                        ? action('允许手机读取', () => run('正在授权', () => api.access(true, state.access)))
                        : state.access === 'extend'
                          ? h(React.Fragment, null,
                              action('允许读取附件', () => run('正在更新权限', () => api.access(true, state.access))),
                              action('撤销全部授权', () => run('正在关闭', () => api.access(false, state.access))))
                        : state.access === 'granted'
                          ? h(
                              React.Fragment,
                              null,
                              plain('已授权'),
                              action('撤销全部授权', () => run('正在关闭', () => api.access(false, state.access))),
                            )
                          : action('打开 Remote', () => run('正在打开', () => api.open(REMOTE), false)),
                    ),
                    plain(
                      state.access === 'missing'
                        ? '尚未发现潮信接口。请确认 Remote 已启用主机模式，重启 DSH 后重新检查。'
                        : state.access === 'extend'
                          ? '会话和模型列表已授权。允许后，已连接的 Remote 设备还能下载可访问会话中的上传文件。撤销会同时关闭列表和模型权限。'
                        : state.access === 'readonly'
                          ? '已授权。当前窗口处于只读状态，请在主机上管理权限。'
                          : state.access === 'manual'
                            ? '请在 Remote 的插件权限里核对 dsh-tide 的会话、模型和附件权限。'
                            : '允许已连接的 Remote 设备分页读取会话、置顶、可用模型及思考强度、剩余额度与收藏，并下载可访问会话中的上传文件。',
                    ),
                  )
                : null,
              state.together?.enabled
                ? h(
                    'div',
                    { style: line },
                    h('strong', null, '常用助手配置检查'),
                    h(
                      'div',
                      { style: { ...dim, marginBlock: 5 } },
                      state.agents.length
                        ? h(
                            'div',
                            { style: flow },
                            ...state.agents.map((value, i) =>
                              h(
                                'span',
                                { style: { ...flow, gap: 6, marginInlineEnd: 12 }, key: i },
                                logo(i === 0 ? 'codex' : 'antigravity', 23),
                                value,
                              ),
                            ),
                          )
                        : '请在 Together 设置中确认启用的 Agent。',
                    ),
                    plain('手机列表用图标标出实际执行助手，默认折叠已关联的外部副本。'),
                  )
                : null,
              decision
                ? h(
                    'div',
                    {
                      role: 'group',
                      ref: decisionBox,
                      tabIndex: -1,
                      style: {
                        ...line,
                        padding: 14,
                        border: '1px solid ' + token('border-l2'),
                        borderRadius: 12,
                        marginBottom: 14,
                      },
                    },
                    h('strong', null, '安装并启用 ' + decision.name + '@' + decision.version + '？'),
                    plain(
                      '来源为 ' + (decision.registry || 'DSH 当前软件源') + '。插件会在本机 DSH 中运行。',
                    ),
                    h(
                      'div',
                      { style: flow },
                      action('取消', () => decide(null)),
                      action('确认安装', () => {
                        decide(null)
                        run('正在安装', () => api.install(decision))
                      }),
                    ),
                  )
                : null,
            )
          : null,
        h(
          'div',
          { style: line },
          h('strong', null, '安装手机客户端 · 1.0.0'),
          plain(
            'Android 可下载 APK 后传到手机。iPhone 通过 TestFlight 邀请安装，其他平台见安装说明。',
          ),
          h(
            'div',
            { style: { ...flow, marginTop: 12 } },
            h('a', {
              href: 'https://github.com/idealclover/DSH-Tide#快速上手',
              target: '_blank', rel: 'noopener noreferrer', style: btn,
            }, api.label('各平台安装说明', 'Installation guide')),
            assets.android
              ? h(
                  'a',
                  { href: './tide/download/android', download: 'DSH-Tide-arm64.apk', style: btn },
                  '下载 Android · ARM64',
                )
              : null,
            assets.source
              ? h(
                  'a',
                  { href: './tide/download/source', download: 'DSH-Tide-source.zip', style: btn },
                  '获取 Flutter 源码',
                )
              : null,
          ),
          assets.android === false || assets.source === false
            ? plain(
                '本地下载不可用，请从上方安装说明打开正式版下载页。',
              )
            : null,
        ),
        h(
          'div',
          { style: line },
          h('strong', null, '配对或登录'),
          plain('电脑已登录 Remote 时，在手机点「使用 Remote 账号登录」，选择相同的服务器和电脑。'),
          plain(
            '首次配对可在 Remote 的「DSH Go」标签生成二维码。用潮信扫码或从相册导入截图。核对服务器和指纹，再把手机上的八位码输入电脑。',
          ),
          state?.bridge?.enabled
            ? action('前往 Remote', () => run('正在打开', () => api.open(REMOTE), false))
            : null,
        ),
        h(AgentInstall, { api }),
      )
    }
    return {
      inject: ['slots', 'remote', 'connection'],
      apply(ctx) {
        const api = panel(ctx)
        ctx.slots.inject('plugins.bundle.config', () =>
          ctx.slots.register(
            {
              name: 'plugins.bundle.config',
              key: 'dsh-tide',
              inject: () => ({ api }),
            },
            Manager,
          ),
        )
      },
    }
  },
})
