import { createServer } from 'node:http'
import { timingSafeEqual } from 'node:crypto'
import { isDeepStrictEqual } from 'node:util'
import { chat } from './chat.mjs'
import { handleMCP, triggerBot } from './bot.mjs'
import { isID, parseChat, parseReview } from './schema.mjs'

const ttl = 5 * 60_000
const validKey = key => typeof key === 'string' && /^[a-zA-Z0-9._~-]{12,160}$/.test(key)
function authorized(value, key) {
  if (!value || !key) return false
  const required = Buffer.from('Bearer ' + key)
  const actual = Buffer.from(value)
  return required.length === actual.length && timingSafeEqual(required, actual)
}

function send(res, status, body) {
  if (res.destroyed) return
  res.statusCode = status
  res.setHeader('Cache-Control', 'no-store')
  res.setHeader('X-Content-Type-Options', 'nosniff')
  if (body == null) return res.end()
  res.setHeader('Content-Type', 'application/json; charset=utf-8')
  res.end(JSON.stringify(body))
}

async function json(req) {
  if (req.headers['content-type']?.split(';')[0].trim().toLowerCase() !== 'application/json') {
    throw new RangeError()
  }
  const chunks = []
  let size = 0
  for await (const chunk of req) {
    size += chunk.length
    if (size > 48 * 1024) throw new RangeError()
    chunks.push(chunk)
  }
  return JSON.parse(Buffer.concat(chunks).toString('utf8'))
}

export function createDemoServer({ env = process.env, ask = chat, trigger = triggerBot, now = Date.now } = {}) {
  const { DEMO_TOKEN: phone, MCP_TOKEN: connector,
    GROK_BOT_WEBHOOK_URL: url, GROK_BOT_WEBHOOK_KEY: key } = env
  // Provider choice belongs to the operator. Never replay a question to another service on failure.
  const provider = env.CHAT_PROVIDER || (env.XAI_API_KEY ? 'grok' : env.OPENAI_API_KEY ? 'openai' : 'local')
  if (!['openai', 'grok', 'local'].includes(provider)) throw new Error('Unknown chat provider')
  const apiKey = provider === 'openai' ? env.OPENAI_API_KEY : provider === 'grok' ? env.XAI_API_KEY : null
  const model = provider === 'openai' ? env.OPENAI_MODEL : env.GROK_MODEL
  const keys = [phone, connector, env.XAI_API_KEY, env.OPENAI_API_KEY, key].filter(Boolean)
  if (!validKey(phone) || (connector && !validKey(connector)) || new Set(keys).size !== keys.length) {
    throw new Error('Provide separate, strong demo credentials')
  }
  const bot = Boolean(connector && url && key)
  const reviews = new Map()
  function expireGlucose(record) {
    if (record?.liveGlucose && now() >= record.liveGlucose.measuredAt * 1000 + ttl) {
      delete record.liveGlucose
    }
  }
  function prune() {
    for (const [id, record] of reviews) {
      if (record.expires <= now()) reviews.delete(id)
      else expireGlucose(record)
    }
  }
  const cleanup = setInterval(prune, 15_000).unref()
  function lookup(id) {
    const record = reviews.get(id.toLowerCase())
    expireGlucose(record)
    return record?.snapshot && record.expires > now() ? record : null
  }
  function complete(id, decision) {
    const record = lookup(id)
    if (!record || record.status !== 'pending') return false
    if ((decision === 'ask') !== record.snapshot.pending && decision !== 'wait') return false
    record.status = 'complete'
    delete record.liveGlucose
    record.decision = decision
    return true
  }
  function result(res, record) {
    if (!record) return send(res, 404)
    const { status, decision } = record
    return send(res, 200, { provider: 'grok-bot', status, decision })
  }
  // The phone shares one demo credential. Bound its total paid calls, independent of IP.
  let minute = now(), calls = 0, running = 0
  function limited() {
    if (now() - minute >= 60_000) { minute = now(); calls = 0 }
    return running >= 4 || ++calls > 24
  }
  async function route(req, res) {
    const { url: path, method, headers } = req
    if (path === '/healthz' && method === 'GET') return send(res, 200, { ok: true })
    if (headers.origin) return send(res, 403)
    const mcp = path === '/mcp'
    if (!authorized(headers.authorization, mcp ? connector : phone)) {
      res.setHeader('WWW-Authenticate', 'Bearer')
      return send(res, 401)
    }
    if (mcp) {
      if (method !== 'POST') {
        res.setHeader('Allow', 'POST')
        return send(res, 405)
      }
      const { status, body } = await handleMCP(await json(req), { lookup, complete })
      return send(res, status, body)
    }
    if (method === 'GET' && path === '/v1/status') {
      return send(res, 200, { provider: apiKey ? provider : 'local', bot })
    }
    if (method === 'POST' && path === '/v1/chat') {
      const input = parseChat(await json(req))
      if (!apiKey) return send(res, 503)
      if (limited()) return send(res, 429)
      running++
      const controller = new AbortController()
      res.once('close', () => controller.abort())
      try {
        const reply = await ask({ ...input, apiKey, provider, model, signal: controller.signal })
        return send(res, 200, reply)
      } catch {
        return send(res, 503)
      } finally { running-- }
    }
    if (method === 'POST' && path === '/v1/reviews') {
      const { id, snapshot, liveGlucose, manual } = parseReview(await json(req), now())
      if (manual ? !connector : !bot) return send(res, 503)
      prune()
      const current = reviews.get(id)
      if (current) {
        if (current.manual !== manual || !isDeepStrictEqual(current.snapshot, snapshot) ||
            !isDeepStrictEqual(current.liveGlucose, liveGlucose)) return send(res, 409)
        return result(res, current)
      }
      if (reviews.size >= 128 || limited()) return send(res, 429)
      const expires = manual ? liveGlucose.measuredAt * 1000 + ttl : now() + ttl
      const record = { snapshot, liveGlucose, manual, status: 'pending', decision: null, expires }
      // The callback can beat the webhook's HTTP response.
      reviews.set(id, record)
      if (manual) return result(res, record)
      running++
      try {
        const accepted = await trigger({ url, key, reviewId: id })
        if (lookup(id) !== record) return send(res, 410)
        if (!accepted && record.status === 'pending') throw new Error()
        return result(res, record)
      } catch {
        if (reviews.get(id) === record) reviews.set(id, { expires: record.expires })
        return send(res, 503)
      } finally { running-- }
    }
    const prefix = '/v1/reviews/'
    if (path.startsWith(prefix) && isID(path.slice(prefix.length))) {
      const id = path.slice(prefix.length).toLowerCase()
      if (method === 'GET') return result(res, lookup(id))
      if (method === 'DELETE') {
        // Forget the snapshot immediately. A delayed POST must not restart this review.
        prune()
        if (!reviews.has(id) && reviews.size >= 128) return send(res, 429)
        reviews.set(id, { expires: now() + ttl })
        return send(res, 204)
      }
    }
    send(res, 404)
  }
  const server = createServer({ headersTimeout: 10_000, requestTimeout: 12_000 }, (req, res) => {
    route(req, res).catch(error => {
      send(res, error instanceof SyntaxError || error instanceof RangeError ? 400 : 500)
    })
  })
  server.on('close', () => { clearInterval(cleanup); reviews.clear() })
  return server
}

if (import.meta.main) {
  const host = process.env.HOST || '127.0.0.1'
  const port = Number(process.env.PORT || 8080)
  createDemoServer().listen(port, host, () => console.log('BetesBot demo listening on port ' + port))
}
