import { useEffect, useMemo, useState } from 'react'
import { Link } from 'react-router'
import { toast } from 'sonner'
import { MapPin, Package, ScanLine, ShieldCheck, UserRound } from 'lucide-react'
import { t } from '@/i18n'
import { endpoints } from '@/api/endpoints'
import { errorText } from '@/lib/errors'
import { useApi } from '@/lib/useApi'
import { ago, catLabel, dateTime, num, peopleLabel, refId, refName, shortId } from '@/lib/format'
import { Sheet } from '@/components/ui/sheet'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { Field } from '@/components/ui/label'
import { NativeSelect } from '@/components/ui/native-select'
import { CategoryTile, ErrorState, HopTrail, InlineAlert, LoadingState, PriorityBadge, StatusBadge } from '@/components/domain'
import type { RequestItem } from '@/api/types'

export interface Option { id: number; name: string }

function Row({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div className="flex items-start justify-between gap-4 py-2.5 text-sm">
      <span className="text-muted-foreground">{label}</span>
      <span className="text-end">{children}</span>
    </div>
  )
}

/** SOS detail (W3) with the assignment form (W4) for the coordinator; read-only for associations. */
export function RequestSheet({ id, onClose, canAssign, deliverAsAssociation, volunteers, associations, onAssigned }: {
  id: string | null; onClose: () => void; canAssign: boolean
  /** The signed-in association's id: when the SOS is assigned to it, the sheet links to its delivery page. */
  deliverAsAssociation?: number | null
  volunteers: Option[]; associations: Option[]; onAssigned: (r: RequestItem) => void
}) {
  const { data: r, error, loading, reload } = useApi(() => (id ? endpoints.request(id) : Promise.resolve(null)), [id])
  const [assigning, setAssigning] = useState(false)
  const [volId, setVolId] = useState<string>('')
  const [assocId, setAssocId] = useState<string>('')
  const [busy, setBusy] = useState(false)

  useEffect(() => { setAssigning(false); setVolId(''); setAssocId('') }, [id])
  useEffect(() => {
    if (!r) return
    const suggested = r.suggestion?.volunteer?.id ?? refId(r.assigned_user)
    setVolId(suggested ? String(suggested) : '')
  }, [r])

  const volOptions = useMemo(() => {
    const list = [...volunteers]
    const s = r?.suggestion?.volunteer
    if (s && !list.some(v => v.id === s.id)) list.unshift({ id: s.id, name: s.display_name })
    return list
  }, [volunteers, r])

  async function assign() {
    if (!r || !volId) return
    setBusy(true)
    try {
      const res = await endpoints.assign(r.message_id, Number(volId), assocId ? Number(assocId) : null)
      toast.success(t('assign.done'))
      onAssigned(res.request)
      setAssigning(false)
      void reload()
    } catch (e) {
      toast.error(errorText(e))
    } finally {
      setBusy(false)
    }
  }

  const footer = r && canAssign && r.status !== 'DELIVERED' ? (
    assigning ? (
      <>
        <Button onClick={assign} disabled={busy || !volId}>{t('assign.confirm')}</Button>
        <Button variant="outline" onClick={() => setAssigning(false)}>{t('common.cancel')}</Button>
      </>
    ) : (
      <Button onClick={() => setAssigning(true)}>{r.status === 'OPEN' ? t('detail.assign') : t('detail.reassign')}</Button>
    )
  ) : r && deliverAsAssociation && r.status === 'ASSIGNED' && refId(r.assigned_association) === deliverAsAssociation ? (
    <Button asChild><Link to={`/deliver?request=${encodeURIComponent(r.message_id)}`}><ScanLine />{t('detail.record_delivery')}</Link></Button>
  ) : null

  return (
    <Sheet open={!!id} onOpenChange={o => !o && onClose()} title={assigning ? t('assign.title') : t('detail.title')} description={r ? <span className="num ltr">{shortId(r.message_id)}</span> : undefined} footer={footer}>
      {loading && !r ? <LoadingState /> : error ? <ErrorState text={errorText(error)} onRetry={reload} /> : r ? (
        <div className="grid gap-5">
          <div className="flex items-center gap-3">
            <CategoryTile c={r.category} tone={r.priority} className="size-11" />
            <div className="grid gap-1">
              <p className="text-lg font-medium">{catLabel(r.category)} · {peopleLabel(r.people_count)}</p>
              <div className="flex flex-wrap items-center gap-2"><PriorityBadge p={r.priority} /><StatusBadge s={r.status} /></div>
            </div>
          </div>

          {assigning ? (
            <div className="grid gap-4">
              <InlineAlert icon={ShieldCheck} tone="info">{t('assign.default_hint')}</InlineAlert>
              <Field label={t('assign.volunteer')} htmlFor="vol" hint={t('assign.only_verified')}>
                <NativeSelect id="vol" value={volId} onChange={e => setVolId(e.target.value)}>
                  <option value="" disabled>—</option>
                  {volOptions.map(v => (
                    <option key={v.id} value={v.id}>{v.name}{r.suggestion?.volunteer?.id === v.id ? ` · ${t('detail.suggestion')}` : ''}</option>
                  ))}
                </NativeSelect>
              </Field>
              <Field label={t('assign.association')} htmlFor="assoc">
                <NativeSelect id="assoc" value={assocId} onChange={e => setAssocId(e.target.value)}>
                  <option value="">{t('assign.association_default')}</option>
                  {associations.map(a => <option key={a.id} value={a.id}>{a.name}</option>)}
                </NativeSelect>
              </Field>
            </div>
          ) : (
            <>
              <div className="divide-y rounded-lg border px-4">
                <Row label={t('detail.route')}><HopTrail hops={r.hops} /></Row>
                <Row label={t('detail.received')}><span className="num">{ago(r.received_at)}</span> <span className="num text-muted-foreground">· {dateTime(r.received_at)}</span></Row>
                <Row label={t('detail.severity')}>{t(`severity.${r.severity}`)}</Row>
                <Row label={t('detail.condition')}>{t(`condition.${r.condition}`)}</Row>
                {r.note ? <Row label={t('detail.note')}><bdi>{r.note}</bdi></Row> : null}
                <Row label={t('detail.location')}>
                  {r.lat !== null && r.lon !== null ? (
                    <span className="grid justify-items-end gap-0.5">
                      <a className="num ltr inline-flex items-center gap-1 text-primary underline-offset-4 hover:underline" href={`https://www.openstreetmap.org/?mlat=${r.lat}&mlon=${r.lon}#map=17/${r.lat}/${r.lon}`} target="_blank" rel="noreferrer">
                        <MapPin className="size-3.5" />{r.lat.toFixed(5)}, {r.lon.toFixed(5)}
                      </a>
                      <span className="text-[13px] text-muted-foreground">
                        {r.accuracy !== null ? t('detail.accuracy', { n: Math.round(r.accuracy) }) : null}
                        {r.fix_age_s !== null ? ` · ${t('detail.fix_age', { t: ago(Date.now() - r.fix_age_s * 1000) })}` : null}
                      </span>
                    </span>
                  ) : <span className="text-muted-foreground">{t('detail.no_location')}</span>}
                </Row>
                {r.assigned_user ? <Row label={t('detail.assigned_to')}>{refName(r.assigned_user)}{r.assigned_association ? <span className="text-muted-foreground"> · {refName(r.assigned_association)}</span> : null}</Row> : null}
              </div>

              {canAssign && r.status === 'OPEN' ? (
                <div className="grid gap-3">
                  <h3 className="text-sm font-medium">{t('detail.suggestion')}</h3>
                  <div className="grid gap-2">
                    <div className="flex items-center gap-3 rounded-lg border p-3">
                      <span className="grid size-9 place-items-center rounded-md bg-muted"><UserRound className="size-4" /></span>
                      {r.suggestion?.volunteer ? (
                        <div className="grid flex-1 gap-0.5">
                          <span className="text-[13px] text-muted-foreground">{t('detail.suggested_volunteer')}</span>
                          <span className="flex flex-wrap items-center gap-2 text-sm font-medium">
                            {r.suggestion.volunteer.display_name}
                            <Badge variant={r.suggestion.volunteer.skill_match ? 'accent' : 'secondary'}>{r.suggestion.volunteer.skill_match ? t('detail.skill_match') : t(`skills.${r.suggestion.volunteer.skill}`)}</Badge>
                          </span>
                        </div>
                      ) : <span className="flex-1 text-sm text-muted-foreground">{t('detail.no_volunteer')}</span>}
                      {r.suggestion?.volunteer ? <span className="num text-sm text-muted-foreground">{t('common.km', { n: num(r.suggestion.volunteer.distance_km) })}</span> : null}
                    </div>
                    <div className="flex items-center gap-3 rounded-lg border p-3">
                      <span className="grid size-9 place-items-center rounded-md bg-muted"><Package className="size-4" /></span>
                      {r.suggestion?.stock ? (
                        <div className="grid flex-1 gap-0.5">
                          <span className="text-[13px] text-muted-foreground">{t('detail.suggested_stock')}</span>
                          <span className="text-sm font-medium">{r.suggestion.stock.item_name} <span className="num text-muted-foreground">· {num(r.suggestion.stock.quantity)}</span></span>
                          <span className="text-[13px] text-muted-foreground">{r.suggestion.stock.association_name}</span>
                        </div>
                      ) : <span className="flex-1 text-sm text-muted-foreground">{t('detail.no_stock')}</span>}
                      {r.suggestion?.stock ? <span className="num text-sm text-muted-foreground">{t('common.km', { n: num(r.suggestion.stock.distance_km) })}</span> : null}
                    </div>
                  </div>
                </div>
              ) : null}
            </>
          )}
        </div>
      ) : null}
    </Sheet>
  )
}
