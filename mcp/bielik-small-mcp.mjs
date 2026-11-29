#!/usr/bin/env node
// Bielik Harness — MCP stdio server for the small Bielik models.
//
// Tools (decyzje i praca z tekstem, lokalnie przez Ollamę):
//   ask        dowolne krótkie zapytanie do małego modelu
//   classify   przypisz tekst do jednej z etykiet
//   decide     wybierz opcję i podaj krótkie uzasadnienie
//   summarize  streszczenie tekstu (N zdań)
//   rewrite    przeformułowanie w zadanym stylu
//   models     lista modeli Ollamy + aktualnie skonfigurowany mały model
//
// Konfiguracja:
//   OLLAMA_URL            default http://127.0.0.1:11434
//   BIELIK_SMALL_MODEL    default bielik:1.5b (fallback: bielik:4.5b, bielik:11b)
//   BIELIK_SMALL_NUM_CTX  default 8192
//   BIELIK_SMALL_TIMEOUT_MS default 120000

import readline from 'node:readline'

const OLLAMA = String(process.env.OLLAMA_URL || 'http://127.0.0.1:11434').replace(/\/+$/, '')
const MODEL = process.env.BIELIK_SMALL_MODEL || 'bielik:1.5b'
const NUM_CTX = Number(process.env.BIELIK_SMALL_NUM_CTX || 8192)
const TIMEOUT_MS = Number(process.env.BIELIK_SMALL_TIMEOUT_MS || 120000)
const SERVER = 'bielik-small'
const VERSION = '1.0.0'

const TOOLS = [
  {
    name: 'ask',
    description:
      'Zadaj krótkie pytanie małemu modelowi Bielik (lokalnie). Do szybkich decyzji, klasyfikacji, ' +
      'streszczeń i przeformułowań — nie do edycji plików ani wieloetapowej pracy agentowej.',
    inputSchema: {
      type: 'object',
      properties: {
        prompt: { type: 'string', description: 'Pytanie lub polecenie.' },
        model: { type: 'string', description: 'Opcjonalny model Ollama (domyślnie BIELIK_SMALL_MODEL).' },
        temperature: { type: 'number', description: 'Temperatura (domyślnie 0.2).' },
        max_tokens: { type: 'integer', description: 'Limit tokenów odpowiedzi (domyślnie 512).' },
      },
      required: ['prompt'],
      additionalProperties: false,
    },
  },
  {
    name: 'classify',
    description: 'Przypisz tekst do jednej z podanych etykiet. Zwraca etykietę i krótkie uzasadnienie.',
    inputSchema: {
      type: 'object',
      properties: {
        text: { type: 'string', description: 'Tekst do klasyfikacji.' },
        labels: { type: 'array', items: { type: 'string' }, description: 'Dozwolone etykiety.' },
        model: { type: 'string' },
      },
      required: ['text', 'labels'],
      additionalProperties: false,
    },
  },
  {
    name: 'decide',
    description: 'Wybierz jedną opcję dla pytania decyzyjnego. Zwraca choice i reason.',
    inputSchema: {
      type: 'object',
      properties: {
        question: { type: 'string', description: 'Pytanie decyzyjne.' },
        options: { type: 'array', items: { type: 'string' }, description: 'Opcje do wyboru.' },
        context: { type: 'string', description: 'Opcjonalny kontekst.' },
        model: { type: 'string' },
      },
      required: ['question', 'options'],
      additionalProperties: false,
    },
  },
  {
    name: 'summarize',
    description: 'Streszcz tekst do wskazanej liczby zdań (domyślnie 3).',
    inputSchema: {
      type: 'object',
      properties: {
        text: { type: 'string' },
        sentences: { type: 'integer', description: 'Liczba zdań (domyślnie 3).' },
        model: { type: 'string' },
      },
      required: ['text'],
      additionalProperties: false,
    },
  },
  {
    name: 'rewrite',
    description: 'Przeformułuj tekst w zadanym stylu (np. formalny, krótki, uprzejmy).',
    inputSchema: {
      type: 'object',
      properties: {
        text: { type: 'string' },
        style: { type: 'string', description: 'Docelowy styl (domyślnie: zwięzły, rzeczowy).' },
        model: { type: 'string' },
      },
      required: ['text'],
      additionalProperties: false,
    },
  },
  {
    name: 'models',
    description: 'Lista modeli dostępnych w Ollamie oraz aktualnie skonfigurowany mały model.',
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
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
function text(value, isError = false) {
  return {
    content: [{ type: 'text', text: typeof value === 'string' ? value : JSON.stringify(value, null, 2) }],
    isError,
  }
}

async function chat(messages, options = {}) {
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), TIMEOUT_MS)
  try {
    const res = await fetch(`${OLLAMA}/api/chat`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        model: options.model || MODEL,
        messages,
        stream: false,
        keep_alive: '15m',
        options: {
          num_ctx: options.numCtx || NUM_CTX,
          temperature: options.temperature ?? 0.2,
          num_predict: options.maxTokens ?? 512,
        },
      }),
      signal: controller.signal,
    })
    if (!res.ok) throw new Error(`Ollama HTTP ${res.status}`)
    const data = await res.json()
    const content = String(data?.message?.content || '').trim()
    if (!content) throw new Error('Pusty model — brak odpowiedzi')
    return {
      text: content,
      model: data.model || options.model || MODEL,
      tokensIn: Number(data.prompt_eval_count) || 0,
      tokensOut: Number(data.eval_count) || 0,
    }
  } finally {
    clearTimeout(timer)
  }
}

