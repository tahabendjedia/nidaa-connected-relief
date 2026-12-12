import { ApiError } from '@/api/client'
import { t } from '@/i18n'
import ar from '@/i18n/ar.json'

// Server `detail` strings shown in Arabic. Unknown ones fall back to a generic message by status.
const SERVER: Record<string, string> = ar.server_errors

export function errorText(e: unknown): string {
  if (e instanceof ApiError) {
    if (typeof e.detail === 'string' && SERVER[e.detail]) return SERVER[e.detail]
    // Structured details: {code: 'INSUFFICIENT_STOCK', ...}
    const code = (e.detail as { code?: unknown } | null)?.code
    if (typeof code === 'string' && SERVER[code]) return SERVER[code]
    if (e.status === 0) return t('errors.network')
    if (e.status === 403) return t('errors.forbidden')
    if (e.status === 404) return t('errors.not_found')
    if (e.status === 422) return t('errors.invalid')
  }
  return t('errors.generic')
}
