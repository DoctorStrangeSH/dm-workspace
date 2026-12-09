import assert from 'node:assert/strict'
import { spawn } from 'node:child_process'
import { randomUUID } from 'node:crypto'
import { readFile } from 'node:fs/promises'
import net from 'node:net'
import { resolve } from 'node:path'
import { setTimeout as sleep } from 'node:timers/promises'
import { chromium, expect } from '@playwright/test'
import { createClient } from '@supabase/supabase-js'

const config = JSON.parse(await readFile(process.argv[2], 'utf8'))
const api = new URL(config.API_URL)
assert.equal(api.protocol, 'http:')
assert.ok(['localhost', '127.0.0.1'].includes(api.hostname))
assert.equal(api.username + api.password + api.search + api.hash, '')
const anonKey = config.ANON_KEY ?? config.PUBLISHABLE_KEY
const adminKey = config.SERVICE_ROLE_KEY ?? config.SECRET_KEY
assert.ok(anonKey && adminKey, 'Local Supabase keys missing')
const admin = createClient(api.href, adminKey, { auth: { persistSession: false } })
async function dataOf(label, operation) {
  const { data, error } = await operation
  if (error) throw new Error(label + ': ' + error.message)
  return data
}
async function createUser() {
  const email = 'reveal-' + randomUUID() + '@example.com'
  const password = randomUUID()
  const { user } = await dataOf(
    'Create local test account',
    admin.auth.admin.createUser({ email, password, email_confirm: true })
  )
  return { email, password, id: user.id }
}
const dm = await createUser()
const player = await createUser()
const [campaign, scene, handout] = [randomUUID(), randomUUID(), randomUUID()]
const sceneName = 'Зал печати'
const imageTitle = 'Печать герцога'
const clue = 'Письмо с печатью спрятано под третьей доской.'
const hiddenPreparation = 'Скрытый план мастера: не показывать игроку'
const png = Buffer.from(
  'iVBORw0KGgoAAAANSUhEUgAAABgAAAAYCAIAAABvFaqvAAAArElEQVR42mP89ng7AzUAEwOVwOAziAWPnJNRDprIvnNTcClmxBXYTkY5oSJsaIKr3/zCZRYWgyAOQTYlulFzaf11uFlYnYY9jDBNiW7UxJTCZxCaj+BuQTMLM/iYCIYLHOA3C1/0IwcN+ekIqynIjiLKIDxuwWUWE0mq8djBREzQEuNSJrQcAElvWM1CS5ZoaZIJMzdhNQu/KTi9hmkWWhahb6alcjEyWmbDAQCu9oGNBUQFHQAAAABJRU5ErkJggg==',
  'base64'
)
const storagePath = campaign + '/' + randomUUID() + '.png'
await dataOf(
  'Create test campaign',
  admin
    .from('campaigns')
    .insert({ id: campaign, name: 'Проверка раскрытия сцены', owner_id: dm.id })
)
await dataOf(
  'Add test members',
  admin.from('campaign_members').upsert(
    [
      { campaign_id: campaign, user_id: dm.id, role: 'dm' },
      { campaign_id: campaign, user_id: player.id, role: 'player' },
    ],
    { onConflict: 'campaign_id,user_id' }
  )
)
await dataOf(
  'Create scene',
  admin.from('scenes').insert({ id: scene, campaign_id: campaign, name: sceneName })
)
await dataOf(
  'Upload local PNG',
  admin.storage.from('handouts').upload(storagePath, png, { contentType: 'image/png' })
)
await dataOf(
  'Add hidden handout',
  admin.from('handouts').insert({
    id: handout,
    campaign_id: campaign,
    name: imageTitle,
    image_url: storagePath,
    is_visible: false,
  })
)
await dataOf(
  'Add private preparation log',
  admin.from('session_logs').insert({
    campaign_id: campaign,
    actor_id: dm.id,
    event_type: 'handout_create',
    description: hiddenPreparation,
  })
)

