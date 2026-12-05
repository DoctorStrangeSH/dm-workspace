export const recapFields = ['events', 'decisions', 'next_steps'] as const
export const recapMaxLength = 2000
export const recapColumns = 'session_id, events, decisions, next_steps, published, revision'

export type RecapContent = Record<(typeof recapFields)[number], string>
export type SessionRecap = RecapContent & {
  session_id: string
  published: boolean
  revision: number
}
export type RecapMode = 'draft' | 'publish' | 'unpublish'
