'use client'

import { ChevronsRight, X } from 'lucide-react'
import { useEffect, useId, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import Image from 'next/image'
import { useRealtimeHandouts } from '@/lib/hooks/use-realtime-handouts'
import { useT } from '@/lib/i18n'
import type { Handout } from '@/lib/types'
import type { VisibleHandout } from '@/lib/realtime/visible-handout'
import styles from './handout-viewer.module.css'

interface Props {
  campaignId: string
  initialHandouts: Handout[]
}

export function HandoutViewer({ campaignId, initialHandouts }: Props) {
  const { activeHandout } = useRealtimeHandouts({ campaignId, initialHandouts })
  const [dismissedId, setDismissedId] = useState<string | null>(null)
  const [previousId, setPreviousId] = useState<string | null>(null)
  const [host, setHost] = useState<Element | null>(null)
  const activeId = activeHandout?.id ?? null
  if (previousId !== activeId) {
    setPreviousId(activeId)
    setDismissedId(null)
  }

  useEffect(() => {
    const sync = () => setHost(document.fullscreenElement ?? document.body)
    sync()
    document.addEventListener('fullscreenchange', sync)
    return () => document.removeEventListener('fullscreenchange', sync)
  }, [])

  if (!host || !activeHandout || dismissedId === activeId) return null
  return createPortal(
    <HandoutPresentation
      key={activeHandout.id}
      handout={activeHandout}
      dismiss={() => setDismissedId(activeHandout.id)}
    />,
    host
  )
}

export function HandoutPresentation({
  handout,
  dismiss,
}: {
  handout: VisibleHandout
  dismiss: () => void
}) {
  const t = useT()
  const titleId = useId()
  const dialog = useRef<HTMLDialogElement>(null)
  const closeButton = useRef<HTMLButtonElement>(null)
  const [phase, setPhase] = useState<'waiting' | 'opening' | 'open' | 'failed'>('waiting')
  const [fast, setFast] = useState(false)
  const skipped = useRef(false)

  useEffect(() => {
    const modal = dialog.current
    if (!modal) return
    modal.showModal()
    closeButton.current?.focus({ preventScroll: true })
    return () => {
      modal.close()
    }
  }, [])

  function reveal() {
    setPhase(
      skipped.current || matchMedia('(prefers-reduced-motion: reduce)').matches ? 'open' : 'opening'
    )
  }

  function complete() {
    skipped.current = true
    setFast(true)
    if (phase === 'opening') setPhase('open')
  }

  return (
    <dialog
      ref={dialog}
      className={styles.stage}
      aria-labelledby={titleId}
      data-phase={phase}
      onCancel={(event) => {
        event.preventDefault()
        dismiss()
      }}
    >
      <div className={styles.atmosphere} aria-hidden="true" />
      <header className={styles.controls}>
        <p>{t('sceneReveal.screen.kicker')}</p>
        <div>
          {!fast && (phase === 'waiting' || phase === 'opening') && (
            <button type="button" onClick={complete}>
              <ChevronsRight size={17} aria-hidden="true" />
              {t('sceneReveal.screen.skip')}
            </button>
          )}
          <button
            type="button"
            ref={closeButton}
            onClick={dismiss}
            aria-label={t('common.close')}
            title={t('common.close')}
          >
            <X size={19} aria-hidden="true" />
          </button>
        </div>
      </header>

      <div className={styles.composition}>
        <figure className={styles.plate} aria-busy={phase === 'waiting'}>
          <div className={styles.field}>
            <Image
              src={`/api/handouts/${handout.id}/image`}
              alt={handout.name}
              fill
              sizes="(max-width: 700px) 94vw, 78vw"
              className={styles.image}
              loading="eager"
              unoptimized
              onLoad={reveal}
              onError={() => setPhase('failed')}
            />
            <i aria-hidden="true" className={styles.veil} />
            <i aria-hidden="true" className={styles.light} />
            <span className={styles.seal} aria-hidden="true">
              <i />
            </span>
            {phase === 'waiting' && (
              <p className={styles.notice} role="status">
                {t('sceneReveal.screen.waiting')}
              </p>
            )}
            {phase === 'failed' && (
              <p className={styles.notice} role="alert">
                {t('sceneReveal.screen.failed')}
              </p>
            )}
          </div>
          <figcaption className={styles.caption}>
            <span className={styles.label} aria-hidden="true">
              {t('sceneReveal.screen.caption')}
            </span>
            <h2 id={titleId}>{handout.name}</h2>
          </figcaption>
        </figure>
      </div>
      <span
        aria-hidden="true"
        className={styles.end}
        onAnimationEnd={() => {
          if (phase === 'opening') setPhase('open')
        }}
      />
    </dialog>
  )
}
