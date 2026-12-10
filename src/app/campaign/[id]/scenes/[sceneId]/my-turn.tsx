'use client'

import { useState } from 'react'
import { CornerDownLeft, Dices } from 'lucide-react'
import { Button } from '@/components/ui'
import { useT } from '@/lib/i18n'
import type { Character } from '@/lib/types'
import CharacterActionDock, {
  type DockRoll,
} from '../../characters/[characterId]/character-action-dock'
import CombatDrawer from './combat-drawer'

export default function MyTurn({ character }: { character: Character }) {
  const t = useT()
  const [open, setOpen] = useState(false)
  const [recentRolls, setRecentRolls] = useState<DockRoll[]>([])
  const latest = recentRolls[0]
  return (
    <>
      <div className="flex min-w-0 flex-wrap items-center gap-2 border-b border-[var(--border-default)] bg-[var(--accent-subtle)] p-2">
        <Button
          className="min-h-11 scroll-mt-24"
          aria-haspopup="dialog"
          icon={<Dices size={16} aria-hidden="true" />}
          onClick={(event) => {
            if (window.matchMedia('(max-width: 767px)').matches) {
              event.currentTarget.scrollIntoView({ block: 'start', inline: 'nearest' })
            }
            setOpen(true)
          }}
        >
          {t('map.myTurn')}
        </Button>
        {latest && (
          <p
            role="status"
            className="max-w-full min-w-0 rounded-lg border border-[var(--border-default)] bg-[var(--bg-surface)] px-2.5 py-1 text-xs break-words text-[var(--text-primary)]"
          >
            {t('map.lastTurnRoll', { name: latest.label, total: latest.total })}
          </p>
        )}
      </div>
      {open && (
        <CombatDrawer
          presentation="turn"
          label={t('map.myTurn')}
          blocked={false}
          onClose={() => setOpen(false)}
        >
          <div className="sticky top-0 z-10 flex items-start justify-between gap-3 border-b border-[var(--border-default)] bg-[var(--bg-elevated)] p-3">
            <div className="min-w-0">
              <p className="text-xs font-semibold tracking-widest text-[var(--accent-text)] uppercase">
                {t('map.myTurn')}
              </p>
              <h2 className="font-semibold break-words">{character.name}</h2>
            </div>
            <Button
              className="min-h-11 shrink-0"
              variant="secondary"
              icon={<CornerDownLeft size={16} aria-hidden="true" />}
              onClick={() => setOpen(false)}
            >
              {t('map.backToMap')}
            </Button>
          </div>
          <div className="p-3">
            <CharacterActionDock
              data={character.data_json}
              recentRolls={recentRolls}
              onRoll={(roll) => setRecentRolls((previous) => [roll, ...previous].slice(0, 5))}
            />
          </div>
        </CombatDrawer>
      )}
    </>
  )
}
