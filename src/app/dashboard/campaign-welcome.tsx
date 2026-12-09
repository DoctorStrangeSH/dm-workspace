import { TableArtwork, TableIcon } from '@/components/table-art/table-art'
import styles from './campaign-welcome.module.css'

export function CampaignWelcome({
  label,
  title,
  description,
  totalLabel,
  total,
}: {
  label: string
  title: string
  description: string
  totalLabel: string
  total: number
}) {
  return (
    <TableArtwork className={styles.welcome} labelledBy="campaign-welcome-title">
      <div>
        <p className={styles.eyebrow}>{label}</p>
        <h2 id="campaign-welcome-title">{title}</h2>
        <p className={styles.description}>{description}</p>
      </div>
      <div className={styles.campaigns}>
        <TableIcon name="journal" size={44} />
        <dl>
          <dt>{totalLabel}</dt>
          <dd>{total}</dd>
        </dl>
      </div>
    </TableArtwork>
  )
}
