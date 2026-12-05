'use server'

import { revalidatePath } from 'next/cache'
import { getCampaignAccess } from '@/lib/queries/access'
import { createClient } from '@/lib/supabase/server'
import { sessionWindow } from '@/lib/sessions/planning'
import {
  recapColumns,
  recapFields,
  recapMaxLength,
  type RecapContent,
  type RecapMode,
  type SessionRecap,
} from '@/lib/sessions/recap'

export async function saveSessionRecap(
  campaignId: string,
  sessionId: string,
  revision: number,
  mode: RecapMode,
  content: RecapContent
) {
  const { isDm } = await getCampaignAccess(campaignId)
  if (!isDm) return { error: 'forbidden' as const }

  if (
    (mode !== 'draft' && mode !== 'publish' && mode !== 'unpublish') ||
    !Number.isInteger(revision) ||
    revision < 0 ||
    revision >= 2_147_483_647 ||
    (mode === 'unpublish' && revision === 0)
  ) {
    return { error: 'invalid' as const }
  }

  const updates: Partial<RecapContent> & { published: boolean; revision: number } = {
    published: mode === 'publish',
    revision: revision + 1,
  }
  if (mode !== 'unpublish') {
    if (!content || typeof content !== 'object') return { error: 'invalid' as const }
    for (const field of recapFields) {
      const value = content[field]
      if (typeof value !== 'string' || value.length > recapMaxLength) {
        return { error: 'invalid' as const }
      }
      updates[field] = value.trim()
    }
    if (!recapFields.some((field) => updates[field])) return { error: 'invalid' as const }
  }

  const supabase = await createClient()
  const { data: session, error: sessionError } = await supabase
    .from('sessions')
    .select('id, starts_at, duration_minutes')
    .eq('campaign_id', campaignId)
    .eq('id', sessionId)
    .maybeSingle()
  if (sessionError) return { error: 'save' as const }
  const timing = session && sessionWindow(session)
  if (!timing || timing.end > Date.now()) return { error: 'unavailable' as const }

  const recaps = supabase.from('session_recaps')
  const write = () => {
    if (revision === 0) return recaps.insert({ session_id: session.id, ...updates })
    const update = recaps.update(updates).eq('session_id', session.id).eq('revision', revision)
    if (mode !== 'publish') update.eq('published', mode === 'unpublish')
    return update
  }

  const { data, error } = await write().select(recapColumns).maybeSingle<SessionRecap>()
  if (error?.code === '23505' || (!error && !data)) return { error: 'conflict' as const }
  if (error || !data) return { error: 'save' as const }

  revalidatePath(`/campaign/${campaignId}/sessions`)
  return { recap: data }
}
