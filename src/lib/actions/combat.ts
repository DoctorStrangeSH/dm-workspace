'use server'

import { createClient } from '@/lib/supabase/server'
import { revalidatePath } from 'next/cache'
import { getCampaignAccess } from '@/lib/queries/access'
import { logEvent } from './logs'
import { nextTurnEntry } from '@/lib/maps/initiative'
import { abilityModifier } from '@/lib/dnd/formulas'
import { applyCoordinatedTokenHP, coordinatedHPEnabled } from './coordinated-hp'

async function getSceneCampaign(sceneId: string): Promise<string | null> {
  const supabase = await createClient()
  const { data } = await supabase.from('scenes').select('campaign_id').eq('id', sceneId).single()
  return data?.campaign_id ?? null
}

export async function startCombat(sceneId: string) {
  const campaignId = await getSceneCampaign(sceneId)
  if (!campaignId) return { error: 'Сцена не найдена' }

  const { isDm } = await getCampaignAccess(campaignId)
  if (!isDm) return { error: 'Только ГМ может начать бой' }

  const supabase = await createClient()

  const { data: tokens } = await supabase
    .from('tokens')
    .select('id, name, character_id, entity_id')
    .eq('scene_id', sceneId)
    .order('id')

  if (!tokens || tokens.length === 0) return { error: 'Нет токенов для инициативы' }

  const { data: existing, error: existingError } = await supabase
    .from('initiative')
    .select('id')
    .eq('scene_id', sceneId)
    .limit(1)
  if (existingError) return { error: 'Не удалось проверить очередь ходов' }
  if (existing?.length)
    return { error: 'Бой уже подготовлен. Обновите страницу, чтобы открыть очередь.' }

  const entries = tokens.map((t, index) => ({
    scene_id: sceneId,
    campaign_id: campaignId,
    token_id: t.id,
    initiative: 0,
    turn_order: index,
    is_current: false,
  }))

  const { error } = await supabase.from('initiative').insert(entries)
  if (error) return { error: 'Не удалось начать бой' }

  await logEvent(campaignId, 'combat_start', 'Бой начат')

  revalidatePath(`/campaign/${campaignId}/scenes/${sceneId}`)
  return { success: true }
}

/** Append reinforcements without changing existing rolls, order, or the active turn. */
export async function addCombatParticipants(sceneId: string) {
  const campaignId = await getSceneCampaign(sceneId)
  if (!campaignId) return { error: 'Сцена не найдена' }
  const { isDm } = await getCampaignAccess(campaignId)
  if (!isDm) return { error: 'Только ГМ' }
  const supabase = await createClient()
  const { data: existing, error: queueError } = await supabase
    .from('initiative')
    .select('token_id, turn_order')
    .eq('scene_id', sceneId)
  if (queueError || !existing?.length) return { error: 'Сначала подготовьте бой' }
  const { data: tokens, error: tokenError } = await supabase
    .from('tokens')
    .select('id')
    .eq('scene_id', sceneId)
    .eq('campaign_id', campaignId)
    .order('id')
  if (tokenError || !tokens) return { error: 'Не удалось загрузить токены' }
  const present = new Set(existing.map((entry) => entry.token_id))
  const firstOrder = Math.max(...existing.map((entry) => entry.turn_order)) + 1
  const additions = tokens
    .filter((token) => !present.has(token.id))
    .map((token, index) => ({
      scene_id: sceneId,
      campaign_id: campaignId,
      token_id: token.id,
      initiative: 0,
      turn_order: firstOrder + index,
      is_current: false,
    }))
  if (!additions.length) return { success: true, count: 0 }
  // Verified initiative_token_unique(scene_id, token_id): repeated requests cannot duplicate tokens.
  const { data, error } = await supabase
    .from('initiative')
    .upsert(additions, { onConflict: 'scene_id,token_id', ignoreDuplicates: true })
    .select('id')
  if (error) return { error: 'Не удалось добавить участников' }
  revalidatePath(`/campaign/${campaignId}/scenes/${sceneId}`)
  return { success: true, count: data?.length ?? 0 }
}

export async function endCombat(sceneId: string) {
  const campaignId = await getSceneCampaign(sceneId)
  if (!campaignId) return { error: 'Сцена не найдена' }

  const { isDm } = await getCampaignAccess(campaignId)
  if (!isDm) return { error: 'Только ГМ' }

  const supabase = await createClient()
  const { error } = await supabase.from('initiative').delete().eq('scene_id', sceneId)
  if (error) return { error: 'Не удалось завершить бой' }

  await logEvent(campaignId, 'combat_end', 'Бой завершён')

  revalidatePath(`/campaign/${campaignId}/scenes/${sceneId}`)
  return { success: true }
}

