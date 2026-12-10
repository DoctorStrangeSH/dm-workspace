import path from 'node:path'

const png = Buffer.from(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==',
  'base64'
)
export async function sceneDeckScenarios(scenario, expect, output) {
  await scenario(
    'scene reveal previews an illustration and retries exactly one journal event',
    { mobile: true, width: 375, url: '/?screen=map&mapImage&workspace' },
    async (page) => {
      const open = page.getByRole('button', { name: 'Раскрыть сцену', exact: true })
      await open.click()
      const dialog = page.getByRole('dialog', { name: 'Раскрыть сцену' })
      const images = dialog.getByLabel('Иллюстрация для игроков')
      await images.selectOption('55555555-5555-4555-8555-555555555555')
      await expect(dialog.locator('figure')).toContainText('Мост в тумане')
      const publish = dialog.getByRole('button', { name: 'Показать партии и записать в журнал' })
      await expect(publish).toBeDisabled()
      const clue = 'На мосту лежит письмо герцога.'
      await dialog.getByLabel('Публичная зацепка для журнала').fill(clue)
      await page.evaluate(() => (window.__uiLab.loseSceneRevealResponse = true))
      await publish.click()
      await expect(dialog.getByRole('alert')).toContainText('не подтверждена')
      await expect(dialog.getByLabel('Публичная зацепка для журнала')).toHaveValue(clue)
      await dialog.getByRole('button', { name: 'Закрыть', exact: true }).click()
      await open.click()
      await expect(dialog.getByLabel('Публичная зацепка для журнала')).toHaveValue(clue)
      await publish.click()
      await expect(dialog).toHaveCount(0)
      await expect(page.getByText('Сцена раскрыта, зацепка записана.')).toBeVisible()
      const { calls, events } = await page.evaluate(() => ({
        calls: window.__uiLab.sceneRevealCalls,
        events: window.__uiLab.sceneRevealEvents,
      }))
      expect(calls).toHaveLength(2)
      expect(calls[0]).toEqual(calls[1])
      expect(calls[0].clue).toBe(clue)
      expect(calls[0].handoutId).toBe('55555555-5555-4555-8555-555555555555')
      expect(events).toHaveLength(1)
    }
  )
  await scenario(
    'scene reveal stays off the player toolbar',
    { url: '/?screen=map&mapImage&workspace&role=player' },
    async (page) => {
      await expect(page.getByRole('region', { name: /^Игровая карта/ })).toBeVisible()
      await expect(page.getByRole('button', { name: 'Раскрыть сцену', exact: true })).toHaveCount(0)
      expect(await page.evaluate(() => window.__uiLab.sceneRevealCalls)).toEqual([])
    }
  )
  await scenario(
    'missing database migration hides only the new reveal action',
    { url: '/?screen=map&mapImage&workspace&noReveal' },
    async (page) => {
      await expect(page.getByRole('region', { name: /^Игровая карта/ })).toBeVisible()
      await expect(page.getByRole('button', { name: 'Раскрыть сцену', exact: true })).toHaveCount(0)
    }
  )
  const myTurnUrl = '/?screen=map&mapImage&combat&current&manyTokens&role=player&myTurn&workspace'
  await scenario(
    'my turn rolls with advantage and returns to the same map',
    { mobile: true, width: 375, url: myTurnUrl },
    async (page) => {
      const map = page.getByRole('region', { name: /Игровая карта —/ })
      await page.getByRole('button', { name: 'Увеличить масштаб карты', exact: true }).click()
      const position = () => map.evaluate((el) => [el.scrollLeft, el.scrollTop, el.scrollWidth])
      await map.evaluate((el) => {
        el.scrollLeft = 180
        el.scrollTop = 64
      })
      const before = await position()
      expect(before[0]).toBeGreaterThan(0)
      const button = page.getByRole('button', { name: 'Мой ход' })
      await button.click()
      const dialog = page.getByRole('dialog', { name: 'Мой ход' })
      await expect(dialog).toHaveAttribute('data-presentation', 'turn')
      const dialogBounds = await dialog.boundingBox()
      expect(dialogBounds.y).toBeGreaterThan((await map.boundingBox()).y)
      await dialog.locator('select').first().selectOption('advantage')
      await dialog.getByRole('button', { name: /Атака.*5/ }).click()
      await expect(dialog.getByRole('status')).toContainText(/Longsword:.*\[\d+, \d+\]/)
      await dialog.getByRole('button', { name: 'К карте' }).click()
      await expect(button).toBeFocused()
      expect(await position()).toEqual(before)
      const recap = page.getByText(/^Последний бросок: Longsword · /)
      await expect(recap).toBeVisible()
      await button.click()
      await expect(dialog.getByRole('status')).toContainText(/Longsword:.*\[\d+, \d+\]/)
      await page.keyboard.press('Escape')
      await expect(button).toBeFocused()
      await expect(recap).toBeVisible()
      await button.click()
      await page.evaluate(() =>
        window.dispatchEvent(
          new CustomEvent('offline-turn-data', {
            detail: window.__turnEntries.map((entry, i) => ({ ...entry, is_current: i === 1 })),
          })
        )
      )
      await expect(dialog).toHaveCount(0)
      await expect(button).toHaveCount(0)
      await expect(recap).toHaveCount(0)
    }
  )
  await scenario('my turn keeps the recap in fullscreen', { url: myTurnUrl }, async (page) => {
    const button = page.getByRole('button', { name: 'Мой ход' })
    const map = page.getByRole('region', { name: /Игровая карта —/ })
    await button.click()
    const dialog = page.getByRole('dialog', { name: 'Мой ход' })
    await expect(dialog).toBeVisible()
    expect((await dialog.boundingBox()).x).toBeGreaterThan((await map.boundingBox()).x)
    await dialog.getByRole('button', { name: /Атака.*5/ }).click()
    await dialog.getByRole('button', { name: 'К карте' }).click()
    const recap = page.getByText(/^Последний бросок: Longsword · /)
    await expect(recap).toBeVisible()
    const fullscreen = page.getByRole('button', { name: 'Полноэкранный игровой стол', exact: true })
    await fullscreen.click()
    await expect.poll(() => page.evaluate(() => !!document.fullscreenElement)).toBe(true)
    await expect(recap).toBeVisible()
    await expect(button).toHaveCount(1)
    await button.click()
    await expect(dialog.getByRole('status')).toContainText('Longsword:')
    await dialog.getByRole('button', { name: 'К карте' }).click()
    await expect(button).toBeFocused()
    expect(await page.evaluate(() => window.__uiLab.mapActions)).toEqual([])
  })
  await scenario(
    'my turn excludes another player’s character',
    { url: myTurnUrl + '&foreign' },
    async (page) => {
      await expect(page.getByRole('button', { name: /^Порядок ходов/ }).first()).toBeVisible()
      await expect(page.getByRole('button', { name: 'Мой ход' })).toHaveCount(0)
    }
  )
  for (const width of [320, 375]) {
    await scenario(
      `mobile player sees the map and can open combat at ${width}px`,
      { mobile: true, width, url: '/?screen=map&mapImage&combat&current&manyTokens&role=player' },
      async (page) => {
        const map = page.getByRole('region', {
          name: 'Игровая карта — используйте стрелки для прокрутки',
        })
        const queue = page.getByRole('button', { name: /^Порядок ходов/ }).first()
        const current = page.locator('header').getByText(/^Сейчас · /)
        const name = await page.evaluate(
          () => window.__turnEntries.find((entry) => entry.is_current).token.name
        )
        await expect(current).toHaveText('Сейчас · ' + name)
        await expect(current).toBeVisible()
        await expect(map).toBeVisible()
        const mapBounds = await map.boundingBox()
        expect(mapBounds.y + 160).toBeLessThan(page.viewportSize().height - 64)
        expect((await queue.boundingBox()).y).toBeLessThan(mapBounds.y)
        expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(
          width
        )
        await page.screenshot({ path: path.join(output, `player-map-${width}.png`) })
        await queue.click()
        await expect(page.getByRole('dialog', { name: 'Панель боя' })).toBeVisible()
        await page.keyboard.press('Escape')
        await expect(queue).toBeFocused()
        expect(await page.evaluate(() => window.__uiLab.mapActions)).toEqual([])
      }
    )
  }
  await scenario(
    'scene deck fullscreen prioritizes map and restores turn timeline',
    { url: '/?screen=map&mapImage&combat&current&manyTokens' },
    async (page) => {
      const timeline = page.getByRole('list', { name: 'Очередь инициативы' })
      const fullscreen = page.getByRole('button', {
        name: 'Полноэкранный игровой стол',
        exact: true,
      })
      await fullscreen.click()
      await expect.poll(() => page.evaluate(() => !!document.fullscreenElement)).toBe(true)
      await expect(timeline).toBeHidden()
      const viewport = page.getByRole('region', {
        name: 'Игровая карта — используйте стрелки для прокрутки',
      })
      expect((await viewport.boundingBox()).height).toBeGreaterThan(750)
      await fullscreen.click()
      await expect.poll(() => page.evaluate(() => !!document.fullscreenElement)).toBe(false)
      await expect(timeline).toBeVisible()
      expect(await page.evaluate(() => window.__uiLab.mapActions)).toEqual([])
    }
  )
  for (const lang of ['ru', 'en'])
    for (const mobile of [false, true]) {
      const ru = lang === 'ru'
      await scenario(
        `scene deck search, live roster and local focus ${lang} ${mobile}`,
        { mobile, width: 320, url: '/?screen=map&mapImage&combat&current&manyTokens&lang=' + lang },
        async (page) => {
          const roster = page.getByRole('complementary', {
            name: ru ? 'Участники сцены' : 'Scene participants',
          })
          await expect(roster.getByRole('listitem')).toHaveCount(11)
          await page.screenshot({
            path: path.join(output, `scene-deck-full-${lang}-${mobile}.png`),
            fullPage: true,
          })
          await roster.getByRole('button', { name: ru ? 'Герои' : 'Heroes', exact: true }).click()
          await expect(roster.getByRole('listitem')).toHaveCount(3)
          await roster
            .getByRole('button', { name: ru ? 'Существа' : 'Creatures', exact: true })
            .click()
          await expect(roster.getByRole('listitem')).toHaveCount(8)
          await roster.getByRole('button', { name: ru ? 'Все' : 'All', exact: true }).click()
          const name = await roster
            .getByRole('listitem')
            .first()
            .getByRole('button')
            .getAttribute('aria-label')
          const firstName = name.split(': ').slice(1).join(': ')
          await roster.getByRole('searchbox').fill(firstName)
          await expect(roster.getByRole('listitem')).toHaveCount(1)
          await roster.getByRole('listitem').getByRole('button').click()
          await expect(
            page.getByRole('region', {
              name: ru
                ? 'Игровая карта — используйте стрелки для прокрутки'
                : 'Battle map — use arrow keys to scroll',
            })
          ).toBeFocused()
          await roster.getByRole('searchbox').fill('no matches here')
          await expect(roster.getByRole('listitem')).toHaveCount(0)
          await roster.getByRole('searchbox').fill('')
          await page.evaluate(() =>
            window.dispatchEvent(
              new CustomEvent('offline-token-data', {
                detail: [{ ...window.__turnEntries[0].token, name: 'Новое имя' }],
              })
            )
          )
          await expect(roster.getByRole('listitem')).toHaveCount(1)
          await expect(roster).toContainText('Новое имя')
          const toggle = page.getByRole('button', {
            name: ru ? 'Участники' : 'Participants',
            exact: true,
          })
          await toggle.click()
          await expect(roster).toHaveCount(0)
          await toggle.click()
          await expect(roster).toBeVisible()
          expect(
            await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)
          ).toBe(true)
          expect(await page.evaluate(() => window.__uiLab.mapActions)).toEqual([])
          await page.screenshot({
            path: path.join(output, `scene-deck-${lang}-${mobile}.png`),
            fullPage: true,
          })
        }
      )
    }
  await scenario(
    'scene deck hidden participants never appear for a player',
    {
      mobile: true,
      width: 375,
      url: '/?screen=map&mapImage&combat&current&manyTokens&role=player',
    },
    async (page) => {
      await page.evaluate(() =>
        window.dispatchEvent(
          new CustomEvent('offline-token-data', {
            detail: window.__turnEntries.map((e, index) => ({
              ...e.token,
              is_hidden: index === 0,
              name: index === 0 ? 'Secret creature' : e.token.name,
            })),
          })
        )
      )
      await expect(page.getByRole('complementary', { name: 'Участники сцены' })).not.toContainText(
        'Secret creature'
      )
      await expect(page.locator('[data-token-id]')).toHaveCount(10)
      await expect(page.locator('header').getByText('Сейчас · Скрытый участник')).toBeVisible()
    }
  )
  await scenario(
    'scene deck PNG preview, cancel and failed upload preserve retry',
    { url: '/?screen=map&mapImage' },
    async (page) => {
      await page.locator('[data-token-id]').first().press('Enter')
      const appearance = page.getByRole('region', { name: 'Внешний вид токена' })
      await appearance.locator('input[type=file]').setInputFiles({
        name: 'bad.svg',
        mimeType: 'image/svg+xml',
        buffer: Buffer.from('<svg/>'),
      })
      await expect(appearance.getByRole('alert')).toContainText('до 2 МБ')
      await appearance
        .locator('input[type=file]')
        .setInputFiles({ name: 'hero.png', mimeType: 'image/png', buffer: png })
      await expect(appearance.getByAltText('Предпросмотр токена')).toBeVisible()
      await expect(appearance.getByAltText('Предпросмотр токена')).toHaveCSS(
        'object-fit',
        'contain'
      )
      await appearance.getByRole('button', { name: 'Отмена', exact: true }).click()
      await expect(appearance.getByRole('button', { name: 'Сохранить изображение' })).toHaveCount(0)
      expect(await page.evaluate(() => window.__uiLab.mapActions)).toEqual([])
      await appearance
        .locator('input[type=file]')
        .setInputFiles({ name: 'hero.png', mimeType: 'image/png', buffer: png })
      await page.evaluate(() => {
        window.__uiLab.mapOutcome = 'error'
      })
      await appearance.getByRole('button', { name: 'Сохранить изображение' }).click()
      await expect(appearance.getByRole('alert')).toContainText('Offline map action failed')
      await expect(appearance.getByRole('button', { name: 'Сохранить изображение' })).toBeEnabled()
      expect(await page.evaluate(() => window.__uiLab.mapActions.map((c) => c.name))).toEqual([
        'uploadTokenArt',
      ])
    }
  )
  await scenario(
    'scene deck owner saves PNG once and other tokens remain read only',
    { mobile: true, width: 320, url: '/?screen=map&mapImage&role=player&lang=en' },
    async (page) => {
      await page.locator('[data-token-id]').first().press('Enter')
      const appearance = page.getByRole('region', { name: 'Token appearance' })
      await appearance
        .locator('input[type=file]')
        .setInputFiles({ name: 'hero.png', mimeType: 'image/png', buffer: png })
      await appearance.getByRole('button', { name: 'Save image', exact: true }).click()
      await expect(appearance.getByRole('status')).toHaveText('Image saved')
      await expect(appearance.getByRole('button', { name: 'Save image', exact: true })).toHaveCount(
        0
      )
      expect(await page.evaluate(() => window.__uiLab.mapActions.map((c) => c.name))).toEqual([
        'uploadTokenArt',
      ])
      await page.getByRole('button', { name: 'Close', exact: true }).click()
      await page.locator('[data-token-id]').nth(1).press('Enter')
      await expect(appearance).toBeVisible()
      await expect(appearance.locator('input[type=file]')).toHaveCount(0)
      expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(
        true
      )
    }
  )
}
