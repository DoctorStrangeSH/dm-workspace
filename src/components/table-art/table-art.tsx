import type { ReactNode } from 'react'
import styles from './table-art.module.css'

export function TableArtwork({
  className,
  children,
  labelledBy,
}: {
  className: string
  children: ReactNode
  labelledBy: string
}) {
  return (
    <section className={`${styles.artwork} ${className}`} aria-labelledby={labelledBy}>
      {children}
    </section>
  )
}

export function TableIcon({
  name,
  size = 40,
}: {
  name: 'die' | 'journal' | 'party' | 'map'
  size?: number
}) {
  return (
    <span
      aria-hidden="true"
      className={`${styles.icon} ${styles[name]}`}
      style={{ width: size, height: size }}
    />
  )
}