/**
 * CHANGES:
 * 1. Бросок инициативы теперь происходит НА СЕРВЕРЕ (Math.random() внутри Server Action).
 *    Клиент больше не передаёт `value` — он передаёт только `initiativeEntryId` и `sceneId`.
 * 2. DEX-модификатор берётся из связанного персонажа/монстра:
 *    - tokens.character_id → characters.data_json.abilities.dex
 *    - tokens.entity_id → entities.data_json.abilities.dex
 *    - иначе 0
 * 3. В лог пишется результат броска (для истории сессии).
 * 4. Возвращаем { roll, dexMod, total } — клиент покажет в тосте.
 */
export async function rollInitiativeForToken(initiativeEntryId: string, sceneId: string) {
  const campaignId = await getSceneCampaign(sceneId)
  if (!campaignId) return { error: 'Сцена не найдена' }

  const { isDm } = await getCampaignAccess(campaignId)
  if (!isDm) return { error: 'Только ГМ' }

  return rollTokenInitiative(initiativeEntryId, sceneId, campaignId, true)
}

// Both public actions authorize the scene before reaching this internal helper.
async function rollTokenInitiative(
  initiativeEntryId: string,
  sceneId: string,
  campaignId: string,
  reorder: boolean
) {
  const supabase = await createClient()

  // Получаем запись инициативы и связанный токен
  const { data: entry } = await supabase
    .from('initiative')
    .select('id, token_id')
    .eq('id', initiativeEntryId)
    .eq('scene_id', sceneId)
    .single()

  if (!entry) return { error: 'Запись инициативы не найдена' }

  const { data: token } = await supabase
    .from('tokens')
    .select('id, name, character_id, entity_id')
    .eq('id', entry.token_id)
    .single()

  if (!token) return { error: 'Токен не найден' }

  // Достаём DEX
  let dex = 10
  if (token.character_id) {
    const { data: char } = await supabase
      .from('characters')
      .select('data_json')
      .eq('id', token.character_id)
      .single()
    const dj = char?.data_json as { abilities?: { dex?: number } } | undefined
    if (dj?.abilities?.dex !== undefined) dex = dj.abilities.dex
  } else if (token.entity_id) {
    const { data: entity } = await supabase
      .from('entities')
      .select('data_json')
      .eq('id', token.entity_id)
      .single()
    const dj = entity?.data_json as { abilities?: { dex?: number } } | undefined
    if (dj?.abilities?.dex !== undefined) dex = dj.abilities.dex
  }

  const dexMod = abilityModifier(dex)
  const roll = Math.floor(Math.random() * 20) + 1
  const total = roll + dexMod

  const { data: updatedEntry, error } = await supabase
    .from('initiative')
    .update({ initiative: total })
    .eq('id', initiativeEntryId)
    .eq('scene_id', sceneId)
    .select('id')
    .maybeSingle()

  if (error || !updatedEntry) return { error: 'Не удалось обновить инициативу' }

  if (reorder && !(await recalculateTurnOrder(sceneId))) {
    return { error: 'Инициатива обновлена, но не удалось пересчитать порядок ходов' }
  }
  await logEvent(
    campaignId,
    'initiative_roll',
    `${token.name}: инициатива ${total} (1d20=${roll}, DEX ${dexMod >= 0 ? '+' : ''}${dexMod})`
  )

  revalidatePath(`/campaign/${campaignId}/scenes/${sceneId}`)
  return { success: true, roll, dexMod, total }
}

export async function rollAllInitiatives(sceneId: string) {
  const campaignId = await getSceneCampaign(sceneId)
  if (!campaignId) return { error: 'Сцена не найдена' }

  const { isDm } = await getCampaignAccess(campaignId)
  if (!isDm) return { error: 'Только ГМ' }

  const supabase = await createClient()
  const { data: entries } = await supabase.from('initiative').select('id').eq('scene_id', sceneId)

  if (!entries || entries.length === 0) return { error: 'Нет инициативы' }

  const results = []
  for (const entry of entries) {
    results.push(await rollTokenInitiative(entry.id, sceneId, campaignId, false))
  }

  const orderUpdated = await recalculateTurnOrder(sceneId)
  if (!orderUpdated)
    return { error: 'Броски выполнены, но не удалось пересчитать порядок. Обновите очередь.' }
  const failedRolls = results.filter((result) => !('success' in result && result.success))
  if (failedRolls.length > 0) {
    revalidatePath(`/campaign/${campaignId}/scenes/${sceneId}`)
    return {
      error: `Не удалось выполнить бросок инициативы для ${failedRolls.length} из ${entries.length} участников`,
    }
  }

  revalidatePath(`/campaign/${campaignId}/scenes/${sceneId}`)
  return { success: true }
}

