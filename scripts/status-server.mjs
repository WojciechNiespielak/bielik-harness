#!/usr/bin/env node
// Bielik Harness — lokalny serwer statusu dla panelu w interfejsie.
// Nasłuchuje na 127.0.0.1:5399 i zwraca JSON z kondycją całego lokalnego stosu:
// Ollama + model Bielik, generator obrazów SDXL (127.0.0.1:1338), kolejka td3d, graf graphify.
//
// Endpointy:
//   GET /status   pełny JSON (CORS: *)
//   GET /health   { ok: true }
//
// Konfiguracja: BIELIK_STATUS_PORT, OLLAMA_URL, IMAGEGEN_ENDPOINT,
//               TD3D_QUEUE, GRAPH_JSON.

import http from 'node:http'
import { stat, readdir, readFile } from 'node:fs/promises'

const PORT = Number(process.env.BIELIK_STATUS_PORT || 5399)
const OLLAMA_URL = String(process.env.OLLAMA_URL || 'http://127.0.0.1:11434').replace(/\/+$/, '')
const IMAGEGEN_ENDPOINT = String(process.env.IMAGEGEN_ENDPOINT || 'http://127.0.0.1:1338/v1').replace(/\/+$/, '')
const TD3D_QUEUE = process.env.TD3D_QUEUE || 'C:/Users/wojci/td3d/queue'
const GRAPH_JSON = process.env.GRAPH_JSON || 'C:/Users/wojci/OneDrive/Dokumenty/remoteAgent/data/graphify/graph.json'
const BIELIK_MODEL = process.env.BIELIK_MODEL || 'bielik:11b'

async function fetchJson(url, timeoutMs = 4000) {
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), timeoutMs)
  try {
    const res = await fetch(url, { signal: controller.signal })
    const text = await res.text()
    if (!res.ok) return { ok: false, status: res.status, detail: text.slice(0, 300) }
    try {
      return { ok: true, json: text ? JSON.parse(text) : undefined }
    } catch {
      return { ok: false, detail: 'invalid JSON' }
    }
  } catch (error) {
    return { ok: false, detail: String(error?.message || error) }
  } finally {
    clearTimeout(timer)
  }
}

async function ollamaStatus() {
  const tags = await fetchJson(`${OLLAMA_URL}/api/tags`)
  if (!tags.ok) return { ok: false, url: OLLAMA_URL, detail: tags.detail || `HTTP ${tags.status}` }
  const models = Array.isArray(tags.json?.models) ? tags.json.models : []
  const bielik = models.find((m) => String(m?.name || '').startsWith('bielik'))
  const running = await fetchJson(`${OLLAMA_URL}/api/ps`)
  const loaded = Array.isArray(running.json?.models)
    ? running.json.models.filter((m) => String(m?.name || '').startsWith('bielik')).map((m) => String(m.name))
    : []
  return {
    ok: true,
    url: OLLAMA_URL,
    modelCount: models.length,
    bielik: bielik
      ? { name: String(bielik.name), sizeGB: Number((Number(bielik.size || 0) / 1e9).toFixed(1)) }
      : { name: null },
    loaded,
  }
}

async function imagegenStatus() {
  const started = Date.now()
  const models = await fetchJson(`${IMAGEGEN_ENDPOINT}/models`, 3000)
  const list = Array.isArray(models.json?.data) ? models.json.data.map((m) => m?.id).filter(Boolean) : []
  return {
    ok: Boolean(models.ok),
    url: IMAGEGEN_ENDPOINT,
    latencyMs: Date.now() - started,
    models: list,
    ...(models.ok ? {} : { detail: models.detail || `HTTP ${models.status}` }),
  }
}

