import type { createClient } from '@/lib/supabase/server'

export function coordinatedHPEnabled() {
  return process.env.DM_WORKSPACE_COORDINATED_HP === '1'
}

export function isHPWriteConflict(code: string | undefined) {
  return code === '40001' || code === '40P01'
}

export async function applyCoordinatedTokenHP(
  supabase: Awaited<ReturnType<typeof createClient>>,
  tokenId: string,
  sceneId: string,
  amount: number,
  mode: 'damage' | 'heal' | 'set',
  expectedHP?: number
) {
  if (
    !Number.isSafeInteger(amount) ||
    amount < 0 ||
    amount > 1_000_000 ||
    (mode === 'set' &&
      (typeof expectedHP !== 'number' || !Number.isSafeInteger(expectedHP) || expectedHP < 0))
  ) {
    return { error: 'Некорректное значение HP' }
  }

  const { data, error } = await supabase.rpc('p03_apply_token_hp', {
    p_token_id: tokenId,
    p_scene_id: sceneId,
    p_amount: amount,
    p_mode: mode,
    p_expected_hp: expectedHP ?? null,
  })
  if (isHPWriteConflict(error?.code)) {
    return { error: 'HP изменилось. Обновите данные токена и повторите действие.' }
  }
  if (error?.code === '42501') return { error: 'Нет прав на изменение HP' }
  if (error?.code === '22023') return { error: 'Некорректное значение HP' }
  if (error || typeof data !== 'number') return { error: 'Не удалось обновить HP' }

  return { success: true as const, hp: data }
}
