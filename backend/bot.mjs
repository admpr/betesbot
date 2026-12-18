import { isID } from './schema.mjs'

// Streamable HTTP revisions that negotiate via initialize, newest first.
export const MCP_VERSIONS = Object.freeze(['2025-11-25', '2025-06-18', '2025-03-26'])

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value)
const decisions = ['ask', 'wait', 'update']
const reviewIdSchema = { type: 'string', format: 'uuid', description: 'Exact reviewId from the demo webhook.' }
const tools = [
  {
    name: 'get_breakfast_comparison',
    description: 'Read one fictional review. Optional liveGlucose is REAL, separately shared by the presenter, measuredAt is Unix seconds. Keep private. Never use it to decide the fictional review, give medical advice or contact anyone.',
    inputSchema: {
      type: 'object',
      properties: { reviewId: reviewIdSchema },
      required: ['reviewId'],
      additionalProperties: false,
    },
    annotations: { readOnlyHint: true, openWorldHint: false },
  },
  {
    name: 'submit_review',
    description: 'Complete one pending demo review with a decision. This never edits the diary.',
    inputSchema: {
      type: 'object',
      properties: { reviewId: reviewIdSchema, decision: { type: 'string', enum: decisions } },
      required: ['reviewId', 'decision'],
      additionalProperties: false,
    },
    annotations: { readOnlyHint: false, destructiveHint: false, openWorldHint: false },
  },
]

// Keep store metadata and any future diary fields out of tool results.
const reviewFields = [
  'status', 'snapshot', 'first', 'second', 'pending', 'mornings', 'day', 'outcome',
  'mealTime', 'workoutStart', 'workoutEnd', 'start', 'end', 'change',
  'today', 'yesterday', 'entries', 'readings',
]

function rpcError(id, code, message, status = 200) {
  return { status, body: { jsonrpc: '2.0', id, error: { code, message } } }
}

function toolResult(text, isError = false) {
  return { content: [{ type: 'text', text }], isError }
}

export async function handleMCP(body, { lookup, complete }) {
  if (!isObject(body) || body.jsonrpc !== '2.0' || typeof body.method !== 'string' || !body.method ||
      ('id' in body && typeof body.id !== 'string' && !Number.isSafeInteger(body.id))) {
    return rpcError(null, -32600, 'Invalid request', 400)
  }
  const { id, method, params = {} } = body
  // Notifications (including notifications/initialized) never execute tools.
  if (id === undefined) return { status: 202, body: null }

  const result = value => ({ status: 200, body: { jsonrpc: '2.0', id, result: value } })
  if (!isObject(params)) return rpcError(id, -32602, 'Invalid params')
  switch (method) {
    case 'initialize':
      if (typeof params.protocolVersion !== 'string') return rpcError(id, -32602, 'Missing protocolVersion')
      return result({
        protocolVersion: MCP_VERSIONS.includes(params.protocolVersion) ? params.protocolVersion : MCP_VERSIONS[0],
        capabilities: { tools: {} },
        serverInfo: { name: 'betesbot-demo', version: '1.0.0' },
      })
    case 'ping':
      return result({})
    case 'tools/list':
      return result({ tools })
    case 'tools/call': {
      const { name, arguments: args } = params
      const tool = tools.find(item => item.name === name)
      if (!tool) return rpcError(id, -32602, 'Unknown tool')
      if (!isObject(args)) return rpcError(id, -32602, 'Expected tool arguments')
      const { required } = tool.inputSchema
      if (Object.keys(args).length !== required.length || !required.every(key => Object.hasOwn(args, key)) ||
          !isID(args.reviewId) ||
          (name === 'submit_review' && !decisions.includes(args.decision))) {
        return result(toolResult('Use exactly the required arguments from the tool schema.', true))
      }

      try {
        if (name === 'get_breakfast_comparison') {
          const review = lookup(args.reviewId)
          if (review) {
            const { status, snapshot } = review
            const output = JSON.parse(JSON.stringify({ status, snapshot }, reviewFields))
            if (status === 'pending' && review.liveGlucose) {
              const { source, mmolL, measuredAt, trend } = review.liveGlucose
              output.liveGlucose = { source, mmolL, measuredAt, trend }
            }
            return result(toolResult(JSON.stringify(output)))
          }
        } else if (complete(args.reviewId, args.decision) === true) {
          return result(toolResult('{"status":"complete"}'))
        }
        return result(toolResult('Review unavailable. Stop processing this ID.', true))
      } catch {
        return rpcError(id, -32603, 'Review store error')
      }
    }
    default:
      return rpcError(id, -32601, 'Method not found')
  }
}

// Only server configuration supplies url and key. Never forward a snapshot here.
export async function triggerBot({ url, key, reviewId, fetchImpl = fetch, signal = AbortSignal.timeout(10_000) }) {
  if (!isID(reviewId) || typeof key !== 'string' || !/^[!-~]+$/.test(key) || signal.aborted) return false
  if (typeof url !== 'string' || !/^https:\/\//i.test(url) || /[\s\\]/.test(url)) return false
  const endpoint = URL.parse(url)
  if (!endpoint || endpoint.username || endpoint.password || endpoint.hash) return false
  try {
    const response = await fetchImpl(endpoint.href, {
      method: 'POST',
      headers: { Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ demo: true, reviewId }),
      redirect: 'error',
      signal,
    })
    await response.body?.cancel()
    return response.status === 200 && !response.redirected
  } catch {
    // Transport errors may contain the webhook URL. Keep them out of responses and logs.
    return false
  }
}
