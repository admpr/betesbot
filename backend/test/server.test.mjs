import test from 'node:test'
import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { once } from 'node:events'
import { createDemoServer } from '../server.mjs'

const phone = randomUUID()
const mcp = randomUUID()
const credentials = { DEMO_TOKEN: phone, MCP_TOKEN: mcp, XAI_API_KEY: 'synthetic',
  GROK_BOT_WEBHOOK_KEY: 'webhook', GROK_BOT_WEBHOOK_URL: 'https://test.invalid' }
const snapshot = {
  status: 'active', first: 0.8, second: 1.4, pending: true,
  mornings: [{ day: 0, outcome: 'Check meal time', mealTime: null,
    workoutStart: '08:00', workoutEnd: '09:00', start: null, end: null, change: null }],
  today: { entries: 2, readings: 73 }, yesterday: { entries: 2, readings: 73 },
}
const question = { mode: 'demo', message: 'What is missing?', snapshot }
async function setup(t, overrides = {}) {
  const server = createDemoServer({ env: credentials, ...overrides })
  server.listen(0, '127.0.0.1')
  await once(server, 'listening')
  t.after(() => server.close())
  const origin = 'http://127.0.0.1:' + server.address().port
  return (path, body, token = phone, method = body ? 'POST' : 'GET') => fetch(origin + path, {
    method,
    headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + token },
    body: body && JSON.stringify(body),
  })
}

test('health is public, tokens have separate roles, missing providers are explicit', async t => {
  const call = await setup(t, { env: { DEMO_TOKEN: phone, MCP_TOKEN: mcp } })
  assert.equal((await call('/healthz', null, '')).status, 200)
  assert.equal((await call('/v1/status', null, mcp)).status, 401)
  assert.equal((await call('/mcp', {})).status, 401)
  assert.deepEqual(await (await call('/v1/status')).json(), { provider: 'local', bot: false })
  assert.equal((await call('/v1/chat', question)).status, 503)
  assert.equal((await call('/v1/reviews', { mode: 'demo', reviewId: randomUUID(), snapshot })).status, 503)
  assert.throws(() => createDemoServer({ env: { DEMO_TOKEN: phone, MCP_TOKEN: phone } }))
})

test('only strict demo summaries pass to chat and provider errors stay private', async t => {
  let calls = 0
  const reply = { provider: 'grok', reply: 'When did you eat?', action: 'breakfastToday', tools: ['read_demo_diary'] }
  const call = await setup(t, { ask: async input => {
    calls++
    assert.deepEqual(input.snapshot, snapshot)
    if (calls > 1) throw Error('provider details')
    return reply
  } })
  for (const body of [
    { ...question, mode: 'personal' }, { ...question, history: [{ role: 'system', content: 'Test' }] },
    { ...question, snapshot: { ...snapshot, notes: 'test' } },
    { ...question, snapshot: { ...snapshot, month: { patient: 'test' } } },
    { ...question, snapshot: { ...snapshot, mornings: [{ ...snapshot.mornings[0], source: 'test' }] } },
  ]) assert.equal((await call('/v1/chat', body)).status, 400)
  assert.equal(calls, 0)
  assert.deepEqual(await (await call('/v1/chat', question)).json(), reply)
  const failed = await call('/v1/chat', question)
  assert.equal(failed.status, 503)
  assert.equal(await failed.text(), '')
})

test('webhook starts once, only MCP completes, stale callbacks and cancelled IDs fail', async t => {
  let time = 0, sent = 0
  const call = await setup(t, { now: () => time, trigger: async args => {
    assert.equal(args.snapshot, undefined)
    sent++
    return true
  } })
  const reviewId = randomUUID().toUpperCase()
  const path = '/v1/reviews/' + reviewId
  const request = { mode: 'demo', reviewId, snapshot }
  const submit = async decision => (await (await call('/mcp', { jsonrpc: '2.0', id: 1, method: 'tools/call',
    params: { name: 'submit_review', arguments: { reviewId, decision } } }, mcp)).json()).result
  for (let i = 0; i < 2; i++) {
    assert.equal((await (await call('/v1/reviews', request)).json()).status, 'pending')
  }
  assert.equal(sent, 1)
  assert.equal((await submit('update')).isError, true)
  assert.equal((await submit('ask')).isError, false)
  assert.equal((await submit('ask')).isError, true)
  assert.deepEqual(await (await call(path)).json(), { provider: 'grok-bot', status: 'complete', decision: 'ask' })
  assert.equal((await call(path, null, phone, 'DELETE')).status, 204)
  assert.equal((await call(path)).status, 404)
  assert.equal((await call('/v1/reviews', request)).status, 409)
  time += 301_000
  assert.equal((await call('/v1/reviews', request)).status, 200)
  time += 301_000
  assert.equal((await submit('ask')).isError, true)
  assert.equal((await call(path)).status, 404)
})
