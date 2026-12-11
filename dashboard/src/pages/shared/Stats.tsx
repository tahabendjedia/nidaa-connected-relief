import { t } from '@/i18n'
import { endpoints } from '@/api/endpoints'
import { useApi } from '@/lib/useApi'
import { errorText } from '@/lib/errors'
import { num } from '@/lib/format'
import { ErrorState, Kpi, KpiStrip, LoadingState, PageHeader } from '@/components/domain'

/** W14: only the seven numbers GET /stats returns, plus the open → assigned → delivered split. */
export default function Stats() {
  const { data: s, error, loading, reload } = useApi(() => endpoints.stats(), [], 10_000)
  if (loading && !s) return <LoadingState />
  if (error || !s) return <ErrorState text={errorText(error)} onRetry={reload} />
  const total = s.open_sos + s.assigned_sos + s.delivered_sos
  const parts = [
    { key: 'open_sos', value: s.open_sos, cls: 'bg-p1' },
    { key: 'assigned_sos', value: s.assigned_sos, cls: 'bg-primary' },
    { key: 'delivered_sos', value: s.delivered_sos, cls: 'bg-muted-foreground' },
  ] as const

  return (
    <div className="grid gap-6">
      <PageHeader title={t('stats.title')} subtitle={t('stats.subtitle')} />

      <section className="grid gap-4 rounded-lg border p-5">
        <div className="flex items-baseline justify-between">
          <h2 className="text-base">{t('stats.flow')}</h2>
          <span className="num text-sm text-muted-foreground">{t('stats.total', { n: total })}</span>
        </div>
        <div className="flex h-3 w-full overflow-hidden rounded-full bg-muted" role="img" aria-label={t('stats.flow')}>
          {parts.map(p => (total ? <span key={p.key} className={p.cls} style={{ width: `${(p.value / total) * 100}%` }} /> : null))}
        </div>
        <div className="grid gap-4 sm:grid-cols-3">
          {parts.map(p => (
            <div key={p.key} className="grid gap-1">
              <span className="flex items-center gap-2 text-[13px] text-muted-foreground"><span className={`size-2 rounded-full ${p.cls}`} />{t(`stats.${p.key}`)}</span>
              <span className="num text-3xl font-medium">{num(p.value)}</span>
            </div>
          ))}
        </div>
      </section>

      <KpiStrip>
        <Kpi label={t('stats.families_served')} value={num(s.families_served)} />
        <Kpi label={t('stats.avg_hops')} value={num(s.avg_hops)} hint={t('stats.avg_hops_hint')} />
        <Kpi label={t('stats.duplicates_blocked')} value={num(s.duplicates_blocked)} hint={t('stats.duplicates_hint')} />
        <Kpi label={t('stats.expiring_items')} value={num(s.expiring_items)} hint={t('stats.expiring_hint')} />
      </KpiStrip>
    </div>
  )
}