async function recalculateTurnOrder(sceneId: string): Promise<boolean> {
  const supabase = await createClient()
  const { data: entries, error: fetchError } = await supabase
    .from('initiative')
    .select('id, initiative')
    .eq('scene_id', sceneId)
    .order('initiative', { ascending: false })
    .order('id')

  if (fetchError || !entries || entries.length === 0) return false
  for (let i = 0; i < entries.length; i++) {
    const { data: updated, error } = await supabase
      .from('initiative')
      .update({ turn_order: i })
      .eq('id', entries[i].id)
      .eq('scene_id', sceneId)
      .select('id')
      .maybeSingle()
    if (error || !updated) return false
  }
  return true
}

export async function nextTurn(sceneId: string) {
  const campaignId = await getSceneCampaign(sceneId)
  if (!campaignId) return { error: 'Сцена не найдена' }

  const { isDm } = await getCampaignAccess(campaignId)
  if (!isDm) return { error: 'Только ГМ' }

  const supabase = await createClient()
  const { data: entries } = await supabase
    .from('initiative')
    .select('id, turn_order')
    .eq('scene_id', sceneId)
    .order('turn_order')
    .order('id')

  if (!entries || entries.length === 0) return { error: 'Нет инициативы' }

  const { data: currentEntry, error: currentError } = await supabase
    .from('initiative')
    .select('id, turn_order')
    .eq('scene_id', sceneId)
    .eq('is_current', true)
    .maybeSingle()

  if (currentError) return { error: 'Не удалось проверить текущий ход. Обновите очередь.' }

  if (!currentEntry) {
    const { data: activated, error } = await supabase
      .from('initiative')
      .update({ is_current: true })
      .eq('id', entries[0].id)
      .eq('scene_id', sceneId)
      .select('id')
      .maybeSingle()
    if (error || !activated) return { error: 'Не удалось установить текущий ход' }

    revalidatePath(`/campaign/${campaignId}/scenes/${sceneId}`)
    return { success: true }
  }

  const nextEntry = nextTurnEntry(entries, currentEntry.id)
  if (!nextEntry) return { error: 'Не удалось определить следующий ход' }

  const { data: cleared, error: clearError } = await supabase
    .from('initiative')
    .update({ is_current: false })
    .eq('id', currentEntry.id)
    .eq('scene_id', sceneId)
    .select('id')
    .maybeSingle()
  if (clearError || !cleared) return { error: 'Не удалось завершить текущий ход' }

  const { data: activated, error: activateError } = await supabase
    .from('initiative')
    .update({ is_current: true })
    .eq('id', nextEntry.id)
    .eq('scene_id', sceneId)
    .select('id')
    .maybeSingle()

  if (activateError || !activated) {
    // Best-effort recovery so a failed transition does not leave combat without a current turn.
    await supabase
      .from('initiative')
      .update({ is_current: true })
      .eq('id', currentEntry.id)
      .eq('scene_id', sceneId)
    return { error: 'Не удалось перейти к следующему ходу' }
  }

  revalidatePath(`/campaign/${campaignId}/scenes/${sceneId}`)
  return { success: true }
}

/**
 * CHANGES:
 * 1. Убран `any` — `data_json` типизирован как `{ hp?: { current?: number } }`.
 * 2. Логика не изменилась.
 */
