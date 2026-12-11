import type * as React from 'react'
import { AlertCircle, Droplet, HeartPulse, Inbox, Loader2, Siren, Tent, UtensilsCrossed } from 'lucide-react'
import { cn } from '@/lib/utils'
import { t } from '@/i18n'
import { daysUntil, hopsLabel } from '@/lib/format'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import type { InventoryLot, Priority, RequestStatus, SosCategory } from '@/api/types'

// ---------- brand ----------
export function LogoMark({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 32 32" className={cn('size-8', className)} aria-hidden>
      <rect width="32" height="32" rx="8" fill="var(--brand)" />
      <path d="M16 6c2.6 3 2.6 7 0 10-2.6-3-2.6-7 0-10Zm0 20c-2.6-3-2.6-7 0-10 2.6 3 2.6 7 0 10ZM6 16c3-2.6 7-2.6 10 0-3 2.6-7 2.6-10 0Zm20 0c-3 2.6-7 2.6-10 0 3-2.6 7-2.6 10 0Z" fill="#fff" />
    </svg>
  )
}

export function Logo({ className, light }: { className?: string; light?: boolean }) {
  return (
    <div className={cn('flex items-center gap-2.5', className)}>
      <LogoMark />
      <span className={cn('font-heading text-xl font-medium', light && 'text-white')}>{t('app.name')}</span>
    </div>
  )
}

// ---------- priority / category / status ----------
const P_TEXT: Record<Priority, string> = { 1: 'text-p1', 2: 'text-p2', 3: 'text-p3' }
const P_BG: Record<Priority, string> = { 1: 'bg-p1', 2: 'bg-p2', 3: 'bg-p3' }
const P_SOFT: Record<Priority, string> = { 1: 'bg-p1-bg text-p1', 2: 'bg-p2-bg text-p2', 3: 'bg-p3-bg text-p3' }

/** Colour is never alone: dot + number + word. */
export function PriorityBadge({ p, compact }: { p: Priority; compact?: boolean }) {
  return (
    <span className={cn('inline-flex items-center gap-1.5 rounded-md px-2 py-0.5 text-xs font-medium', P_SOFT[p])}>
      <span className="num">{p}</span>
      {compact ? null : <span>{t(`priority.${p}`)}</span>}
    </span>
  )
}
export function PriorityDot({ p, className }: { p: Priority; className?: string }) {
  return <span className={cn('inline-block size-2 rounded-full', P_BG[p], className)} aria-hidden />
}
export const priorityColorVar = (p: Priority) => (p === 1 ? 'var(--p1)' : p === 2 ? 'var(--p2)' : 'var(--p3)')
export { P_TEXT }

const CAT_ICON: Record<SosCategory, typeof Droplet> = {
  MEDICAL: HeartPulse, WATER: Droplet, FOOD: UtensilsCrossed, SHELTER: Tent, TRAPPED: Siren,
}
export function CategoryIcon({ c, className }: { c: SosCategory; className?: string }) {
  const I = CAT_ICON[c]
  return <I className={cn('size-4', className)} aria-hidden />
}
/** Neutral icon tile: icons take the text colour; meaning comes from words and the priority badge. */
export function CategoryTile({ c, className, tone }: { c: SosCategory; className?: string; tone?: Priority }) {
  return (
    <span className={cn('grid size-9 shrink-0 place-items-center rounded-md bg-muted text-foreground', tone === 1 && 'bg-p1-bg text-p1', className)}>
      <CategoryIcon c={c} />
    </span>
  )
}

export function StatusBadge({ s }: { s: RequestStatus }) {
  const v = s === 'OPEN' ? 'outline' : s === 'ASSIGNED' ? 'accent' : 'success'
  return <Badge variant={v}>{t(`status.${s}`)}</Badge>
}

/** Signature detail: one dot per phone the SOS crossed before reaching the server. */
export function HopTrail({ hops, className }: { hops: number; className?: string }) {
  return (
    <span className={cn('inline-flex items-center gap-2 text-[13px] text-muted-foreground', className)}>
      <span>{hopsLabel(hops)}</span>
      {hops > 0 ? (
        <span className="inline-flex items-center gap-1" aria-hidden>
          {Array.from({ length: Math.min(hops, 7) }, (_, i) => <span key={i} className="size-1 rounded-full bg-muted-foreground" />)}
        </span>
      ) : null}
    </span>
  )
}

