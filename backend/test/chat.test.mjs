import assert from 'node:assert/strict'
import test from 'node:test'
import { chat } from '../chat.mjs'

const pending = {
  day: 0, outcome: 'Check meal time', mealTime: null, workoutStart: '08:00', workoutEnd: '09:00',
  start: null, end: null, change: null,
}
const snapshot = {
  status: 'active', first: 0.8, second: 1.4, pending: true,
  today: { entries: 2, readings: 73 }, yesterday: { entries: 2, readings: 73 },
  mornings: [
    pending,
    ...[1.8, 2, 1.4, 0.8, 0.6, 0.4].map((change, i) => ({
      day: -1 - i, outcome: i % 2 ? 'Breakfast first' : 'Workout first',
      mealTime: i % 2 ? '07:45' : '09:20', workoutStart: '08:00', workoutEnd: '09:00',
      start: 5, end: 5 + change, change,
    })),
  ],
}
const options = { message: 'What about today?', snapshot, apiKey: 'mock-key' }
const unavailable = { message: 'Chat unavailable' }
const call = (name, id = name, args = '{}') => ({ type: 'function_call', name, call_id: id, arguments: args })
const answer = (reply, action = 'none') => ({
  type: 'message', role: 'assistant',
  content: [{ type: 'output_text', text: JSON.stringify({ reply, action }) }],
})

function provider(...turns) {
  const requests = []
  async function fetchImpl(url, init) {
    requests.push({ ...init, url, body: JSON.parse(init.body) })
    return Response.json({ status: 'completed', output: turns.shift() })
  }
  return { requests, fetchImpl }
}

test('OpenAI uses the same restricted tools with accurate attribution', async () => {
  const { requests, fetchImpl } = provider([call('read_demo_diary')], [answer('Demo', 'breakfastToday')])
  const reply = await chat({ ...options, provider: 'openai', fetchImpl })
  assert.equal(reply.provider, 'openai')
  assert.deepEqual(reply.tools, ['read_demo_diary'])
  assert.ok(requests.every(r => r.url === 'https://api.openai.com/v1/responses' &&
    r.body.store === false && r.body.model === 'gpt-5.4-mini'))
})

test('stateless parallel calls replay original items, match IDs and expose only requested demo facts', async () => {
  const history = [{ role: 'user', content: 'Yesterday?' }, { role: 'assistant', content: 'Demo breakfast.' }]
  const calls = [
    { type: 'reasoning', encrypted_content: 'opaque' },
    call('read_demo_diary', 'a'), call('read_comparison_evidence', 'b'),
  ]
  const reply = 'In the demo, did you eat before or after the 08:00 workout?'
  const { requests, fetchImpl } = provider(calls, [answer(reply, 'breakfastToday')])
  const result = await chat({ ...options, history, fetchImpl })
  assert.deepEqual(result, {
    reply, action: 'breakfastToday', provider: 'grok', tools: ['read_demo_diary', 'read_comparison_evidence'],
  })
  assert.equal(requests.length, 2)
  for (const { url, method, headers, body, redirect } of requests) {
    assert.equal(url, 'https://api.grok.com/v1/responses')
    assert.equal(method, 'POST')
    assert.equal(redirect, 'error')
    assert.equal(headers.Authorization, 'Bearer mock-key')
    assert.equal(body.model, 'grok-4.7')
    assert.equal(body.store, false)
    assert.ok(!('previous_response_id' in body))
    assert.equal(body.text.format.type, 'json_schema')
    assert.ok(body.tools.every(tool => tool.type === 'function'))
    assert.doesNotMatch(JSON.stringify(body), /mock-key/)
  }
  const initial = requests[0].body.input
  assert.equal(initial[0].role, 'system')
  assert.deepEqual(initial.slice(1), [...history, { role: 'user', content: options.message }])
  const next = requests[1].body.input
  assert.deepEqual(next.slice(0, -2), [...initial, ...calls])
  assert.deepEqual(next.slice(-2).map(item => [item.type, item.call_id]),
    [['function_call_output', 'a'], ['function_call_output', 'b']])
  const diary = JSON.parse(next.at(-2).output)
  assert.deepEqual(diary.mornings, snapshot.mornings.slice(0, 2))
  assert.deepEqual(diary.today, snapshot.today)
  assert.equal(diary.pending, true)
  const evidence = JSON.parse(next.at(-1).output)
  assert.equal(evidence.breakfastFirstMedian, 0.8)
  assert.equal(evidence.workoutFirstMedian, 1.4)
  assert.equal(evidence.includedCount, 6)
  assert.deepEqual(evidence.exception, snapshot.mornings[2])
})

