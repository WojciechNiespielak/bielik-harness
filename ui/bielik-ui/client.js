// Bielik Harness — Client plugin: pasek statusu lokalnego stosu w komponerze czatu.
// Czyta http://127.0.0.1:5399/status (serwer status-server.mjs) i pokazuje,
// czy Bielik, MCP i pipeline'y odpowiadają. Zero zależności poza React z tabeli modułów.
window.__ModuleLoader__.load({
  id: '@local/bielik-ui',
  factory(require) {
    const React = require('react')
    const h = React.createElement
    const STATUS_URL = 'http://127.0.0.1:5399/status'
    const REFRESH_MS = 15000

    const pl = String(navigator.language || '').toLowerCase().startsWith('pl')
    const strings = pl
      ? {
          title: 'Bielik Harness — stos lokalny',
          model: 'Model',
          refresh: 'Odśwież',
          close: 'Zamknij',
          loading: 'Sprawdzam lokalny stos…',
          offline: 'Serwer statusu nie odpowiada (uruchom start-bielik.cmd)',
          noModel: 'brak modelu',
          loaded: 'w pamięci',
          statusUrl: 'status',
        }
      : {
          title: 'Bielik Harness — local stack',
          model: 'Model',
          refresh: 'Refresh',
          close: 'Close',
          loading: 'Checking the local stack…',
          offline: 'Status server is not answering (start-bielik.cmd)',
          noModel: 'no model',
          loaded: 'in memory',
          statusUrl: 'status',
        }

    const style = {
      chip: {
        display: 'inline-flex', alignItems: 'center', gap: '6px',
        padding: '4px 10px', borderRadius: '999px',
        border: '1px solid rgba(128,128,128,.35)',
        background: 'rgba(127,127,127,.10)', color: 'inherit',
        fontSize: '12px', lineHeight: '18px', cursor: 'pointer', userSelect: 'none',
      },
      dot: (ok) => ({
        width: '8px', height: '8px', borderRadius: '50%',
        background: ok ? '#2ecc71' : '#e74c3c',
        boxShadow: ok ? '0 0 6px rgba(46,204,113,.7)' : 'none', flex: '0 0 auto',
      }),
      panel: {
        position: 'fixed', right: '16px', bottom: '96px', width: '340px',
        maxWidth: 'calc(100vw - 32px)', maxHeight: '60vh', overflow: 'auto', zIndex: 60,
        borderRadius: '12px', border: '1px solid rgba(128,128,128,.35)',
        background: '#1c1c1f', color: '#eee', boxShadow: '0 12px 40px rgba(0,0,0,.45)',
        padding: '12px 14px', fontSize: '13px',
      },
      header: { display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: '8px', marginBottom: '8px' },
      h3: { margin: 0, fontSize: '14px', fontWeight: 600 },
      row: { display: 'flex', alignItems: 'baseline', justifyContent: 'space-between', gap: '10px', padding: '5px 0', borderTop: '1px solid rgba(128,128,128,.18)' },
      label: { opacity: 0.85 },
      value: { textAlign: 'right', fontVariantNumeric: 'tabular-nums' },
      muted: { opacity: 0.65, fontSize: '12px', marginTop: '8px' },
      button: { border: '1px solid rgba(128,128,128,.35)', background: 'transparent', color: 'inherit', borderRadius: '8px', padding: '3px 8px', cursor: 'pointer', fontSize: '12px' },
    }

    function useStatus(nonce) {
      const state = React.useState({ phase: 'loading' })
      const value = state[0]
      const setValue = state[1]
      React.useEffect(() => {
        let active = true
        const load = async () => {
          try {
            const res = await fetch(STATUS_URL, { cache: 'no-store' })
            if (!res.ok) throw new Error('HTTP ' + res.status)
            const data = await res.json()
            if (active) setValue({ phase: 'ok', data, at: Date.now() })
          } catch (error) {
            if (active) setValue({ phase: 'error' })
          }
        }
        load()
        const timer = setInterval(load, REFRESH_MS)
        return () => { active = false; clearInterval(timer) }
      }, [nonce])
      return value
    }

    function StatusChip() {
      const openState = React.useState(false)
      const open = openState[0]
      const setOpen = openState[1]
      const nonceState = React.useState(0)
      const nonce = nonceState[0]
      const setNonce = nonceState[1]
      const state = useStatus(nonce)
      const data = state.phase === 'ok' ? state.data : undefined
      const ok = Boolean(data && data.ok)

      const children = []
      children.push(h('span', { key: 'dot', style: style.dot(ok) }))
      children.push(h('span', { key: 'brand' }, 'Bielik'))
      children.push(h('span', { key: 'loc', style: { opacity: 0.6 } }, pl ? '· lokalnie' : '· local'))

      const panel = []
      if (open) {
        const rows = []
        if (data) {
          const modelName = data.model && (data.model.name || data.model.expected)
          const loaded = Boolean(data.model && data.model.loaded && data.model.loaded.length)
          rows.push(h('div', { key: 'model', style: style.row }, [
            h('span', { key: 'l', style: style.label }, strings.model),
            h('span', { key: 'v', style: style.value }, modelName ? modelName + (loaded ? ' · ' + strings.loaded : '') : strings.noModel),
          ]))
          for (const item of data.mcp || []) {
            rows.push(h('div', { key: item.id, style: style.row }, [
              h('span', { key: 'l', style: { display: 'inline-flex', alignItems: 'center', gap: '7px' } }, [
                h('span', { key: 'd', style: style.dot(Boolean(item.ok)) }),
                h('span', { key: 't' }, item.label || item.id),
              ]),
              h('span', { key: 'v', style: style.value }, item.ok ? (item.detail || 'ok') : 'offline'),
            ]))
          }
        }
        panel.push(h('div', { key: 'head', style: style.header }, [
          h('h3', { key: 't', style: style.h3 }, strings.title),
          h('span', { key: 'a', style: { display: 'flex', gap: '6px' } }, [
            h('button', { key: 'r', style: style.button, onClick: () => setNonce(nonce + 1) }, strings.refresh),
            h('button', { key: 'c', style: style.button, onClick: () => setOpen(false) }, strings.close),
          ]),
        ]))
        if (state.phase === 'loading') panel.push(h('div', { key: 'ld', style: style.muted }, strings.loading))
        if (state.phase === 'error') panel.push(h('div', { key: 'er', style: style.muted }, strings.offline))
        panel.push(...rows)
        if (data) {
          panel.push(h('div', { key: 'ft', style: style.muted }, [
            h('div', { key: 'u' }, strings.statusUrl + ': ' + STATUS_URL),
            h('div', { key: 't' }, 'ts: ' + (data.ts || '')),
          ]))
        }
      }

      return h('div', null, [
        h('button', { key: 'chip', type: 'button', style: style.chip, title: strings.title, onClick: () => setOpen(!open) }, children),
        open ? h('div', { key: 'panel', style: style.panel, role: 'dialog', 'aria-label': strings.title }, panel) : null,
      ])
    }

    class Boundary extends React.Component {
      constructor(props) {
        super(props)
        this.state = { err: false }
      }
      static getDerivedStateFromError() { return { err: true } }
      componentDidCatch(error) { try { console.error('[bielik-ui] render error', error) } catch (e) { /* ignore */ } }
      render() { return this.state.err ? null : this.props.children }
    }

    return {
      inject: ['slots'],
      apply(ctx) {
        setTimeout(function () { document.title = 'Bielik Harness (lokalnie)' }, 1500)
        setTimeout(function () { document.title = 'Bielik Harness (lokalnie)' }, 6000)
        // Prawy róg nagłówka sesji: zawsze widoczny pasek statusu.
        ctx.slots.inject('conversation.session.header.corner', function () {
          return ctx.slots.register(
            { name: 'conversation.session.header.corner', id: 'bielik-status-header', order: 40 },
            function BielikHeader() { return h(Boundary, null, h(StatusChip)) },
          )
        })
      },
    }
  },
})