const port = await new Promise((ok, reject) => {
  const socket = net.createServer()
  socket.once('error', reject)
  socket.listen(0, '127.0.0.1', () => {
    const { port } = socket.address()
    socket.close((error) => (error ? reject(error) : ok(port)))
  })
})
const origin = 'http://127.0.0.1:' + port
const route = '/campaign/' + campaign + '/scenes/' + scene
const app = spawn(
  process.execPath,
  [
    resolve('node_modules/next/dist/bin/next'),
    'dev',
    '--hostname',
    '127.0.0.1',
    '--port',
    String(port),
  ],
  {
    env: {
      ...process.env,
      NEXT_TELEMETRY_DISABLED: '1',
      NEXT_PUBLIC_SUPABASE_URL: api.origin,
      NEXT_PUBLIC_SUPABASE_ANON_KEY: anonKey,
    },
    stdio: ['ignore', 'inherit', 'inherit'],
  }
)
let browser
try {
  const readyBy = Date.now() + 120000
  while (true) {
    if (app.exitCode !== null || Date.now() > readyBy)
      throw new Error('Local Next app failed to start')
    const response = await fetch(origin + '/login', { signal: AbortSignal.timeout(10000) }).catch(
      () => null
    )
    if (response?.ok) break
    await sleep(500)
  }
  browser = await chromium.launch({
    executablePath: process.env.PLAYWRIGHT_CHROMIUM_EXECUTABLE || undefined,
  })
  async function signIn(user, viewport) {
    const context = await browser.newContext({ viewport, locale: 'ru-RU' })
    await context.addCookies([{ name: 'dm-lang', value: 'ru', url: origin }])
    const page = await context.newPage()
    page.setDefaultTimeout(20000)
    let subscribed = false
    page.on('websocket', (socket) => {
      socket.on('framereceived', ({ payload }) => {
        try {
          const message = JSON.parse(String(payload))
          const [topic, event, result] = Array.isArray(message)
            ? message.slice(2)
            : [message.topic, message.event, message.payload]
          if (
            topic === 'realtime:handouts-visible:' + campaign &&
            event === 'phx_reply' &&
            result?.status === 'ok'
          ) {
            subscribed = true
          }
        } catch {
          /* Realtime can receive non-JSON frames. */
        }
      })
    })
    await page.goto(origin + '/login?next=' + encodeURIComponent(route))
    await page.locator('input[type=email]').fill(user.email)
    await page.locator('input[type=password]').fill(user.password)
    await page.getByRole('button', { name: 'Войти', exact: true }).click()
    await page.waitForURL(origin + route, { timeout: 90000 })
    await expect(page.getByText(sceneName, { exact: true }).first()).toBeVisible({ timeout: 90000 })
    return { page, context, subscribed: () => subscribed }
  }
  const master = await signIn(dm, { width: 1440, height: 900 })
  const guest = await signIn(player, { width: 390, height: 844 })
  const journal = guest.page.getByRole('button', { name: 'Записи сессии' })
  const reveal = guest.page.getByRole('button', { name: 'Раскрыть сцену', exact: true })
  await expect(reveal).toHaveCount(0)
  assert.equal(
    (await guest.context.request.get(origin + '/api/handouts/' + handout + '/image')).status(),
    404
  )
  await journal.click()
  const panel = guest.page
    .locator('aside')
    .filter({ has: guest.page.getByRole('heading', { name: 'Записи сессии' }) })
  await expect(panel).toBeVisible()
  await expect(panel.getByText(hiddenPreparation)).toHaveCount(0)
  await panel.getByRole('button', { name: 'Закрыть' }).click()
  await expect.poll(guest.subscribed, { timeout: 20000 }).toBe(true)
  console.log('Before reveal: player channel ready, image and preparation hidden')

  await master.page.getByRole('button', { name: 'Раскрыть сцену', exact: true }).click()
  const dialog = master.page.getByRole('dialog', { name: 'Раскрыть сцену' })
  await dialog.getByLabel('Иллюстрация для игроков').selectOption(handout)
  await dialog.getByLabel('Публичная зацепка для журнала').fill(clue)
  await dialog.getByRole('button', { name: 'Показать партии и записать в журнал' }).click()
  await expect(dialog).toHaveCount(0)
  const image = guest.page.getByRole('img', { name: imageTitle, exact: true })
  await expect(image).toBeVisible({ timeout: 20000 })
  await expect.poll(() => image.evaluate((img) => img.complete && img.naturalWidth > 0)).toBe(true)
  await image.locator('../..').getByRole('button', { name: 'Закрыть' }).click()
  await expect(image).toHaveCount(0)
  await journal.click()
  await expect(panel.getByText(clue, { exact: true })).toHaveCount(1)
  await expect(panel.getByText(hiddenPreparation)).toHaveCount(0)
  await panel.getByRole('button', { name: 'Закрыть' }).click()
  await journal.click()
  await expect(panel.getByText(clue, { exact: true })).toHaveCount(1)
  const rows = await dataOf(
    'Read local journal',
    admin
      .from('session_logs')
      .select('description,metadata')
      .eq('campaign_id', campaign)
      .eq('event_type', 'scene_reveal')
  )
  assert.deepEqual(rows, [
    { description: clue, metadata: { scene_id: scene, handout_id: handout } },
  ])
  console.log(
    'PASS: master published actual PNG; player received it live and recovered exactly one public clue'
  )
} finally {
  await browser?.close()
  app.kill()
}
