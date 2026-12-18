// Deliberately separate from the phone's diary archive. Reject extra fields,
// even on nested objects, so a change to the diary cannot expand this payload.
const outcomes = new Set([
  'Breakfast first', 'Workout first', 'Check meal time', 'Meal time unknown',
  'No workout recorded', 'Overlapping or multiple events', 'Incomplete glucose history', 'Different portion'
])
const clock = /^(?:[01]\d|2[0-3]):[0-5]\d$/
const idPattern = /^[a-f\d]{8}-(?:[a-f\d]{4}-){3}[a-f\d]{12}$/i
export const isID = id => typeof id === 'string' && idPattern.test(id)
export function requireValid(condition) {
  if (!condition) throw new RangeError('Invalid demo request')
}
function fields(o, keys) {
  requireValid(o && typeof o === 'object' && !Array.isArray(o) && Object.keys(o).every(k => keys.includes(k)))
}
function number(n, min, max) {
  return Number.isFinite(n) && n >= min && n <= max
}
function optionalNumber(n, min, max) {
  requireValid(n == null || number(n, min, max))
}
function snapshot(s) {
  fields(s, ['status', 'first', 'second', 'pending', 'mornings', 'today', 'yesterday', 'month'])
  if (s.month != null) {
    const keys = ['meals', 'carbs', 'workouts', 'minutes', 'injectionLogs', 'readings']
    fields(s.month, keys)
    for (const key of keys) requireValid(Number.isInteger(s.month[key]) && number(s.month[key], 0, 1000000))
  }
  requireValid(['active', 'paused', 'stopped', 'none'].includes(s.status) && typeof s.pending === 'boolean')
  optionalNumber(s.first, -100, 100)
  optionalNumber(s.second, -100, 100)
  for (const counts of [s.today, s.yesterday]) {
    fields(counts, ['entries', 'readings'])
    for (const n of [counts.entries, counts.readings]) requireValid(Number.isInteger(n) && number(n, 0, 100000))
  }
  requireValid(Array.isArray(s.mornings) && s.mornings.length <= 14)
  for (const m of s.mornings) {
    fields(m, ['day', 'outcome', 'mealTime', 'workoutStart', 'workoutEnd', 'start', 'end', 'change'])
    requireValid(Number.isInteger(m.day) && number(m.day, -365, 0) && outcomes.has(m.outcome))
    for (const t of [m.mealTime, m.workoutStart, m.workoutEnd]) {
      requireValid(t == null || (typeof t === 'string' && clock.test(t)))
    }
    optionalNumber(m.start, 0, 100)
    optionalNumber(m.end, 0, 100)
    optionalNumber(m.change, -100, 100)
  }
  return s
}
const validText = (t, max) => typeof t === 'string' && t.trim().length > 0 && t.length <= max
export function parseChat(body) {
  fields(body, ['mode', 'message', 'history', 'snapshot'])
  requireValid(body.mode === 'demo' && validText(body.message, 1200))
  const history = body.history ?? []
  requireValid(Array.isArray(history) && history.length <= 8)
  for (const turn of history) {
    fields(turn, ['role', 'content'])
    requireValid(['user', 'assistant'].includes(turn.role) && validText(turn.content, 3200))
  }
  return { message: body.message.trim(), history, snapshot: snapshot(body.snapshot) }
}
export function parseReview(body, now = Date.now()) {
  fields(body, ['mode', 'reviewId', 'snapshot', 'liveGlucose', 'manual'])
  requireValid(body.mode === 'demo' && isID(body.reviewId))
  const data = snapshot(body.snapshot)
  requireValid(data.status === 'active')
  // Keep the real measurement outside the fictional snapshot and all chat schemas.
  const live = body.liveGlucose
  if (live !== undefined) {
    fields(live, ['source', 'mmolL', 'measuredAt', 'trend'])
    requireValid(live.source === 'LibreLinkUp' && number(live.mmolL, 2.2, 27.8))
    requireValid(Number.isSafeInteger(live.measuredAt) && live.measuredAt * 1000 <= now &&
      now - live.measuredAt * 1000 < 300_000)
    requireValid(live.trend == null || ['Falling quickly', 'Falling', 'Steady', 'Rising', 'Rising quickly'].includes(live.trend))
  }
  requireValid(body.manual === undefined || (body.manual === true && live !== undefined))
  return { id: body.reviewId.toLowerCase(), snapshot: data, liveGlucose: live, manual: body.manual === true }
}