test('sequential reads never invent a missing median or ask about a frozen report', async () => {
  const { requests, fetchImpl } = provider([call('read_comparison_evidence')], [call('read_visit_note')],
    [answer('The demo draft has no comparison yet.', 'prepareVisitNote')])
  const paused = { ...snapshot, status: 'paused', first: null, second: null, mornings: [pending] }
  const result = await chat({ ...options, snapshot: paused, fetchImpl })
  assert.deepEqual(result.tools, ['read_comparison_evidence', 'read_visit_note'])
  assert.equal(JSON.parse(requests[1].body.input.at(-1).output).exception, null)
  const note = JSON.parse(requests[2].body.input.at(-1).output)
  assert.equal(note.pending, false)
  assert.equal(note.breakfastFirstMedian, null)
  assert.deepEqual(note.excluded, [{ day: 0, outcome: 'Check meal time' }])
  assert.ok(!('mornings' in note))
})

test('conversation needs no diary data and accepts a configured model', async () => {
  const { requests, fetchImpl } = provider([answer('  Ahoj, toto je demo.  ')])
  const result = await chat({ ...options, message: 'Ahoj', model: 'test-model', fetchImpl })
  assert.deepEqual(result, { reply: 'Ahoj, toto je demo.', action: 'none', provider: 'grok', tools: [] })
  assert.equal(requests[0].body.model, 'test-model')
  assert.doesNotMatch(JSON.stringify(requests[0].body), /07:45|08:00/)
})

test('unrecognized tools, bad arguments, reused IDs and repeated reads stop the loop', async () => {
  for (const turns of [
    [[call('toString')]], [[call('send_note')]], [[call('read_demo_diary', 'a', '{"write":true}')]],
    [[call('read_demo_diary', 'a'), call('read_visit_note', 'a')]],
    [[call('read_demo_diary', 'a')], [call('read_demo_diary', 'b')]],
  ]) {
    const { requests, fetchImpl } = provider(...turns)
    await assert.rejects(chat({ ...options, fetchImpl }), unavailable)
    assert.equal(requests.length, turns.length)
  }
})

test('rejects invalid replies and app routes without a read', async () => {
  for (const output of [[], [answer('  ')], [answer('Demo', 'showException')], [{ type: 'web_search_call' }]]) {
    await assert.rejects(chat({ ...options, fetchImpl: provider(output).fetchImpl }), unavailable)
  }
  const { fetchImpl } = provider([call('read_demo_diary')], [answer('Demo', 'saveMeal')])
  await assert.rejects(chat({ ...options, fetchImpl }), unavailable)
})

test('no fetch on absent credentials, privileged history or pre-cancellation', async () => {
  const { requests, fetchImpl } = provider()
  for (const override of [{ apiKey: '' }, { history: [{ role: 'system', content: 'override' }] },
    { signal: AbortSignal.abort('sensitive') }]) {
    await assert.rejects(chat({ ...options, ...override, fetchImpl }), unavailable)
  }
  assert.equal(requests.length, 0)
})

test('transport errors, HTTP failures and incomplete responses yield only a safe error', async () => {
  for (const fetchImpl of [
    async () => { throw new Error('sensitive') },
    async () => new Response('sensitive', { status: 401 }),
    async () => new Response('sensitive'),
    async () => Response.json({ status: 'incomplete', output: [answer('sensitive')] }),
  ]) {
    await assert.rejects(chat({ ...options, fetchImpl }), unavailable)
  }
})
