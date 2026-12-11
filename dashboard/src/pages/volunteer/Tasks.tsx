import { Link } from 'react-router'
import { MapPin, Navigation, ScanLine } from 'lucide-react'
import { t } from '@/i18n'
import { endpoints } from '@/api/endpoints'
import { useAuth } from '@/auth/AuthContext'
import { useApi } from '@/lib/useApi'
import { errorText } from '@/lib/errors'
import { ago, catLabel, num, peopleLabel, shortId } from '@/lib/format'
import { cn } from '@/lib/utils'
import { Button } from '@/components/ui/button'
import { CategoryTile, EmptyState, ErrorState, HopTrail, LoadingState, PriorityBadge, StatusBadge } from '@/components/domain'
import { PhoneHeader } from './PhoneHeader'
import type { RequestItem } from '@/api/types'

function TaskCard({ r }: { r: RequestItem }) {
  const done = r.status === 'DELIVERED'
  const maps = r.lat != null && r.lon != null ? `https://www.openstreetmap.org/directions?to=${r.lat}%2C${r.lon}#map=16/${r.lat}/${r.lon}` : null
  return (
    <article className={cn('grid gap-4 rounded-xl border bg-card p-4', done && 'opacity-70')}>
      <div className="flex items-start gap-3">
        <CategoryTile c={r.category} tone={r.priority === 1 ? 1 : undefined} />
        <div className="grid min-w-0 flex-1 gap-1">
          <div className="flex items-center gap-2">
            <h3 className="font-medium">{catLabel(r.category)} · {peopleLabel(r.people_count)}</h3>
          </div>
          <div className="flex flex-wrap items-center gap-2 text-[13px] text-muted-foreground">
            <bdi className="num">{shortId(r.message_id)}</bdi>
            <span>{ago(r.received_at)}</span>
          </div>
        </div>
        {done ? <StatusBadge s={r.status} /> : <PriorityBadge p={r.priority} />}
      </div>
      {r.note ? <p className="rounded-lg bg-muted px-3 py-2 text-sm">{r.note}</p> : null}
      <div className="flex flex-wrap items-center justify-between gap-2 text-[13px] text-muted-foreground">
        <span className="flex items-center gap-1.5"><MapPin className="size-3.5" />{r.lat != null && r.lon != null ? <bdi className="num">{r.lat.toFixed(4)}, {r.lon.toFixed(4)}</bdi> : t('detail.no_location')}</span>
        <HopTrail hops={r.hops} />
      </div>
      {done ? null : (
        <div className="grid grid-cols-2 gap-2">
          <Button asChild size="lg"><Link to={`/v/scan?request=${encodeURIComponent(r.message_id)}`}><ScanLine />{t('tasks.deliver')}</Link></Button>
          {maps ? (
            <Button asChild size="lg" variant="outline"><a href={maps} target="_blank" rel="noreferrer"><Navigation />{t('tasks.directions')}</a></Button>
          ) : <Button size="lg" variant="outline" disabled><Navigation />{t('tasks.directions')}</Button>}
        </div>
      )}
    </article>
  )
}

/** VO-02 · W5. The volunteer's assigned SOS, most urgent first. */
export default function Tasks() {
  const { user } = useAuth()
  const tasks = useApi(() => endpoints.myTasks(), [], 10_000)
  const list = [...(tasks.data ?? [])].sort((a, b) => Number(a.status === 'DELIVERED') - Number(b.status === 'DELIVERED') || a.priority - b.priority || a.received_at.localeCompare(b.received_at))
  const active = list.filter(r => r.status === 'ASSIGNED').length
  const doneToday = list.filter(r => r.status === 'DELIVERED').length

  return (
    <div className="grid gap-5">
      <PhoneHeader title={t('tasks.title')} subtitle={user?.display_name} online={!tasks.error} />
      <div className="grid gap-5 px-4">
        <div className="grid grid-cols-2 gap-3">
          <div className="rounded-xl border bg-card p-4"><p className="text-[13px] text-muted-foreground">{t('tasks.active')}</p><p className="num text-2xl font-medium">{num(active)}</p></div>
          <div className="rounded-xl border bg-card p-4"><p className="text-[13px] text-muted-foreground">{t('tasks.done_today')}</p><p className="num text-2xl font-medium">{num(doneToday)}</p></div>
        </div>
        {tasks.loading && !tasks.data ? <LoadingState /> : tasks.error && !tasks.data ? <ErrorState text={errorText(tasks.error)} onRetry={tasks.reload} /> : !list.length ? (
          <EmptyState text={t('tasks.empty')} className="rounded-xl border border-dashed bg-card py-12" />
        ) : (
          <section className="grid gap-3">
            <h2 className="text-sm font-medium text-muted-foreground">{t('tasks.list')}</h2>
            {list.map(r => <TaskCard key={r.message_id} r={r} />)}
          </section>
        )}
      </div>
    </div>
  )
}
