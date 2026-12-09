'use client'

import { useRef, useState, type FormEvent } from 'react'
import { Eye, ScrollText } from 'lucide-react'
import Image from 'next/image'
import { Button, Textarea } from '@/components/ui'
import { listSceneRevealImages, publishSceneReveal } from '@/lib/actions/scene-reveal'
import { useT } from '@/lib/i18n'
import CombatDrawer from './combat-drawer'

export default function SceneReveal({
  campaignId,
  sceneId,
}: {
  campaignId: string
  sceneId: string
}) {
  const t = useT()
  const [open, setOpen] = useState(false)
  const [loading, setLoading] = useState(false)
  const [pending, setPending] = useState(false)
  const [images, setImages] = useState<{ id: string; name: string }[]>([])
  const [handoutId, setHandoutId] = useState('')
  const [clue, setClue] = useState('')
  const [error, setError] = useState('')
  const [published, setPublished] = useState(false)
  const loadAttempt = useRef(0)
  const sending = useRef(false)
  const attempt = useRef<{ id: string; handoutId: string; clue: string } | null>(null)
  const image = images.find((item) => item.id === handoutId)

  async function load() {
    const request = ++loadAttempt.current
    setLoading(true)
    setError('')
    try {
      const result = await listSceneRevealImages(campaignId)
      if (request !== loadAttempt.current) return
      if (result.error) {
        setError(result.error)
        return
      }
      setImages(result.images)
      setHandoutId((previous) => {
        // Keep the original target for a safe retry if the first response was lost.
        if (attempt.current?.handoutId === previous) return previous
        return result.images.some((item) => item.id === previous)
          ? previous
          : (result.images[0]?.id ?? '')
      })
    } catch {
      if (request === loadAttempt.current) setError('load')
    } finally {
      if (request === loadAttempt.current) setLoading(false)
    }
  }

  function close() {
    if (sending.current) return
    ++loadAttempt.current
    setOpen(false)
  }

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const clean = clue.trim()
    if (sending.current || loading || !handoutId || !clean || clean.length > 500) return
    const id =
      attempt.current?.handoutId === handoutId && attempt.current.clue === clean
        ? attempt.current.id
        : crypto.randomUUID()
    attempt.current = { id, handoutId, clue: clean }
    sending.current = true
    setPending(true)
    setError('')
    try {
      const result = await publishSceneReveal(campaignId, sceneId, handoutId, id, clean)
      if (result.error) {
        setError(result.error)
        if (result.error === 'unavailable') {
          attempt.current = null
          setImages((previous) => previous.filter((item) => item.id !== handoutId))
          setHandoutId('')
        }
        return
      }
      attempt.current = null
      setPublished(true)
      setClue('')
      setHandoutId('')
      setImages([])
      setOpen(false)
    } catch {
      setError('uncertain')
    } finally {
      sending.current = false
      setPending(false)
    }
  }

  return (
    <>
      <Button
        variant="secondary"
        className="min-h-11"
        icon={<Eye size={16} aria-hidden="true" />}
        aria-haspopup="dialog"
        onClick={() => {
          setPublished(false)
          setOpen(true)
          void load()
        }}
      >
        {t('sceneReveal.title')}
      </Button>
      <span
        role="status"
        className={published ? 'px-2 text-xs text-[var(--accent-text)]' : 'sr-only'}
      >
        {published ? t('sceneReveal.published') : ''}
      </span>
      {open && (
        <CombatDrawer
          label={t('sceneReveal.title')}
          presentation="workspace"
          onClose={close}
          blocked={pending}
        >
          <form onSubmit={submit} className="mx-auto max-w-2xl space-y-4 p-4 sm:p-6">
            <header>
              <p className="text-xs font-semibold tracking-widest text-[var(--accent-text)] uppercase">
                {t('sceneReveal.kicker')}
              </p>
              <h2 className="mt-1 text-xl font-semibold">{t('sceneReveal.title')}</h2>
              <p className="mt-2 text-sm leading-6 text-[var(--text-secondary)]">
                {t('sceneReveal.explainer')}
              </p>
            </header>
            {loading ? (
              <p role="status" className="text-sm">
                {t('sceneReveal.loading')}
              </p>
            ) : (
              <>
                {(images.length > 0 || handoutId) && (
                  <label className="block text-sm font-medium">
                    {t('sceneReveal.image')}
                    <select
                      className="mt-2 min-h-11 w-full rounded-lg border border-[var(--border-default)] bg-[var(--bg-app)] p-2 text-[var(--text-primary)]"
                      value={handoutId}
                      disabled={pending}
                      onChange={(event) => {
                        setHandoutId(event.target.value)
                        setError('')
                      }}
                    >
                      <option value="">{t('sceneReveal.select')}</option>
                      {handoutId && !image && (
                        <option value={handoutId}>{t('sceneReveal.retryImage')}</option>
                      )}
                      {images.map((item) => (
                        <option key={item.id} value={item.id}>
                          {item.name}
                        </option>
                      ))}
                    </select>
                  </label>
                )}
                {image && (
                  <figure className="overflow-hidden rounded-xl border border-[var(--border-default)] bg-[var(--bg-app)]">
                    <div className="relative h-36 sm:h-48">
                      <Image
                        src={`/api/handouts/${image.id}/image`}
                        alt=""
                        fill
                        sizes="(max-width: 640px) 90vw, 600px"
                        className="object-contain"
                        unoptimized
                      />
                    </div>
                    <figcaption className="px-3 py-2 text-sm break-words">{image.name}</figcaption>
                  </figure>
                )}
                {!images.length && !handoutId && !error && (
                  <p className="rounded-lg border border-[var(--border-default)] p-3 text-sm text-[var(--text-secondary)]">
                    {t('sceneReveal.empty')}
                  </p>
                )}
                <Textarea
                  label={t('sceneReveal.clue')}
                  value={clue}
                  onChange={(event) => {
                    setClue(event.target.value)
                    setError('')
                  }}
                  placeholder={t('sceneReveal.example')}
                  readOnly={pending}
                  required
                  maxLength={500}
                  rows={3}
                />
              </>
            )}
            {error && (
              <p role="alert" className="text-sm text-[var(--danger-text)]">
                {t('sceneReveal.error.' + error)}
              </p>
            )}
            {error === 'load' && (
              <Button variant="secondary" type="button" onClick={() => void load()}>
                {t('sceneReveal.retry')}
              </Button>
            )}
            <div className="flex flex-wrap justify-end gap-2">
              <Button type="button" variant="secondary" onClick={close} disabled={pending}>
                {t('common.close')}
              </Button>
              <Button
                type="submit"
                icon={<ScrollText size={16} aria-hidden="true" />}
                disabled={loading || !handoutId || !clue.trim()}
                loading={pending}
              >
                {t('sceneReveal.publish')}
              </Button>
            </div>
          </form>
        </CombatDrawer>
      )}
    </>
  )
}
