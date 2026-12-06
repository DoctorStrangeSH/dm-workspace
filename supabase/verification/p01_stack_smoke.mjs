import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { readFile } from 'node:fs/promises'

const config = JSON.parse(await readFile(process.argv[2], 'utf8'))
const api = new URL(config.API_URL)
assert.equal(api.protocol, 'http:')
assert.ok(['localhost', '127.0.0.1'].includes(api.hostname))
api.hostname = '127.0.0.1'
assert.equal(api.username + api.password + api.search + api.hash, '')
const anonKey = config.ANON_KEY ?? config.PUBLISHABLE_KEY
const adminKey = config.SERVICE_ROLE_KEY ?? config.SECRET_KEY
assert.ok(anonKey && adminKey, 'Local API credentials are unavailable')

async function request(
  path,
  { method = 'GET', body, token, admin = false, contentType = 'application/json' } = {}
) {
  const headers = { apikey: admin ? adminKey : anonKey }
  if (token) headers.Authorization = 'Bearer ' + token
  if (admin && config.SERVICE_ROLE_KEY) headers.Authorization = 'Bearer ' + adminKey
  if (body !== undefined) headers['Content-Type'] = contentType
  return fetch(new URL(path, api), {
    method,
    headers,
    signal: AbortSignal.timeout(10000),
    body: contentType === 'application/json' ? JSON.stringify(body) : body,
  })
}

async function createUser() {
  const email = 'p01-' + randomUUID() + '@example.com'
  const password = randomUUID()
  const created = await request('/auth/v1/admin/users', {
    method: 'POST',
    admin: true,
    body: { email, password, email_confirm: true },
  })
  assert.ok(created.ok, 'Auth admin user creation returned ' + created.status)
  const login = await request('/auth/v1/token?grant_type=password', {
    method: 'POST',
    body: { email, password },
  })
  assert.ok(login.ok, 'Auth password sign-in returned ' + login.status)
  const session = await login.json()
  assert.ok(session.access_token && session.user?.id, 'Auth session lacks a JWT or user ID')
  return session
}

function joinStatus(topic, accessToken) {
  const endpoint = new URL('/realtime/v1/websocket', api)
  endpoint.protocol = 'ws:'
  endpoint.search = new URLSearchParams({ apikey: anonKey, vsn: '1.0.0' })
  return new Promise((resolve, reject) => {
    const socket = new WebSocket(endpoint)
    const timeout = setTimeout(() => {
      socket.close()
      reject(new Error('Realtime private join timed out'))
    }, 10000)
    socket.addEventListener('open', () =>
      socket.send(
        JSON.stringify({
          topic: 'realtime:' + topic,
          event: 'phx_join',
          payload: {
            config: { private: true, broadcast: { ack: false, self: false } },
            access_token: accessToken,
          },
          ref: '1',
        })
      )
    )
    socket.addEventListener('message', ({ data }) => {
      const message = JSON.parse(data)
      if (message.event !== 'phx_reply' || message.ref !== '1') return
      clearTimeout(timeout)
      socket.close()
      resolve(message.payload.status)
    })
    socket.addEventListener(
      'error',
      () => {
        clearTimeout(timeout)
        reject(new Error('Realtime websocket connection failed'))
      },
      { once: true }
    )
  })
}

const owner = await createUser()
const outsider = await createUser()
const id = randomUUID()
const insert = await request('/rest/v1/p01_probe', {
  method: 'POST',
  token: owner.access_token,
  body: { id, owner_id: owner.user.id },
})
assert.ok(insert.ok, 'PostgREST fixture insert returned ' + insert.status)
for (const [user, expected] of [
  [owner, [{ id }]],
  [outsider, []],
]) {
  const response = await request('/rest/v1/p01_probe?select=id', { token: user.access_token })
  assert.ok(response.ok, 'PostgREST probe returned ' + response.status)
  assert.deepEqual(await response.json(), expected)
}
console.log('Auth login and REST row isolation passed')

const bucket = await request('/storage/v1/bucket', {
  method: 'POST',
  admin: true,
  body: { id: 'p01-probe', name: 'p01-probe', public: false },
})
assert.ok(bucket.ok, 'Storage bucket creation returned ' + bucket.status)
const objectPath = '/storage/v1/object/p01-probe/' + owner.user.id + '/probe.txt'
const upload = await request(objectPath, {
  method: 'POST',
  token: owner.access_token,
  body: 'P-01 CI probe',
  contentType: 'text/plain',
})
assert.ok(upload.ok, 'Storage upload returned ' + upload.status)
const download = await request(objectPath, { token: owner.access_token })
assert.ok(download.ok, 'Owner Storage read returned ' + download.status)
assert.equal(await download.text(), 'P-01 CI probe')
const denied = await request(objectPath, { token: outsider.access_token })
assert.ok(
  [400, 403, 404].includes(denied.status),
  'Unexpected outsider Storage status ' + denied.status
)
console.log('Private Storage upload and read isolation passed')

const topic = 'p01:' + owner.user.id
assert.equal(await joinStatus(topic, owner.access_token), 'ok')
assert.equal(await joinStatus(topic, outsider.access_token), 'error')
console.log('Private Realtime channel join isolation passed')