async function td3dStatus() {
  try {
    const entries = await readdir(TD3D_QUEUE)
    const jobs = []
    for (const name of entries.slice(0, 40)) {
      const full = `${TD3D_QUEUE}/${name}`
      try {
        const info = await stat(full)
        jobs.push({ name, modified: info.mtime.toISOString(), dir: info.isDirectory() })
      } catch {
        /* ignore */
      }
    }
    jobs.sort((a, b) => b.modified.localeCompare(a.modified))
    return { ok: true, queue: TD3D_QUEUE, entries: entries.length, recent: jobs.slice(0, 8) }
  } catch (error) {
    return { ok: false, queue: TD3D_QUEUE, detail: String(error?.message || error) }
  }
}

async function graphifyStatus() {
  try {
    const info = await stat(GRAPH_JSON)
    let nodes = null
    let edges = null
    try {
      const raw = await readFile(GRAPH_JSON, 'utf8')
      const graph = JSON.parse(raw)
      nodes = Array.isArray(graph?.nodes) ? graph.nodes.length : null
      edges = Array.isArray(graph?.edges) ? graph.edges.length : null
    } catch {
      /* counts are optional */
    }
    return { ok: true, path: GRAPH_JSON, bytes: info.size, nodes, edges, modified: info.mtime.toISOString() }
  } catch (error) {
    return { ok: false, path: GRAPH_JSON, detail: String(error?.message || error) }
  }
}

function buildMcp(checks) {
  return [
    { id: 'graphify', label: 'Graf kodu (graphify)', ok: checks.graphify.ok, detail: checks.graphify.nodes ? `${checks.graphify.nodes} węzłów` : '' },
    { id: 'local', label: 'Lokalny model tekstowy (local)', ok: checks.ollama.ok, detail: 'qwen2.5:3b' },
    { id: 'td3d-tools', label: 'Pipeline 3D (td3d)', ok: checks.td3d.ok, detail: checks.td3d.entries !== undefined ? `${checks.td3d.entries} zadań w kolejce` : '' },
    { id: 'imagegen', label: 'Generator grafiki (imagegen)', ok: checks.imagegen.ok, detail: checks.imagegen.models?.length ? checks.imagegen.models.join(', ') : '' },
    { id: 'td3d-image', label: 'SDXL (td3d-image)', ok: checks.imagegen.ok, detail: checks.imagegen.ok ? '127.0.0.1:1338' : '' },
  ]
}

async function collect() {
  const [ollama, imagegen, td3d, graphify] = await Promise.all([
    ollamaStatus(),
    imagegenStatus(),
    td3dStatus(),
    graphifyStatus(),
  ])
  const checks = { ollama, imagegen, td3d, graphify }
  const modelOk = Boolean(ollama.ok && ollama.bielik?.name)
  return {
    ok: modelOk,
    service: 'bielik-harness-status',
    ts: new Date().toISOString(),
    model: { expected: BIELIK_MODEL, ...(ollama.ok ? ollama.bielik : {}), loaded: ollama.ok ? ollama.loaded : [] },
    checks,
    mcp: buildMcp(checks),
  }
}

const server = http.createServer(async (req, res) => {
  const headers = {
    'Content-Type': 'application/json; charset=utf-8',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type',
    'Cache-Control': 'no-store',
  }
  if (req.method === 'OPTIONS') {
    res.writeHead(204, headers)
    res.end()
    return
  }
  const url = new URL(req.url || '/', `http://127.0.0.1:${PORT}`)
  if (url.pathname === '/health') {
    res.writeHead(200, headers)
    res.end(JSON.stringify({ ok: true }))
    return
  }
  if (url.pathname === '/status') {
    try {
      const body = await collect()
      res.writeHead(200, headers)
      res.end(JSON.stringify(body))
    } catch (error) {
      res.writeHead(500, headers)
      res.end(JSON.stringify({ ok: false, error: String(error?.message || error) }))
    }
    return
  }
  res.writeHead(404, headers)
  res.end(JSON.stringify({ ok: false, error: 'not found' }))
})

server.listen(PORT, '127.0.0.1', () => {
  console.log(`bielik-status: http://127.0.0.1:${PORT}/status`)
})

for (const signal of ['SIGINT', 'SIGTERM']) {
  process.on(signal, () => server.close(() => process.exit(0)))
}
