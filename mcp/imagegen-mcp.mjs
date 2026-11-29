#!/usr/bin/env node
// Bielik Harness — MCP stdio server for the local Atomic Chat image model.
//
// Tools:
//   generate_image   prompt -> PNG in the output directory (OpenAI-compatible /v1/images/generations)
//   list_image_models   loaded/available image models from the local endpoint
//   image_health     connectivity probe for the image endpoint
//
// No external dependencies: JSON-RPC 2.0 over stdio, newline-delimited.
// Configuration (environment):
//   IMAGEGEN_ENDPOINT   default http://127.0.0.1:1338/v1
//   IMAGEGEN_OUT_DIR    default <cwd>/graphics
//   IMAGEGEN_SIZE       default 1024x1024
//   IMAGEGEN_MODEL      optional model id (default sdxl-lightning)
//   IMAGEGEN_TIMEOUT_MS default 240000

import { mkdir, writeFile, readdir, stat } from 'node:fs/promises'
import path from 'node:path'
import readline from 'node:readline'

const ENDPOINT = String(process.env.IMAGEGEN_ENDPOINT || 'http://127.0.0.1:1338/v1').replace(/\/+$/, '')
const OUT_DIR = process.env.IMAGEGEN_OUT_DIR || path.join(process.cwd(), 'graphics')
const DEFAULT_SIZE = process.env.IMAGEGEN_SIZE || '1024x1024'
const DEFAULT_MODEL = process.env.IMAGEGEN_MODEL || 'sdxl-lightning'
const TIMEOUT_MS = Number(process.env.IMAGEGEN_TIMEOUT_MS || 240000)
const SERVER_NAME = 'bielik-imagegen'
const SERVER_VERSION = '1.0.0'

const TOOLS = [
  {
    name: 'generate_image',
    description:
      'Generate an image with the local Atomic Chat image model (OpenAI-compatible API) and save it as a PNG. ' +
      'Returns the absolute file path, size and seed. Use for illustrations, icons and card art. ' +
      'The image model must be loaded in Atomic Chat; otherwise the endpoint answers 503.',
    inputSchema: {
      type: 'object',
      properties: {
        prompt: { type: 'string', description: 'What to draw (English prompts usually work best).' },
        negative_prompt: { type: 'string', description: 'What to avoid in the image.' },
        size: { type: 'string', description: 'WxH, e.g. 768x1024 or 1024x1024. Defaults to the server setting.' },
        steps: { type: 'integer', description: 'Sampling steps, when the backend accepts it.' },
        seed: { type: 'integer', description: 'Fixed seed for reproducible results.' },
        model: { type: 'string', description: 'Image model id, when the backend requires one.' },
        out_dir: { type: 'string', description: 'Absolute output directory. Defaults to the server setting.' },
      },
      required: ['prompt'],
      additionalProperties: false,
    },
  },
  {
    name: 'list_image_models',
    description: 'List image models exposed by the local Atomic Chat endpoint (GET /v1/models).',
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
  },
  {
    name: 'image_health',
    description: 'Check whether the local image endpoint answers. Returns ok, endpoint, latency and model count.',
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
  },
  {
    name: 'list_generated',
    description: 'List the newest PNG files in the output directory (name, bytes, modified).',
    inputSchema: {
      type: 'object',
      properties: {
        out_dir: { type: 'string', description: 'Directory to inspect. Defaults to the server setting.' },
        limit: { type: 'integer', description: 'Maximum entries (default 20).' },
      },
      additionalProperties: false,
    },
  },
]

function send(payload) {
  process.stdout.write(`${JSON.stringify(payload)}\n`)
}

function reply(id, result) {
  send({ jsonrpc: '2.0', id, result })
}

function fail(id, code, message) {
  send({ jsonrpc: '2.0', id, error: { code, message } })
}

function textResult(value, isError = false) {
  return {
    content: [{ type: 'text', text: typeof value === 'string' ? value : JSON.stringify(value, null, 2) }],
    isError,
  }
}

async function requestJson(url, options = {}) {
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), options.timeoutMs || TIMEOUT_MS)
  try {
    const res = await fetch(url, { ...options, signal: controller.signal })
    const body = await res.text()
    let json
    try {
      json = body ? JSON.parse(body) : undefined
    } catch {
      json = undefined
    }
    return { res, body, json }
  } finally {
    clearTimeout(timer)
  }
}

