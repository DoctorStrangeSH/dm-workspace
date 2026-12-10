import assert from 'node:assert/strict'
import { spawn } from 'node:child_process'
import { cp, mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises'
import net from 'node:net'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { chromium } from '@playwright/test'

const root = fileURLToPath(new URL('../../', import.meta.url))
const results = path.join(root, 'test-results')
await mkdir(results, { recursive: true })
const fixture = await mkdtemp(path.join(results, 'production-layout-'))
const next = path.join(root, 'node_modules/next/dist/bin/next')
let server
let browser
let serverLog = ''
const failures = []
const externalRequests = []

async function runNext(args) {
  await new Promise((resolve, reject) => {
    const child = spawn(process.execPath, [next, ...args], {
      cwd: root,
      stdio: 'inherit',
      env: { ...process.env, NEXT_TELEMETRY_DISABLED: '1' },
    })
    child.on('error', reject)
    child.on('exit', (code) =>
      code === 0 ? resolve() : reject(new Error(`Next exited with ${code}`))
    )
  })
}

try {
  await mkdir(path.join(fixture, 'app', 'welcome'), { recursive: true })
  await cp(path.join(root, 'public/table-art'), path.join(fixture, 'public/table-art'), {
    recursive: true,
  })
  await writeFile(
    path.join(fixture, 'app/welcome/page.tsx'),
    `import { CampaignWelcome } from '@/app/dashboard/campaign-welcome'
export default function Welcome() {
  return <main style={{maxWidth: 1120, margin: '24px auto', padding: '0 12px'}}><CampaignWelcome label="Мастерская" title="Добро пожаловать за стол" description="Подготовьте следующую сессию или вернитесь к своим кампаниям." totalLabel="Всего кампаний" total={12}/></main>
}`
  )
  await writeFile(path.join(fixture, 'package.json'), '{"private":true}')
  // Reuse the real configuration, including loader rules and RegExp conditions.
  // Only the isolated app's compilation root differs. Never add a test route to src/app.
  const config = await readFile(path.join(root, 'next.config.ts'), 'utf8')
  assert.ok(config.includes('export default nextConfig'))
  await writeFile(
    path.join(fixture, 'next.config.ts'),
    config.replace(
      'export default nextConfig',
      `export default {...nextConfig, turbopack: {...nextConfig.turbopack, root: ${JSON.stringify(root)}}}`
    )
  )
  await writeFile(
    path.join(fixture, 'tsconfig.json'),
    JSON.stringify({
      compilerOptions: {
        target: 'ES2017',
        lib: ['dom', 'dom.iterable', 'esnext'],
        strict: true,
        skipLibCheck: true,
        esModuleInterop: true,
        module: 'esnext',
        moduleResolution: 'bundler',
        jsx: 'react-jsx',
        resolveJsonModule: true,
        isolatedModules: true,
        paths: { '@/*': ['../../src/*'] },
      },
      include: ['app/**/*.tsx', 'next-env.d.ts', '.next/types/**/*.ts'],
      exclude: ['node_modules'],
    })
  )
  await writeFile(
    path.join(fixture, 'app/layout.tsx'),
    `import './globals.css'
export default function Layout({children}: {children: React.ReactNode}) {
  return <html lang="ru"><body>{children}</body></html>
}`
  )
  // Tailwind scans the isolated app by default. Include the real application
  // sources as the production project root does, without replacing its CSS.
  await writeFile(
    path.join(fixture, 'app/globals.css'),
    "@import '../../../src/app/globals.css';\n@source '../../../src';\n"
  )
  await writeFile(
    path.join(fixture, 'app/page.tsx'),
    "export {default} from '../../../tests/production-layout/fixture'"
  )
  await runNext(['build', fixture])

  const port = await new Promise((resolve, reject) => {
    const socket = net.createServer()
    socket.on('error', reject)
    socket.listen(0, '127.0.0.1', () => {
      const { port } = socket.address()
      socket.close(() => resolve(port))
    })
  })
  const origin = `http://127.0.0.1:${port}`
  server = spawn(
    process.execPath,
    [next, 'start', fixture, '-H', '127.0.0.1', '-p', String(port)],
    {
      cwd: root,
      stdio: ['ignore', 'pipe', 'pipe'],
    }
  )
  server.stdout.on('data', (chunk) => {
    serverLog += chunk
  })
  server.stderr.on('data', (chunk) => {
    serverLog += chunk
  })
  await new Promise((resolve, reject) => {
    const deadline = Date.now() + 30_000
    server.on('error', reject)
    const check = () => {
      if (serverLog.includes('Ready in')) return resolve()
      if (server.exitCode !== null || Date.now() > deadline) return reject(new Error(serverLog))
      setTimeout(check, 100)
    }
    check()
  })
  browser = await chromium.launch({
    headless: true,
    executablePath: process.env.PLAYWRIGHT_CHROMIUM_EXECUTABLE || undefined,
  })
  const context = await browser.newContext()
  await context.route('**/*', (route) => {
    if (new URL(route.request().url()).origin === origin) return route.continue()
    externalRequests.push(route.request().url())
    return route.abort()
  })
  const page = await context.newPage()
  page.on('pageerror', (error) => failures.push(error.message))
  const measurements = []
  for (const width of [1440, 390]) {
    await page.setViewportSize({ width, height: 1000 })
    await page.goto(origin)
    const queue = page.getByRole('list', { name: 'Очередь инициативы' })
    const measure = () =>
      queue.evaluate((element) => {
        const cards = [...element.children].map((child) => child.getBoundingClientRect())
        const viewport = document.querySelector('[data-testid="map-viewport"]')
        return {
          display: getComputedStyle(element).display,
          className: element.className,
          cardWidth: cards[0].width,
          buttonDisplay: getComputedStyle(element.children[0].firstElementChild).display,
          firstTop: cards[0].top,
          secondTop: cards[1].top,
          lastTop: cards.at(-1).top,
          railHeight: element.getBoundingClientRect().height,
          viewportHeight: viewport.getBoundingClientRect().height,
          containerType: getComputedStyle(document.querySelector('main')).containerType,
          layoutDisplay: getComputedStyle(element.closest('main').firstElementChild).display,
          pageOverflow: document.documentElement.scrollWidth > window.innerWidth,
        }
      })
    let metrics = await measure()
    assert.equal(metrics.display, 'flex', JSON.stringify(metrics))
    assert.ok(metrics.className, 'CSS Module must export scoped classes')
    assert.equal(metrics.cardWidth, 184)
    assert.equal(metrics.buttonDisplay, 'grid', 'Compact CSS Module rules must load')
    assert.equal(metrics.firstTop, metrics.secondTop)
    assert.equal(metrics.firstTop, metrics.lastTop)
    assert.ok(metrics.railHeight < 300)
    assert.equal(metrics.viewportHeight, 680)
    assert.equal(metrics.containerType, 'inline-size')
    assert.equal(metrics.layoutDisplay, 'grid')
    assert.equal(metrics.pageOverflow, false)
    const positions = await page.getByTestId('scene-layout').evaluate((element) => {
      const map = element.children[0].getBoundingClientRect()
      const roster = element.children[1].getBoundingClientRect()
      return {
        mapTop: map.top,
        mapRight: map.right,
        rosterTop: roster.top,
        rosterLeft: roster.left,
        rosterWidth: roster.width,
      }
    })
    if (width === 1440) {
      assert.equal(positions.mapTop, positions.rosterTop)
      assert.ok(positions.rosterLeft > positions.mapRight)
      assert.equal(positions.rosterWidth, 280)
    } else assert.ok(positions.rosterTop >= positions.mapTop + metrics.viewportHeight)
    measurements.push({ width, mode: 'compact-collapsed', ...metrics })
    const roster = page.getByRole('complementary', { name: 'Участники сцены' })
    await roster.getByLabel('Состояния участников', { exact: true }).selectOption('affected')
    assert.equal(await roster.getByRole('listitem').count(), 1)
    assert.ok(
      await roster.evaluate((el) => el.scrollWidth <= el.clientWidth),
      'Long custom conditions fit roster width'
    )
    await roster.getByRole('button', { name: 'Сбросить', exact: true }).click()
    assert.equal(await roster.getByRole('listitem').count(), 11)
    await page.screenshot({ path: path.join(results, `production-layout-${width}-collapsed.png`) })
    const compactHeight = metrics.railHeight
    const density = page.getByRole('button', { name: 'Компактный вид', exact: true })
    await density.click()
    metrics = await measure()
    assert.equal(metrics.cardWidth, 124)
    assert.equal(metrics.buttonDisplay, 'flex', 'Production Tailwind utilities must also load')
    assert.ok(metrics.railHeight > compactHeight, 'Compact cards save vertical map space')
    assert.equal(metrics.pageOverflow, false)
    measurements.push({ width, mode: 'detailed-collapsed', ...metrics })
    await queue.locator('button').first().click()
    await page.getByTestId('focused-token').filter({ hasText: 'battle-0' }).waitFor()
    await page.getByRole('button', { name: 'Панель боя', exact: true }).click()
    await page.getByRole('status').filter({ hasText: 'Панель открыта' }).waitFor()
    const toggle = page.getByRole('button', { expanded: false }).first()
    await toggle.click()
    await page.getByRole('button', { expanded: true }).waitFor()
    metrics = await measure()
    assert.equal(metrics.display, 'grid')
    assert.ok(metrics.cardWidth >= 104 && metrics.cardWidth < 200)
    assert.equal(metrics.pageOverflow, false)
    if (width === 390) assert.ok(metrics.lastTop > metrics.firstTop)
    measurements.push({ width, mode: 'expanded', ...metrics })
    await page.screenshot({ path: path.join(results, `production-layout-${width}-expanded.png`) })
    await density.click()
    metrics = await measure()
    assert.equal(metrics.display, 'grid')
    assert.equal(metrics.buttonDisplay, 'grid')
    assert.ok(metrics.cardWidth >= 184)
    assert.equal(metrics.pageOverflow, false)
    if (width === 390) assert.ok(metrics.lastTop > metrics.firstTop)
    measurements.push({ width, mode: 'compact-expanded', ...metrics })
    await page.getByRole('button', { expanded: true }).click()
    metrics = await measure()
    assert.equal(metrics.display, 'flex')
    assert.equal(metrics.cardWidth, 184)
  }
  for (const width of [1440, 320]) {
    await page.setViewportSize({ width, height: 844 })
    await page.goto(origin)
    const trigger = page.getByRole('button', { name: 'Open preparation workspace', exact: true })
    await trigger.click()
    const dialog = page.getByRole('dialog', { name: 'Preparation workspace', exact: true })
    await dialog.waitFor()
    const box = await dialog.boundingBox()
    if (width === 1440) assert.equal(box.width, 896, 'Workspace uses the production max width')
    else
      assert.ok(
        box.width >= width - 64 && box.width <= width - 32,
        'Workspace keeps mobile margins, including native scrollbar space'
      )
    assert.equal(box.height, 812, 'Workspace height respects dynamic viewport')
    assert.ok(
      await dialog.evaluate(
        (el) => el.scrollHeight > el.clientHeight && el.scrollWidth <= el.clientWidth
      )
    )
    await page.keyboard.press('Escape')
    await dialog.waitFor({ state: 'detached' })
    assert.ok(
      await trigger.evaluate((el) => document.activeElement === el),
      'Focus returns after workspace close'
    )
  }
  for (const width of [1440, 390, 320]) {
    await page.setViewportSize({ width, height: 900 })
    await page.goto(origin + '/welcome')
    const welcome = page.getByRole('region', { name: 'Добро пожаловать за стол' })
    await welcome.getByText('12', { exact: true }).waitFor()
    assert.equal(await welcome.evaluate((el) => el.scrollWidth > el.clientWidth), false)
    assert.equal(
      await page.evaluate(() => document.documentElement.scrollWidth > innerWidth),
      false
    )
    assert.match(
      await welcome.evaluate((el) => getComputedStyle(el).backgroundImage),
      /tavern-table/
    )
    await page.screenshot({ path: path.join(results, `campaign-welcome-${width}.png`) })
  }
  assert.deepEqual(failures, [], 'No browser exceptions')
  assert.deepEqual(externalRequests, [], 'No external services used')
  await writeFile(
    path.join(results, 'production-layout.json'),
    JSON.stringify(measurements, null, 2)
  )
  console.log(
    'PASS: real Next production CSS, desktop/mobile compact/detailed collapsed/expanded, map sizing and controls'
  )
} finally {
  await browser?.close()
  if (server && server.exitCode === null) {
    await new Promise((resolve) => {
      server.once('exit', resolve)
      server.kill()
    })
  }
  assert.ok(fixture.startsWith(results + path.sep), 'Cleanup must stay inside test-results')
  await rm(fixture, { recursive: true, force: true })
}
