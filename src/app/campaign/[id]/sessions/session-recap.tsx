'use client'

import { useEffect, useId, useRef, useState } from 'react'
import { Button, Textarea } from '@/components/ui'
import { useT } from '@/lib/i18n'
import { saveSessionRecap } from '@/lib/actions/session-recaps'
import {
  recapFields,
  recapMaxLength,
  type RecapContent,
  type RecapMode,
  type SessionRecap,
} from '@/lib/sessions/recap'

export function SessionRecapPanel({
  campaignId,
  sessionId,
  initialRecap,
  isDm,
}: {
  campaignId: string
  sessionId: string
  initialRecap?: SessionRecap
  isDm: boolean
}) {
  const t = useT()
  const editorId = useId()
  const titleId = useId()
  const editTrigger = useRef<HTMLButtonElement>(null)
  const [lastSaved, setLastSaved] = useState<SessionRecap>()
  const [editing, setEditing] = useState(false)
  const recap =
    lastSaved && lastSaved.revision >= (initialRecap?.revision ?? 0) ? lastSaved : initialRecap
  if (!isDm && !recap?.published) return null

  return (
    <section
      aria-labelledby={titleId}
      className="mt-4 border-t border-[var(--border-default)] pt-3"
    >
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h4 id={titleId} className="font-semibold text-[var(--text-primary)]">
          {t('sessions.recap.title')}
        </h4>
        {isDm && (
          <Button
            ref={editTrigger}
            variant="secondary"
            className={editing ? 'hidden' : 'min-h-11'}
            aria-controls={editorId}
            aria-expanded={editing}
            onClick={() => setEditing(true)}
          >
            {t(recap ? 'sessions.recap.edit' : 'sessions.recap.add')}
          </Button>
        )}
      </div>
      {isDm && (
        <p role="status" className="mt-1 text-sm text-[var(--text-muted)]">
          {t(recap?.published ? 'sessions.recap.published' : 'sessions.recap.private')}
        </p>
      )}
      {!editing && recap && (
        <dl className="mt-3 space-y-3">
          {recapFields
            .filter((field) => recap[field])
            .map((field) => (
              <div key={field}>
                <dt className="text-sm font-semibold text-[var(--text-secondary)]">
                  {t(`sessions.recap.${field}`)}
                </dt>
                <dd className="mt-1 text-sm [overflow-wrap:anywhere] whitespace-pre-wrap text-[var(--text-primary)]">
                  {recap[field]}
                </dd>
              </div>
            ))}
        </dl>
      )}
      {editing && (
        <RecapEditor
          id={editorId}
          campaignId={campaignId}
          sessionId={sessionId}
          recap={recap}
          onSave={setLastSaved}
          onClose={() => {
            setEditing(false)
            requestAnimationFrame(() => editTrigger.current?.focus())
          }}
        />
      )}
    </section>
  )
}

function RecapEditor({
  id,
  campaignId,
  sessionId,
  recap,
  onSave,
  onClose,
}: {
  id: string
  campaignId: string
  sessionId: string
  recap?: SessionRecap
  onSave: (recap: SessionRecap) => void
  onClose: () => void
}) {
  const t = useT()
  const [content, setContent] = useState<RecapContent>({
    events: recap?.events ?? '',
    decisions: recap?.decisions ?? '',
    next_steps: recap?.next_steps ?? '',
  })
  const [snapshot, setSnapshot] = useState(recap)
  const [error, setError] = useState('')
  const [status, setStatus] = useState('')
  const [pending, setPending] = useState<RecapMode>()
  const submitting = useRef(false)
  const firstField = useRef<HTMLTextAreaElement>(null)
  const canSave = recapFields.some((field) => content[field].trim())
  useEffect(() => firstField.current?.focus(), [])

  const save = async (mode: RecapMode) => {
    if (submitting.current) return
    submitting.current = true
    setPending(mode)
    setError('')
    setStatus('')
    try {
      const result = await saveSessionRecap(
        campaignId,
        sessionId,
        snapshot?.revision ?? 0,
        mode,
        content
      )
      if (result.error) {
        setError(t(`sessions.recap.error.${result.error}`))
        return
      }
      setSnapshot(result.recap)
      onSave(result.recap)
      setStatus(t(`sessions.recap.confirm.${mode}`))
    } catch {
      setError(t('sessions.recap.error.save'))
    } finally {
      submitting.current = false
      setPending(undefined)
    }
  }

  return (
    <div id={id} className="mt-3 space-y-3">
      {recapFields.map((field) => (
        <Textarea
          key={field}
          ref={field === 'events' ? firstField : undefined}
          label={t(`sessions.recap.${field}`)}
          value={content[field]}
          onChange={(event) => {
            setContent({ ...content, [field]: event.target.value })
            setStatus('')
          }}
          rows={3}
          maxLength={recapMaxLength}
          readOnly={!!pending}
        />
      ))}
      {status && (
        <p role="status" className="text-sm text-[var(--success-text)]">
          {status}
        </p>
      )}
      {error && (
        <p role="alert" className="text-sm text-[var(--danger-text)]">
          {error}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <Button
          type="button"
          className="min-h-11"
          disabled={!canSave || !!pending}
          loading={pending === 'publish'}
          onClick={() => save('publish')}
        >
          {t(snapshot?.published ? 'sessions.recap.update' : 'sessions.recap.publish')}
        </Button>
        {snapshot?.published ? (
          <Button
            type="button"
            variant="secondary"
            className="min-h-11"
            disabled={!!pending}
            loading={pending === 'unpublish'}
            onClick={() => save('unpublish')}
          >
            {t('sessions.recap.unpublish')}
          </Button>
        ) : (
          <Button
            type="button"
            variant="secondary"
            className="min-h-11"
            disabled={!canSave || !!pending}
            loading={pending === 'draft'}
            onClick={() => save('draft')}
          >
            {t('sessions.recap.saveDraft')}
          </Button>
        )}
        <Button
          type="button"
          variant="ghost"
          className="min-h-11"
          disabled={!!pending}
          onClick={onClose}
        >
          {t('common.close')}
        </Button>
      </div>
    </div>
  )
}