async function generate(args) {
  const prompt = String(args.prompt || '').trim()
  if (!prompt) throw new Error('prompt is required')

  const size = String(args.size || DEFAULT_SIZE)
  const [width, height] = size.split('x').map((n) => Number.parseInt(n, 10))
  if (!Number.isFinite(width) || !Number.isFinite(height)) throw new Error(`invalid size: ${size}`)

  const payload = { prompt, n: 1, size, response_format: 'b64_json' }
  if (args.negative_prompt) payload.negative_prompt = args.negative_prompt
  if (args.steps) payload.steps = args.steps
  if (args.seed !== undefined) payload.seed = args.seed
  const model = args.model || DEFAULT_MODEL
  if (model) payload.model = model

  const { res, body, json } = await requestJson(`${ENDPOINT}/images/generations`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  })
  if (!res.ok) throw new Error(`Image API ${res.status}: ${String(body).slice(0, 600)}`)

  const item = Array.isArray(json?.data) ? json.data[0] : undefined
  if (!item) throw new Error('Image API returned no data')

  let buffer
  if (typeof item.b64_json === 'string') {
    buffer = Buffer.from(item.b64_json, 'base64')
  } else if (typeof item.url === 'string') {
    const imageRes = await fetch(item.url)
    if (!imageRes.ok) throw new Error(`Image download failed: ${imageRes.status}`)
    buffer = Buffer.from(await imageRes.arrayBuffer())
  } else {
    throw new Error('Unsupported image response: no b64_json or url')
  }
  if (!buffer.length) throw new Error('Image API returned an empty image')

  const dir = path.resolve(String(args.out_dir || OUT_DIR))
  await mkdir(dir, { recursive: true })
  const stamp = new Date().toISOString().replace(/[:.]/g, '-')
  const file = path.join(dir, `img-${stamp}.png`)
  await writeFile(file, buffer)

  return {
    ok: true,
    path: file,
    width,
    height,
    bytes: buffer.length,
    ...(args.seed !== undefined ? { seed: args.seed } : {}),
  }
}

async function listModels() {
  const { res, body, json } = await requestJson(`${ENDPOINT}/models`, { timeoutMs: 15000 })
  if (!res.ok) return { ok: false, endpoint: ENDPOINT, status: res.status, detail: String(body).slice(0, 400) }
  const list = Array.isArray(json?.data) ? json.data : []
  return { ok: true, endpoint: ENDPOINT, models: list.map((m) => m?.id).filter(Boolean) }
}

async function health() {
  const started = Date.now()
  try {
    const result = await listModels()
    return {
      ok: Boolean(result.ok),
      endpoint: ENDPOINT,
      latencyMs: Date.now() - started,
      modelCount: result.models ? result.models.length : 0,
      ...(result.ok ? {} : { detail: result.detail }),
    }
  } catch (error) {
    return { ok: false, endpoint: ENDPOINT, latencyMs: Date.now() - started, detail: String(error?.message || error) }
  }
}

async function listGenerated(args) {
  const dir = path.resolve(String(args.out_dir || OUT_DIR))
  const limit = Math.max(1, Math.min(200, Number(args.limit) || 20))
  let names = []
  try {
    names = await readdir(dir)
  } catch {
    return { ok: true, dir, files: [] }
  }
  const files = []
  for (const name of names) {
    if (!/\.(png|jpe?g|webp)$/i.test(name)) continue
    const full = path.join(dir, name)
    try {
      const info = await stat(full)
      files.push({ name, bytes: info.size, modified: info.mtime.toISOString() })
    } catch {
      /* ignore */
    }
  }
  files.sort((a, b) => b.modified.localeCompare(a.modified))
  return { ok: true, dir, files: files.slice(0, limit) }
}

async function callTool(name, args) {
  if (name === 'generate_image') return textResult(await generate(args || {}))
  if (name === 'list_image_models') return textResult(await listModels())
  if (name === 'image_health') return textResult(await health())
  if (name === 'list_generated') return textResult(await listGenerated(args || {}))
  return null
}

const rl = readline.createInterface({ input: process.stdin, terminal: false })

rl.on('line', async (line) => {
  if (!line.trim()) return
  let message
  try {
    message = JSON.parse(line)
  } catch {
    return
  }
  const { id, method, params } = message
  const isRequest = id !== undefined && id !== null
  if (!isRequest) return

  try {
    if (method === 'initialize') {
      reply(id, {
        protocolVersion: params?.protocolVersion || '2025-06-18',
        capabilities: { tools: {} },
        serverInfo: { name: SERVER_NAME, version: SERVER_VERSION },
        instructions:
          'Lokalny generator obrazów (Atomic Chat, API zgodne z OpenAI). Używaj generate_image do ilustracji, ikon i grafiki; ' +
          'najpierw sprawdź image_health, jeśli nie wiesz, czy model obrazu jest załadowany.',
      })
      return
    }
    if (method === 'ping') {
      reply(id, {})
      return
    }
    if (method === 'tools/list') {
      reply(id, { tools: TOOLS })
      return
    }
    if (method === 'tools/call') {
      const name = params?.name
      const result = await callTool(name, params?.arguments)
      if (!result) {
        fail(id, -32601, `Nieznane narzędzie: ${name}`)
        return
      }
      reply(id, result)
      return
    }
    fail(id, -32601, `Nieznana metoda: ${method}`)
  } catch (error) {
    fail(id, -32603, String(error?.message || error))
  }
})

process.on('SIGTERM', () => process.exit(0))
process.on('SIGINT', () => process.exit(0))