function parseJsonLoose(raw) {
  const trimmed = String(raw || '').trim()
  try {
    return JSON.parse(trimmed)
  } catch {
    const start = trimmed.indexOf('{')
    const end = trimmed.lastIndexOf('}')
    if (start >= 0 && end > start) {
      try {
        return JSON.parse(trimmed.slice(start, end + 1))
      } catch {
        return null
      }
    }
    return null
  }
}

function matchOption(options, raw) {
  const text = String(raw || '').toLowerCase().trim()
  if (!text) return null
  return (
    options.find((o) => {
      const opt = String(o).toLowerCase()
      return text.includes(opt) || opt.includes(text) || (text.length >= 2 && opt.endsWith(text))
    }) || null
  )
}

async function listModels() {
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), 8000)
  try {
    const res = await fetch(`${OLLAMA}/api/tags`, { signal: controller.signal })
    const data = await res.json()
    const names = Array.isArray(data?.models) ? data.models.map((m) => m.name) : []
    return { ok: true, configured: MODEL, ollama: OLLAMA, models: names }
  } catch (error) {
    return { ok: false, configured: MODEL, ollama: OLLAMA, error: String(error?.message || error) }
  } finally {
    clearTimeout(timer)
  }
}

async function callTool(name, args = {}) {
  if (name === 'models') return text(await listModels())

  if (name === 'ask') {
    const prompt = String(args.prompt || '').trim()
    if (!prompt) throw new Error('prompt is required')
    const out = await chat([{ role: 'user', content: prompt }], {
      model: args.model,
      temperature: args.temperature,
      maxTokens: args.max_tokens,
    })
    return text({ answer: out.text, model: out.model, tokens: out.tokensIn + out.tokensOut })
  }

  if (name === 'classify') {
    const content = String(args.text || '').trim()
    const labels = Array.isArray(args.labels) ? args.labels.filter(Boolean) : []
    if (!content || labels.length < 2) throw new Error('text and at least two labels are required')
    const out = await chat(
      [
        {
          role: 'system',
          content:
            'Jesteś klasyfikatorem. Odpowiedz wyłącznie w JSON: {"label": "<jedna z etykiet>", "reason": "<do 12 słów>"}. ' +
            `Dozwolone etykiety: ${labels.join(', ')}.`,
        },
        { role: 'user', content },
      ],
      { model: args.model, temperature: 0, maxTokens: 200 },
    )
    const parsed = parseJsonLoose(out.text) || {}
    const label = labels.find((l) => String(parsed.label || '').toLowerCase() === l.toLowerCase())
      || labels.find((l) => out.text.toLowerCase().includes(l.toLowerCase()))
      || null
    return text({ label, reason: parsed.reason || out.text, model: out.model, raw: out.text })
  }

  if (name === 'decide') {
    const question = String(args.question || '').trim()
    const options = Array.isArray(args.options) ? args.options.filter(Boolean) : []
    if (!question || options.length < 2) throw new Error('question and at least two options are required')
    const out = await chat(
      [
        {
          role: 'system',
          content:
            'Jesteś asystentem decyzyjnym. Odpowiedz wyłącznie w JSON: {"choice": "<jedna z opcji>", "reason": "<do 20 słów>"}. ' +
            `Opcje: ${options.join(' | ')}.`,
        },
        { role: 'user', content: args.context ? `${question}\n\nKontekst: ${args.context}` : question },
      ],
      { model: args.model, temperature: 0.1, maxTokens: 220 },
    )
    const parsed = parseJsonLoose(out.text) || {}
    let choice = options.find((o) => String(parsed.choice || '').toLowerCase() === o.toLowerCase()) || null
    let reason = parsed.reason || ''
    if (!choice) {
      // 1.5B często nie trzyma JSON-a: druga próba „tylko opcja”.
      const retry = await chat(
        [
          { role: 'system', content: `Wybierz dokładnie jedną opcję z listy: ${options.join(' | ')}. Odpowiedz tylko jej tekstem, bez JSON i komentarza.` },
          { role: 'user', content: args.context ? `${question}\n\nKontekst: ${args.context}` : question },
        ],
        { model: args.model, temperature: 0, maxTokens: 20 },
      )
      const raw = String(retry.text || '').trim()
      choice = matchOption(options, raw)
      reason = reason || raw
      if (choice) return text({ choice, reason, model: retry.model, attempts: 2 })
    }
    if (!choice) {
      const raw = String(out.text || '')
      choice = matchOption(options, raw)
    }
    return text({ choice, reason: reason || out.text, model: out.model, raw: out.text })
  }

  if (name === 'summarize') {
    const content = String(args.text || '').trim()
    if (!content) throw new Error('text is required')
    const sentences = Math.max(1, Math.min(10, Number(args.sentences) || 3))
    const out = await chat(
      [
        { role: 'system', content: `Streszcz tekst w języku polskim w ${sentences} zdaniach. Bez wstępu i komentarzy.` },
        { role: 'user', content },
      ],
      { model: args.model, temperature: 0.2, maxTokens: 400 },
    )
    return text({ summary: out.text, model: out.model })
  }

  if (name === 'rewrite') {
    const content = String(args.text || '').trim()
    if (!content) throw new Error('text is required')
    const style = String(args.style || 'zwięzły i rzeczowy')
    const out = await chat(
      [
        { role: 'system', content: `Przeformułuj tekst w stylu: ${style}. Zwróć tylko nową wersję.` },
        { role: 'user', content },
      ],
      { model: args.model, temperature: 0.3, maxTokens: 500 },
    )
    return text({ text: out.text, model: out.model })
  }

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
  if (id === undefined || id === null) return
  try {
    if (method === 'initialize') {
      reply(id, {
        protocolVersion: params?.protocolVersion || '2025-06-18',
        capabilities: { tools: {} },
        serverInfo: { name: SERVER, version: VERSION },
        instructions:
          'Lokalny mały model Bielik do decyzji i tekstu (klasyfikacja, streszczenia, przeformułowania). ' +
          'Używaj go do tanich, krótkich zadań; nie do edycji plików ani wieloetapowej pracy agentowej.',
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
      const result = await callTool(params?.name, params?.arguments)
      if (!result) {
        fail(id, -32601, `Nieznane narzędzie: ${params?.name}`)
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

for (const signal of ['SIGINT', 'SIGTERM']) {
  process.on(signal, () => process.exit(0))
}