export async function damageToken(
  tokenId: string,
  sceneId: string,
  amount: number,
  type: 'damage' | 'heal' | 'set',
  expectedHP?: number
) {
  if (!Number.isFinite(amount) || amount < 0) return { error: 'Некорректное значение HP' }
  if (type !== 'damage' && type !== 'heal' && type !== 'set') {
    return { error: 'Неизвестный тип изменения HP' }
  }

  const campaignId = await getSceneCampaign(sceneId)
  if (!campaignId) return { error: 'Сцена не найдена' }

  const supabase = await createClient()
  const {
    data: { user },
  } = await supabase.auth.getUser()
  if (!user) return { error: 'Не авторизован' }

  const { isDm, isMember } = await getCampaignAccess(campaignId)
  if (!isMember) return { error: 'Нет доступа к кампании' }

  const { data: token } = await supabase
    .from('tokens')
    .select('id, owner_id, hp_current, hp_max, character_id, name')
    .eq('id', tokenId)
    .eq('scene_id', sceneId)
    .eq('campaign_id', campaignId)
    .maybeSingle()

  if (!token) return { error: 'Токен не найден в этой сцене' }
  if (token.hp_current === null || token.hp_max === null) {
    return { error: 'У токена нет HP' }
  }

  if (!isDm && token.owner_id !== user.id) {
    const { data: owner } = await supabase
      .from('token_owners')
      .select('user_id')
      .eq('token_id', tokenId)
      .eq('user_id', user.id)
      .maybeSingle()
    if (!owner) return { error: 'Нет прав на изменение HP' }
  }

  const finishDamage = async (hp: number) => {
    revalidatePath(`/campaign/${campaignId}/scenes/${sceneId}`)
    if (token.character_id)
      revalidatePath(`/campaign/${campaignId}/characters/${token.character_id}`)

    await logEvent(
      campaignId,
      'token_damage',
      `${token.name}: ${type === 'damage' ? '-' : type === 'heal' ? '+' : ''}${amount} HP`
    )
    return { success: true, hp }
  }

  if (coordinatedHPEnabled()) {
    const result = await applyCoordinatedTokenHP(
      supabase,
      tokenId,
      sceneId,
      amount,
      type,
      type === 'set' ? expectedHP : undefined
    )
    if ('error' in result) return result
    return finishDamage(result.hp)
  }

  let newHP = token.hp_current
  if (type === 'damage') newHP = Math.max(0, token.hp_current - amount)
  else if (type === 'heal') newHP = Math.min(token.hp_max, token.hp_current + amount)
  else newHP = Math.max(0, Math.min(token.hp_max, amount))

  const { data: updatedToken, error } = await supabase
    .from('tokens')
    .update({ hp_current: newHP })
    .eq('id', tokenId)
    .eq('scene_id', sceneId)
    .eq('campaign_id', campaignId)
    .select('id')
    .maybeSingle()
  if (error || !updatedToken) return { error: 'Не удалось обновить' }

  if (token.character_id) {
    const { data: char, error: characterFetchError } = await supabase
      .from('characters')
      .select('data_json')
      .eq('id', token.character_id)
      .eq('campaign_id', campaignId)
      .maybeSingle()

    if (characterFetchError || !char) {
      // Best-effort rollback: avoid leaving token HP changed when its linked character cannot be synchronized.
      const { data: rolledBack, error: rollbackError } = await supabase
        .from('tokens')
        .update({ hp_current: token.hp_current })
        .eq('id', tokenId)
        .eq('scene_id', sceneId)
        .eq('campaign_id', campaignId)
        .eq('hp_current', newHP)
        .select('id')
        .maybeSingle()
      if (rollbackError || !rolledBack) {
        return {
          error:
            'HP токена обновлено, но персонаж не найден; не удалось автоматически восстановить прежнее HP токена',
        }
      }
      return { error: 'Не удалось загрузить связанного персонажа; изменение HP отменено' }
    }

    const previous = char.data_json
    const data: { hp?: { current?: number; max?: number; temp?: number } } =
      previous && typeof previous === 'object' && !Array.isArray(previous)
        ? (previous as { hp?: { current?: number; max?: number; temp?: number } })
        : {}
    // Do not mutate the fetched snapshot: CAS must compare against the
    // exact JSON value read before computing HP.
    const nextData = { ...data, hp: { ...data.hp, current: newHP } }

    const { data: changed, error: characterUpdateError } = await supabase.rpc(
      'update_character_data_cas',
      {
        p_character_id: token.character_id,
        p_campaign_id: campaignId,
        p_expected: previous,
        p_next: nextData,
      }
    )

    if (characterUpdateError || changed !== true) {
      // Best-effort rollback, guarded by the value written above to reduce the chance of overwriting a concurrent change.
      const { data: rolledBack, error: rollbackError } = await supabase
        .from('tokens')
        .update({ hp_current: token.hp_current })
        .eq('id', tokenId)
        .eq('scene_id', sceneId)
        .eq('campaign_id', campaignId)
        .eq('hp_current', newHP)
        .select('id')
        .maybeSingle()

      if (rollbackError || !rolledBack) {
        return {
          error:
            'Не удалось синхронизировать HP персонажа и восстановить HP токена; проверьте значения HP вручную',
        }
      }
      return { error: 'Не удалось обновить HP персонажа; изменение HP токена отменено' }
    }
  }

  return finishDamage(newHP)
}
