import { useMemo, useState } from 'react'
import { toast } from 'sonner'
import { AlertTriangle, Boxes, Clock, MoreHorizontal, PackageMinus, Plus, Search } from 'lucide-react'
import { t } from '@/i18n'
import { endpoints } from '@/api/endpoints'
import { useAuth } from '@/auth/AuthContext'
import { useApi } from '@/lib/useApi'
import { errorText } from '@/lib/errors'
import { isoDay, num } from '@/lib/format'
import { cn } from '@/lib/utils'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Segmented } from '@/components/ui/segmented'
import { NativeSelect } from '@/components/ui/native-select'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table'
import { CategoryTile, EmptyState, ErrorState, LoadingState, LotStateBadge, PageHeader } from '@/components/domain'
import { LotSheet } from './LotSheet'
import { STOCK_CATEGORIES, type InventoryLot, type StockCategory } from '@/api/types'

type CatFilter = 'ALL' | StockCategory

function SummaryCard({ icon: Icon, label, value, hint, tone }: { icon: typeof Clock; label: string; value: number; hint: string; tone?: 'destructive' | 'warning' }) {
  return (
    <div className="flex items-start gap-3 rounded-lg border p-4">
      <span className={cn('grid size-9 place-items-center rounded-md bg-muted', tone === 'destructive' && 'bg-p1-bg text-p1', tone === 'warning' && 'bg-warning-bg text-warning')}><Icon className="size-4" /></span>
      <div className="grid gap-0.5">
        <span className="text-[13px] text-muted-foreground">{label}</span>
        <span className="num text-2xl font-medium leading-8">{num(value)}</span>
        <span className="text-[13px] text-muted-foreground">{hint}</span>
      </div>
    </div>
  )
}