export function LotStateBadge({ lot }: { lot: InventoryLot }) {
  if (lot.is_expired) return <Badge variant="destructive">{t('stock.badge_expired')}</Badge>
  if (lot.is_expiring && lot.expiry_date) return <Badge variant="warning">{t('stock.badge_expiring', { n: Math.max(0, daysUntil(lot.expiry_date)) })}</Badge>
  if (lot.is_low) return <Badge variant="outline">{t('stock.badge_low')}</Badge>
  return <Badge variant="secondary">{t('stock.badge_ok')}</Badge>
}

// ---------- page scaffolding ----------
export function PageHeader({ title, subtitle, actions, className }: { title: React.ReactNode; subtitle?: React.ReactNode; actions?: React.ReactNode; className?: string }) {
  return (
    <div className={cn('flex flex-wrap items-end justify-between gap-4', className)}>
      <div className="grid gap-1">
        <h1 className="text-2xl">{title}</h1>
        {subtitle ? <p className="text-sm text-muted-foreground">{subtitle}</p> : null}
      </div>
      {actions ? <div className="flex flex-wrap items-center gap-2">{actions}</div> : null}
    </div>
  )
}

export function Kpi({ label, value, hint, emphasis, className }: { label: React.ReactNode; value: React.ReactNode; hint?: React.ReactNode; emphasis?: boolean; className?: string }) {
  return (
    <div className={cn('grid content-start gap-1 px-5 py-4', emphasis && 'bg-p1-bg/60', className)}>
      <span className={cn('text-[13px] text-muted-foreground', emphasis && 'text-p1')}>{label}</span>
      <span className={cn('num text-3xl font-medium leading-9', emphasis && 'text-p1')}>{value}</span>
      {hint ? <span className="text-[13px] text-muted-foreground">{hint}</span> : null}
    </div>
  )
}

export function KpiStrip({ children, className }: { children: React.ReactNode; className?: string }) {
  return <div className={cn('grid divide-y overflow-hidden rounded-lg border bg-card sm:grid-flow-col sm:auto-cols-fr sm:divide-x sm:divide-y-0 sm:divide-x-reverse', className)}>{children}</div>
}

export function EmptyState({ text, icon: Icon = Inbox, className }: { text: React.ReactNode; icon?: typeof Inbox; className?: string }) {
  return (
    <div className={cn('grid place-items-center gap-3 px-6 py-14 text-center text-sm text-muted-foreground', className)}>
      <Icon className="size-6" aria-hidden />
      <p>{text}</p>
    </div>
  )
}

export function LoadingState({ className }: { className?: string }) {
  return (
    <div className={cn('grid place-items-center py-14 text-muted-foreground', className)} role="status">
      <Loader2 className="size-5 animate-spin" aria-hidden />
      <span className="sr-only">{t('common.loading')}</span>
    </div>
  )
}

export function ErrorState({ text, onRetry, className }: { text: string; onRetry?: () => void; className?: string }) {
  return (
    <div className={cn('grid place-items-center gap-3 px-6 py-12 text-center text-sm', className)} role="alert">
      <AlertCircle className="size-6 text-destructive" aria-hidden />
      <p>{text}</p>
      {onRetry ? <Button variant="outline" size="sm" onClick={onRetry}>{t('common.retry')}</Button> : null}
    </div>
  )
}

/** A quiet inline alert (shadcn Alert look, right to left). */
export function InlineAlert({ icon: Icon = AlertCircle, title, children, tone = 'default', className }: { icon?: typeof AlertCircle; title?: React.ReactNode; children?: React.ReactNode; tone?: 'default' | 'destructive' | 'info'; className?: string }) {
  return (
    <div role="alert" className={cn('flex gap-3 rounded-lg border bg-card px-4 py-3 text-sm', tone === 'destructive' && 'border-destructive/40 text-destructive', tone === 'info' && 'bg-muted/60')}>
      <Icon className={cn('mt-0.5 size-4 shrink-0', tone === 'default' || tone === 'info' ? 'text-muted-foreground' : '')} aria-hidden />
      <div className={cn('grid gap-0.5', className)}>
        {title ? <p className="font-medium">{title}</p> : null}
        {children ? <div className={cn(tone === 'destructive' ? 'text-destructive/90' : 'text-muted-foreground')}>{children}</div> : null}
      </div>
    </div>
  )
}
