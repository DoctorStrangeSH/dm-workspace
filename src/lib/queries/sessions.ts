import { createClient } from '@/lib/supabase/server'
import type { SessionWithRsvp } from '@/lib/types'
import { recapColumns, type SessionRecap } from '@/lib/sessions/recap'

export async function getSessions(campaignId: string): Promise<SessionWithRsvp[]> {
  const supabase = await createClient()

  const { data, error } = await supabase
    .from('sessions')
    .select(
      `
      *,
      rsvps:session_rsvp (*),
      creator:profiles!sessions_created_by_fkey (id, username, display_name)
    `
    )
    .eq('campaign_id', campaignId)
    .order('starts_at', { ascending: true })

  if (error) {
    console.error('getSessions error:', error)
    return []
  }

  return (data ?? []) as SessionWithRsvp[]
}

export async function getSessionRecaps(
  campaignId: string,
  isDm: boolean
): Promise<Record<string, SessionRecap> | null> {
  const supabase = await createClient()
  const query = supabase
    .from('session_recaps')
    .select(`${recapColumns}, sessions!inner()`)
    .eq('sessions.campaign_id', campaignId)
  if (!isDm) query.eq('published', true)
  const { data, error } = await query
  if (error) {
    console.error('getSessionRecaps error:', error.code)
    return null
  }
  return Object.fromEntries((data ?? []).map((recap) => [recap.session_id, recap]))
}
