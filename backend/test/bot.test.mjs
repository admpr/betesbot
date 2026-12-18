import assert from 'node:assert/strict'
import test from 'node:test'
import { handleMCP, triggerBot } from '../bot.mjs'

const reviewId = 'c688deeb-cff3-4f07-87a3-e270e6a534fa'
const webhook = { url: 'https://bot.example.invalid/run', key: 'dummy-key', reviewId }
const request = (method, params) => ({ jsonrpc: '2.0', id: 0, method, params })
const call = (name, args) => request('tools/call', { name, arguments: args })
const read = args => call('get_breakfast_comparison', args)
const submit = args => call('submit_review', args)

test('negotiates initialization versions, falls back to the newest supported version and pings', async () => {
  for (const protocolVersion of ['2025-03-26', '2025-06-18', '2025-11-25', 'unknown']) {
    const { status, body } = await handleMCP(request('initialize', {
      protocolVersion, capabilities: {}, clientInfo: { name: 'fixture', version: '1' },
    }), {})
    assert.equal(status, 200)
    assert.equal(body.result.protocolVersion, protocolVersion === 'unknown' ? '2025-11-25' : protocolVersion)
    assert.deepEqual(body.result.capabilities, { tools: {} })
    assert.ok(body.result.serverInfo.name)
  }
  assert.deepEqual(await handleMCP({ ...request('ping'), id: 'check' }, {}), {
    status: 200, body: { jsonrpc: '2.0', id: 'check', result: {} },
  })
})

test('notifications have no response body or side effects, even with a tool payload', async t => {
  const complete = t.mock.fn()
  for (const message of [request('notifications/initialized'), submit({ reviewId, decision: 'ask' })]) {
    delete message.id
    assert.deepEqual(await handleMCP(message, { complete }), { status: 202, body: null })
  }
  assert.equal(complete.mock.callCount(), 0)
})

test('rejects batches, malformed requests, unknown methods and unlisted tools', async () => {
  for (const message of [null, [request('ping')], {}, { ...request('ping'), id: null }]) {
    const { status, body } = await handleMCP(message, {})
    assert.equal(status, 400)
    assert.equal(body.error.code, -32600)
  }
  assert.equal((await handleMCP(request('reviews/list'), {})).body.error.code, -32601)
  for (const message of [request('initialize', {}), request('tools/call', []), call('list_reviews', {}), read(null)]) {
    assert.equal((await handleMCP(message, {})).body.error.code, -32602)
  }
})

test('advertises only the two closed schemas', async () => {
  const { body } = await handleMCP(request('tools/list'), {})
  const tools = body.result.tools
  assert.deepEqual(tools.map(tool => tool.name), ['get_breakfast_comparison', 'submit_review'])
  assert.deepEqual(tools[0].inputSchema.required, ['reviewId'])
  assert.deepEqual(tools[1].inputSchema.required, ['reviewId', 'decision'])
  assert.deepEqual(tools[1].inputSchema.properties.decision.enum, ['ask', 'wait', 'update'])
  for (const { inputSchema } of tools) {
    assert.equal(inputSchema.additionalProperties, false)
    assert.equal(inputSchema.properties.reviewId.format, 'uuid')
  }
})

test('only returns the requested fictional comparison and its review status', async t => {
  const morning = {
    day: 0, outcome: 'Check meal time', mealTime: null, workoutStart: '08:00',
    workoutEnd: '09:00', start: null, end: null, change: null,
  }
  const snapshot = {
    status: 'active', first: 1.4, second: null, pending: true, mornings: [morning],
    today: { entries: 2, readings: 10 }, yesterday: { entries: 0, readings: 0 },
  }
  const lookup = t.mock.fn(() => ({
    status: 'pending', metadata: 'hidden',
    snapshot: { ...snapshot, notes: 'hidden', mornings: [{ ...morning, id: 'hidden' }] },
  }))
  const { body } = await handleMCP(read({ reviewId }), { lookup })
  assert.deepEqual(lookup.mock.calls[0].arguments, [reviewId])
  assert.deepEqual(JSON.parse(body.result.content[0].text), { status: 'pending', snapshot })
})

test('invalid IDs, extra fields and free text never reach the store', async t => {
  const store = { lookup: t.mock.fn(), complete: t.mock.fn() }
  for (const message of [
    read({}), read({ reviewId: '*' }), read({ reviewId: [reviewId] }), read({ reviewId, user: 'extra' }),
    submit({ reviewId }), submit({ reviewId: 'other', decision: 'ask' }),
    submit({ reviewId, decision: 'ask', note: 'extra' }), submit({ reviewId, decision: 'free text' }),
  ]) {
    assert.equal((await handleMCP(message, store)).body.result.isError, true)
  }
  assert.equal(store.lookup.mock.callCount(), 0)
  assert.equal(store.complete.mock.callCount(), 0)
})

test('the store decides whether a submission succeeded, including on replay', async t => {
  for (const decision of ['ask', 'wait', 'update']) {
    const complete = t.mock.fn(() => true)
    const { body } = await handleMCP(submit({ reviewId, decision }), { complete })
    assert.deepEqual(complete.mock.calls[0].arguments, [reviewId, decision])
    assert.deepEqual(JSON.parse(body.result.content[0].text), { status: 'complete' })
  }
  const store = { lookup: () => null, complete: () => false }
  for (const message of [read({ reviewId }), submit({ reviewId, decision: 'ask' })]) {
    assert.equal((await handleMCP(message, store)).body.result.isError, true)
  }
  const error = await handleMCP(read({ reviewId }), { lookup() { throw new Error('private') } })
  assert.equal(error.body.error.code, -32603)
  assert.doesNotMatch(JSON.stringify(error), /private/)
})

test('webhook sends only the demo marker and opaque ID, with redirects disabled', async t => {
  const signal = new AbortController().signal
  const fetchImpl = t.mock.fn(async () => new Response('accepted'))
  assert.equal(await triggerBot({ ...webhook, fetchImpl, signal, snapshot: { pending: true } }), true)
  assert.equal(fetchImpl.mock.callCount(), 1)
  const [url, options] = fetchImpl.mock.calls[0].arguments
  assert.equal(url, webhook.url)
  assert.equal(options.method, 'POST')
  assert.deepEqual(options.headers, { Authorization: 'Bearer dummy-key', 'Content-Type': 'application/json' })
  assert.equal(options.redirect, 'error')
  assert.equal(options.signal, signal)
  assert.deepEqual(JSON.parse(options.body), { demo: true, reviewId })
})

test('only HTTP 200 confirms webhook acceptance and failures stay private', async () => {
  for (const status of [201, 202, 204, 301, 401, 500]) {
    const fetchImpl = async () => new Response(null, { status })
    assert.equal(await triggerBot({ ...webhook, fetchImpl }), false)
  }
  const fetchImpl = async () => { throw new Error('private') }
  assert.equal(await triggerBot({ ...webhook, fetchImpl }), false)
})

test('invalid configuration, bad IDs and cancellation prevent dispatch', async t => {
  const fetchImpl = t.mock.fn()
  for (const override of [
    { url: 'http://bot.example.invalid' }, { url: 'invalid' }, { url: 'https://user@bot.example.invalid' },
    { key: '' }, { key: 'dummy\r\nheader' }, { reviewId: 'invalid' }, { signal: AbortSignal.abort() },
  ]) {
    assert.equal(await triggerBot({ ...webhook, ...override, fetchImpl }), false)
  }
  assert.equal(fetchImpl.mock.callCount(), 0)
})
