'use client'

import { useRef, useState, type FormEvent } from 'react'
import Link from 'next/link'
import { NotebookPen } from 'lucide-react'
import { Button, Textarea } from '@/components/ui'
import { createSceneNote } from '@/lib/actions/entities'
import { useT } from '@/lib/i18n'
import CombatDrawer from './combat-drawer'

export default function SceneQuickNote({
  campaignId,
  sceneId,
}: {
  campaignId: string
  sceneId: string
}) {
  const t = useT()
  const [open, setOpen] = useState(false)
  const [draft, setDraft] = useState('')
  const [pending, setPending] = useState(false)
  const [error, setError] = useState('')
  const [savedId, setSavedId] = useState<string>()
  const saving = useRef(false)
  const attempt = useRef<{ id: string; text: string } | null>(null)

  const close = () => {
    if (!saving.current) setOpen(false)
  }

  const save = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault()
    const text = draft.trim()
    if (!text || saving.current) return

    const id = attempt.current?.text === text ? attempt.current.id : crypto.randomUUID()
    attempt.current = { id, text }
    saving.current = true
    setPending(true)
    setError('')
    try {
      const result = await createSceneNote(campaignId, sceneId, id, text)
      if (result.error) {
        setError(t(`sceneNote.error.${result.error}`))
        return
      }
      attempt.current = null
      setSavedId(result.entityId)
      setDraft('')
      setOpen(false)
    } catch {
      setError(t('sceneNote.error.uncertain'))
    } finally {
      saving.current = false
      setPending(false)
    }
  }

  return (
    <>
      <Button
        variant="ghost"
        className="min-h-11"
        icon={<NotebookPen size={16} aria-hidden="true" />}
        aria-haspopup="dialog"
        onClick={() => setOpen(true)}
      >
        {t('sceneNote.title')}
      </Button>
      <span role="status" className={savedId ? 'px-2 text-xs' : 'sr-only'}>
        {savedId && (
          <Link
            href={`/campaign/${campaignId}/entities/${savedId}`}
            target="_blank"
            rel="noopener noreferrer"
            className="text-[var(--accent-text)] underline underline-offset-2"
          >
            {t('sceneNote.saved')}
          </Link>
        )}
      </span>
      {open && (
        <CombatDrawer
          label={t('sceneNote.title')}
          presentation="workspace"
          onClose={close}
          blocked={pending}
        >
          <form onSubmit={save} className="mx-auto max-w-xl space-y-4 p-4 sm:p-6">
            <header>
              <h2 className="text-lg font-semibold">{t('sceneNote.title')}</h2>
              <p className="mt-1 text-sm text-[var(--text-muted)]">{t('sceneNote.private')}</p>
            </header>
            <Textarea
              label={t('sceneNote.text')}
              value={draft}
              onChange={(event) => {
                setDraft(event.target.value)
                setError('')
              }}
              onKeyDown={(event) => {
                if (
                  event.key === 'Enter' &&
                  (event.ctrlKey || event.metaKey) &&
                  !event.nativeEvent.isComposing
                ) {
                  event.preventDefault()
                  event.currentTarget.form?.requestSubmit()
                }
              }}
              rows={5}
              required
              maxLength={5000}
              readOnly={pending}
            />
            {error && (
              <p role="alert" className="text-sm text-[var(--danger-text)]">
                {error}
              </p>
            )}
            <div className="flex flex-wrap justify-end gap-2">
              <Button type="button" variant="secondary" onClick={close} disabled={pending}>
                {t('common.close')}
              </Button>
              <Button type="submit" loading={pending} disabled={!draft.trim()}>
                {t('common.save')}
              </Button>
            </div>
          </form>
        </CombatDrawer>
      )}
    </>
  )
}