/** W10 + W11. ASSOCIATION: own lots, add / edit / delete. COORDINATOR: every association, read-only. */
export default function Stock() {
  const { user } = useAuth()
  const mine = user?.role === 'ASSOCIATION'
  const [cat, setCat] = useState<CatFilter>('ALL')
  const [assoc, setAssoc] = useState('')
  const [q, setQ] = useState('')
  const [editing, setEditing] = useState<InventoryLot | 'new' | null>(null)

  const lots = useApi(() => endpoints.inventory({ association_id: assoc ? Number(assoc) : undefined, own: mine }), [assoc, mine])
  // Association names for the coordinator view come from the surplus route (the coordinator cannot list associations).
  const names = useApi(() => (mine ? Promise.resolve([]) : endpoints.surplus()), [mine])
  const assocName = (id: number) => lots.data?.find(l => l.association_id === id && l.association_name)?.association_name
    ?? names.data?.find(s => s.association_id === id)?.association_name ?? `#${id}`
  const assocIds = useMemo(() => [...new Set((lots.data ?? []).map(l => l.association_id))], [lots.data])

  const list = (lots.data ?? []).filter(l => (cat === 'ALL' || l.category === cat) && (!q.trim() || l.item_name.includes(q.trim())))
  const all = lots.data ?? []
  const cats = new Set(all.map(l => l.category)).size
  const maxQ = Math.max(1, ...all.map(l => l.quantity))

  return (
    <div className="grid gap-6">
      <PageHeader
        title={mine ? t('stock.title_mine') : t('stock.title_all')}
        subtitle={mine ? `${user?.display_name} · ${t('stock.subtitle_mine')}` : t('stock.subtitle_all')}
        actions={
          <>
            <div className="relative w-56 max-w-full">
              <Search className="pointer-events-none absolute start-3 top-1/2 size-4 -translate-y-1/2 text-muted-foreground" />
              <Input value={q} onChange={e => setQ(e.target.value)} placeholder={t('stock.search')} className="ps-9" />
            </div>
            {mine ? <Button onClick={() => setEditing('new')}><Plus />{t('stock.add')}</Button> : null}
          </>
        }
      />

      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
        <SummaryCard icon={Boxes} label={t('stock.kpi_lots')} value={all.length} hint={t('stock.kpi_lots_hint', { n: cats })} />
        <SummaryCard icon={AlertTriangle} tone="destructive" label={t('stock.kpi_expired')} value={all.filter(l => l.is_expired).length} hint={t('stock.kpi_expired_hint')} />
        <SummaryCard icon={Clock} tone="warning" label={t('stock.kpi_expiring')} value={all.filter(l => l.is_expiring).length} hint={t('stock.kpi_expiring_hint')} />
        <SummaryCard icon={PackageMinus} label={t('stock.kpi_low')} value={all.filter(l => l.is_low).length} hint={t('stock.kpi_low_hint')} />
      </div>

      <div className="flex flex-wrap items-center justify-between gap-3">
        <Segmented<CatFilter>
          value={cat}
          onChange={setCat}
          options={[{ value: 'ALL', label: t('common.all') }, ...STOCK_CATEGORIES.map(c => ({ value: c as CatFilter, label: t(`categories.${c}`) }))]}
        />
        {!mine ? (
          <NativeSelect value={assoc} onChange={e => setAssoc(e.target.value)} className="w-56">
            <option value="">{t('stock.all_associations')}</option>
            {assocIds.map(id => <option key={id} value={id}>{assocName(id)}</option>)}
          </NativeSelect>
        ) : null}
      </div>

      <div className="rounded-lg border">
        {lots.loading && !lots.data ? <LoadingState /> : lots.error ? <ErrorState text={errorText(lots.error)} onRetry={lots.reload} /> : list.length === 0 ? <EmptyState text={t('stock.empty')} /> : (
          <Table>
            <TableHeader>
              <TableRow className="hover:bg-transparent">
                <TableHead>{t('stock.item')}</TableHead>
                {!mine ? <TableHead>{t('stock.association')}</TableHead> : null}
                <TableHead>{t('stock.quantity')}</TableHead>
                <TableHead>{t('stock.expiry')}</TableHead>
                <TableHead>{t('stock.state')}</TableHead>
                {mine ? <TableHead className="w-12"><span className="sr-only">{t('common.edit')}</span></TableHead> : null}
              </TableRow>
            </TableHeader>
            <TableBody>
              {list.map(l => (
                <TableRow key={l.id}>
                  <TableCell>
                    <div className="flex items-center gap-3">
                      <CategoryTile c={l.category} />
                      <div className="grid">
                        <span className="font-medium">{l.item_name}</span>
                        <span className="text-[13px] text-muted-foreground">{t(`categories.${l.category}`)}</span>
                      </div>
                    </div>
                  </TableCell>
                  {!mine ? <TableCell className="text-muted-foreground">{assocName(l.association_id)}</TableCell> : null}
                  <TableCell>
                    <div className="flex items-center gap-3">
                      <span className="num w-10 font-medium">{num(l.quantity)}</span>
                      <span className="hidden h-1.5 w-24 overflow-hidden rounded-full bg-muted sm:block" aria-hidden>
                        <span className={cn('block h-full rounded-full', l.is_expired ? 'bg-p1' : 'bg-muted-foreground')} style={{ width: `${Math.min(100, Math.max(6, (l.quantity / maxQ) * 100))}%`, marginInlineStart: 0 }} />
                      </span>
                    </div>
                  </TableCell>
                  <TableCell className={cn('num', l.is_expired && 'text-p1')}>{l.expiry_date ? isoDay(l.expiry_date) : <span className="text-muted-foreground">{t('stock.no_expiry')}</span>}</TableCell>
                  <TableCell><LotStateBadge lot={l} /></TableCell>
                  {mine ? (
                    <TableCell>
                      <Button variant="ghost" size="icon-sm" onClick={() => setEditing(l)} aria-label={`${t('common.edit')} ${l.item_name}`}><MoreHorizontal /></Button>
                    </TableCell>
                  ) : null}
                </TableRow>
              ))}
            </TableBody>
          </Table>
        )}
      </div>

      {mine ? (
        <LotSheet
          lot={editing}
          onClose={() => setEditing(null)}
          onSaved={() => { setEditing(null); toast.success(t('stock.saved')); void lots.reload() }}
          onDeleted={() => { setEditing(null); toast.success(t('stock.deleted')); void lots.reload() }}
        />
      ) : null}
    </div>
  )
}
