import { t } from '@/i18n'
import type { AssignedRef, Priority, SosCategory } from '@/api/types'

// One digit system for the whole UI: Western digits (common in Algeria and in technical products).
const nf = new Intl.NumberFormat('ar-DZ', { numberingSystem: 'latn', maximumFractionDigits: 1 })
export const num = (n: number) => nf.format(n)

const MIN = 60_000, HOUR = 3_600_000, DAY = 86_400_000

export function ago(isoOrMs: string | number): string {
  const ms = typeof isoOrMs === 'number' ? isoOrMs : Date.parse(isoOrMs)
  const d = Math.max(0, Date.now() - ms)
  if (d < MIN) return t('time.just_now')
  if (d < HOUR) return t('time.min_ago', { n: Math.floor(d / MIN) })
  if (d < DAY) return t('time.hour_ago', { n: Math.floor(d / HOUR) })
  return t('time.day_ago', { n: Math.floor(d / DAY) })
}

export function daysAgoText(n: number): string {
  if (n <= 0) return t('deliver.dup_days_0')
  if (n === 1) return t('deliver.dup_days_1')
  return t('deliver.dup_days_n', { n })
}

/** 2026-12-05 → as is (ISO dates read the same in both directions). */
export const isoDay = (iso: string) => iso.slice(0, 10)
export function dateTime(iso: string) {
  const d = new Date(iso)
  const p = (x: number) => String(x).padStart(2, '0')
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())} ${p(d.getHours())}:${p(d.getMinutes())}`
}

export function daysUntil(isoDate: string): number {
  const today = new Date(); today.setHours(0, 0, 0, 0)
  return Math.round((Date.parse(isoDate + 'T00:00:00') - today.getTime()) / DAY)
}

export function hopsLabel(h: number) {
  if (h <= 0) return t('hops.direct')
  if (h === 1) return t('hops.one')
  if (h === 2) return t('hops.two')
  return t('hops.many', { n: h })
}

export function peopleLabel(n: number) {
  if (n === 1) return t('common.person1')
  if (n === 2) return t('common.person2')
  return t('common.people', { n })
}

export const catLabel = (c: SosCategory) => t(`categories.${c}`)
export const prioLabel = (p: Priority) => t(`priority.${p}`)

/** A short, readable household code for display only (the QR holds the full token). */
export const hhCode = (token: string) => 'HH-' + token.replace(/-/g, '').slice(0, 4).toUpperCase()
export const shortId = (id: string) => '#' + id.slice(0, 4).toUpperCase()

export function refName(ref: AssignedRef | null | undefined): string | null {
  if (ref === null || ref === undefined) return null
  if (typeof ref === 'number') return `#${ref}`
  return ref.display_name ?? ref.name ?? `#${ref.id}`
}
export function refId(ref: AssignedRef | null | undefined): number | null {
  if (ref === null || ref === undefined) return null
  return typeof ref === 'number' ? ref : ref.id
}
