import { useMemo, useState } from 'react'
import { Search } from 'lucide-react'
import { t } from '@/i18n'
import { endpoints } from '@/api/endpoints'
import { useAuth } from '@/auth/AuthContext'
import { useApi } from '@/lib/useApi'
import { errorText } from '@/lib/errors'
import { ago, catLabel, num, peopleLabel, refId, refName, shortId } from '@/lib/format'
import { cn } from '@/lib/utils'
import { Input } from '@/components/ui/input'
import { Segmented } from '@/components/ui/segmented'
import { Badge } from '@/components/ui/badge'
import { CategoryTile, EmptyState, ErrorState, HopTrail, Kpi, KpiStrip, LoadingState, PageHeader, PriorityDot, StatusBadge } from '@/components/domain'
import { SosMap } from '@/components/SosMap'
import { RequestSheet, type Option } from './RequestSheet'
import type { AdminUser, Association, Priority, RequestItem, RequestStatus, Stats } from '@/api/types'

type Tab = 'ALL' | RequestStatus
const POLL_MS = 5000

export default function Board() {
  const { user } = useAuth()
  const isCoord = user?.role === 'COORDINATOR'
  const [tab, setTab] = useState<Tab>('ALL')
  const [q, setQ] = useState('')
  const [selected, setSelected] = useState<string | null>(null)

  const reqs = useApi(() => endpoints.requests(['OPEN', 'ASSIGNED', 'DELIVERED']), [], POLL_MS)
  const stats = useApi<Stats | null>(() => (isCoord ? endpoints.stats() : Promise.resolve(null)), [isCoord], POLL_MS)

  const all = reqs.data ?? []
  const filtered = useMemo(() => {
    const s = q.trim().toLowerCase()
    return all
      .filter(r => (tab === 'ALL' ? r.status !== 'DELIVERED' : r.status === tab))
      .filter(r => !s || r.message_id.toLowerCase().includes(s.replace('#', '')) || (r.note ?? '').toLowerCase().includes(s) || catLabel(r.category).includes(s))
  }, [all, tab, q])

  const groups = ([1, 2, 3] as Priority[]).map(p => ({ p, items: filtered.filter(r => r.priority === p) })).filter(g => g.items.length)
  const counts = {
    open: all.filter(r => r.status === 'OPEN').length,
    assigned: all.filter(r => r.status === 'ASSIGNED').length,
    delivered: all.filter(r => r.status === 'DELIVERED').length,
    critical: all.filter(r => r.status === 'OPEN' && r.priority === 1).length,
  }

  // Assignment options: verified volunteers and associations from the list routes when the server allows them
  // to the coordinator (backend on main does; the contract does not), plus suggestions and current assignees.
  const people = useApi(() => (isCoord
    ? Promise.all([endpoints.users().catch(() => []), endpoints.associations().catch(() => [])])
    : Promise.resolve([[], []] as [AdminUser[], Association[]])), [isCoord])
  const known = useMemo(() => {
    const vols = new Map<number, Option>(), assocs = new Map<number, Option>()
    for (const r of all) {
      const sv = r.suggestion?.volunteer
      if (sv) vols.set(sv.id, { id: sv.id, name: sv.display_name })
      const uid = refId(r.assigned_user); if (uid !== null) vols.set(uid, { id: uid, name: refName(r.assigned_user)! })
      const ss = r.suggestion?.stock
      if (ss) assocs.set(ss.association_id, { id: ss.association_id, name: ss.association_name })
      const aid = refId(r.assigned_association); if (aid !== null) assocs.set(aid, { id: aid, name: refName(r.assigned_association)! })
    }
    const [users, associations] = people.data ?? [[], []]
    for (const u of users) if (u.role === 'VOLUNTEER' && u.verified) vols.set(u.id, { id: u.id, name: u.display_name })
    for (const a of associations) assocs.set(a.id, { id: a.id, name: a.name })
    return { vols: [...vols.values()], assocs: [...assocs.values()] }
  }, [all, people.data])

  const s = stats.data
  return (
    <div className="grid gap-6">
      <PageHeader
        title={t('board.title')}
        subtitle={isCoord ? t('common.updated_now') : t('board.subtitle_assoc')}
        actions={
          <>
            <div className="relative w-64 max-w-full">
              <Search className="pointer-events-none absolute start-3 top-1/2 size-4 -translate-y-1/2 text-muted-foreground" />
              <Input value={q} onChange={e => setQ(e.target.value)} placeholder={t('board.search')} className="ps-9" aria-label={t('common.search')} />
            </div>
            <Badge variant="outline" className="gap-1.5"><span className="size-1.5 animate-pulse rounded-full bg-success" />{t('common.live')}</Badge>
          </>
        }
      />

      <KpiStrip>
        <Kpi emphasis label={t('board.kpi_open')} value={num(s?.open_sos ?? counts.open)} hint={t('board.kpi_open_hint', { n: counts.critical })} />
        <Kpi label={t('board.kpi_assigned')} value={num(s?.assigned_sos ?? counts.assigned)} hint={t('board.kpi_assigned_hint')} />
        {s ? (
          <>
            <Kpi label={t('board.kpi_families')} value={num(s.families_served)} hint={t('board.kpi_families_hint')} />
            <Kpi label={t('board.kpi_hops')} value={num(s.avg_hops)} hint={t('board.kpi_hops_hint')} />
            <Kpi label={t('board.kpi_dups')} value={num(s.duplicates_blocked)} hint={t('board.kpi_dups_hint')} />
          </>
        ) : (
          <Kpi label={t('status.DELIVERED')} value={num(counts.delivered)} />
        )}
      </KpiStrip>

      <div className="grid gap-5 xl:grid-cols-[minmax(380px,0.9fr)_1.3fr]">
        {/* Queue (right in RTL) */}
        <section className="grid content-start gap-3" aria-label={t('board.queue')}>
          <div className="flex flex-wrap items-center justify-between gap-2">
            <h2 className="text-base">{t('board.queue')} <span className="num text-sm text-muted-foreground">{t('board.open_count', { n: counts.open })}</span></h2>
            <Segmented<Tab>
              value={tab}
              onChange={setTab}
              options={[
                { value: 'ALL', label: <>{t('board.tab_all')} <span className="num">{counts.open + counts.assigned}</span></> },
                { value: 'OPEN', label: <>{t('board.tab_open')} <span className="num">{counts.open}</span></> },
                { value: 'ASSIGNED', label: <>{t('board.tab_assigned')} <span className="num">{counts.assigned}</span></> },
                { value: 'DELIVERED', label: t('board.tab_delivered') },
              ]}
            />
          </div>

          {reqs.loading && !reqs.data ? <LoadingState /> : reqs.error && !reqs.data ? <ErrorState text={errorText(reqs.error)} onRetry={reqs.reload} /> : groups.length === 0 ? <EmptyState text={t('board.empty')} /> : (
            <div className="grid gap-4 xl:max-h-[calc(100dvh-330px)] xl:overflow-y-auto xl:pe-1">
              {groups.map(g => (
                <div key={g.p} className="grid gap-2">
                  <p className="flex items-center gap-2 px-1 text-[13px] text-muted-foreground"><PriorityDot p={g.p} />{t(`priority.${g.p}`)} <span className="num">{g.items.length}</span></p>
                  {g.items.map(r => <SosRow key={r.message_id} r={r} selected={r.message_id === selected} onClick={() => setSelected(r.message_id)} />)}
                </div>
              ))}
            </div>
          )}
        </section>

        <SosMap requests={filtered} selectedId={selected} onSelect={setSelected} className="h-[420px] xl:h-auto xl:min-h-[560px]" />
      </div>

      <RequestSheet
        id={selected}
        onClose={() => setSelected(null)}
        deliverAsAssociation={user?.role === 'ASSOCIATION' ? user.association_id : null}
        canAssign={isCoord}
        volunteers={known.vols}
        associations={known.assocs}
        onAssigned={() => void reqs.reload()}
      />
    </div>
  )
}

function SosRow({ r, selected, onClick }: { r: RequestItem; selected: boolean; onClick: () => void }) {
  return (
    <button
      onClick={onClick}
      className={cn('flex w-full items-center gap-3 rounded-lg border bg-card p-3 text-start transition-colors hover:bg-muted/40', selected && 'border-primary ring-1 ring-primary')}
    >
      <CategoryTile c={r.category} tone={r.priority} />
      <span className="grid min-w-0 flex-1 gap-0.5">
        <span className="flex items-center gap-2">
          <span className="truncate text-sm font-medium">{catLabel(r.category)} · {peopleLabel(r.people_count)}</span>
          {r.status !== 'OPEN' ? <StatusBadge s={r.status} /> : null}
        </span>
        <HopTrail hops={r.hops} />
        {r.assigned_user ? <span className="truncate text-[13px] text-muted-foreground">{refName(r.assigned_user)}</span> : null}
      </span>
      <span className="grid justify-items-end gap-0.5 text-[13px] text-muted-foreground">
        <span className="num">{ago(r.received_at)}</span>
        <span className="num ltr">{shortId(r.message_id)}</span>
      </span>
    </button>
  )
}
