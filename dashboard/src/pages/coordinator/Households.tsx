import { useState } from 'react'
import { toast } from 'sonner'
import { Camera, History, House } from 'lucide-react'
import { t } from '@/i18n'
import { endpoints } from '@/api/endpoints'
import { errorText } from '@/lib/errors'
import { catLabel, dateTime, hhCode, num } from '@/lib/format'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Badge } from '@/components/ui/badge'
import { ConfirmDialog } from '@/components/ui/sheet'
import { CategoryIcon, EmptyState, PageHeader } from '@/components/domain'
import { QrScanner } from '@/components/QrScanner'
import type { HouseholdCoordinator, HouseholdLookup } from '@/api/types'

const RECENT_KEY = 'nidaa.recent.households'
const loadRecent = (): string[] => { try { return JSON.parse(sessionStorage.getItem(RECENT_KEY) ?? '[]') } catch { return [] } }

/**
 * W9. There is no "list households" route in the contract, so the coordinator looks a family up by its QR token
 * (paste or scan). Recent look-ups stay in this browser tab only.
 */
export default function Households() {
  const [code, setCode] = useState('')
  const [camera, setCamera] = useState(false)
  const [busy, setBusy] = useState(false)
  const [token, setToken] = useState<string | null>(null)
  const [data, setData] = useState<HouseholdLookup | null>(null)
  const [recent, setRecent] = useState<string[]>(loadRecent)

  async function find(raw: string) {
    const v = raw.trim()
    if (!v) return
    setBusy(true)
    try {
      setData(await endpoints.household(v))
      setToken(v)
      setCamera(false)
      const next = [v, ...recent.filter(r => r !== v)].slice(0, 6)
      setRecent(next)
      sessionStorage.setItem(RECENT_KEY, JSON.stringify(next))
    } catch (e) {
      toast.error(errorText(e))
    } finally {
      setBusy(false)
    }
  }

  const full = data && data.known && 'deliveries' in data ? (data as HouseholdCoordinator) : null
  const within7 = (iso: string) => Date.now() - Date.parse(iso) < 7 * 86_400_000

  return (
    <div className="grid gap-6">
      <PageHeader title={t('households.title')} subtitle={t('households.subtitle')} />

      <div className="grid gap-6 lg:grid-cols-[300px_minmax(0,1fr)]">
        <aside className="grid content-start gap-4">
          <form className="grid gap-2" onSubmit={e => { e.preventDefault(); void find(code) }}>
            <label htmlFor="hh" className="text-sm font-medium">{t('households.lookup')}</label>
            <Input id="hh" dir="ltr" value={code} onChange={e => setCode(e.target.value)} placeholder={t('households.lookup_placeholder')} className="num" autoComplete="off" />
            <div className="flex gap-2">
              <Button type="submit" className="flex-1" disabled={!code.trim() || busy}>{t('households.find')}</Button>
              <Button type="button" variant="outline" onClick={() => setCamera(true)} aria-label={t('households.scan')}><Camera /></Button>
            </div>
          </form>

          {recent.length ? (
            <div className="grid gap-1">
              <p className="text-[13px] text-muted-foreground">{t('households.recent')}</p>
              {recent.map(r => (
                <button key={r} type="button" onClick={() => { setCode(r); void find(r) }}
                  className="flex h-9 items-center gap-2 rounded-md px-2 text-sm hover:bg-muted data-[on=true]:bg-muted data-[on=true]:font-medium" data-on={r === token}>
                  <History className="size-4 text-muted-foreground" /><bdi className="num">{hhCode(r)}</bdi>
                </button>
              ))}
            </div>
          ) : null}
        </aside>

        <section className="min-w-0">
          {!data || !token ? (
            <EmptyState icon={House} text={t('households.pick')} className="rounded-xl border border-dashed py-16" />
          ) : !data.known ? (
            <EmptyState icon={House} text={t('households.unknown')} className="rounded-xl border border-dashed py-16" />
          ) : (
            <div className="grid gap-5">
              <div className="flex flex-wrap items-center gap-x-8 gap-y-3 rounded-xl border p-5">
                <div className="flex items-center gap-3">
                  <span className="grid size-10 place-items-center rounded-md bg-muted"><House className="size-5" /></span>
                  <div className="grid">
                    <bdi className="num text-lg font-medium">{hhCode(token)}</bdi>
                    <span className="text-[13px] text-muted-foreground">{t('households.members', { n: num(data.members_count) })}</span>
                  </div>
                </div>
                {full?.commune ? <div className="grid"><span className="text-[13px] text-muted-foreground">{t('households.commune')}</span><span className="text-sm">{full.commune}</span></div> : null}
                <div className="grid"><span className="text-[13px] text-muted-foreground">{t('households.deliveries')}</span><span className="num text-sm">{num(full?.deliveries.length ?? 0)}</span></div>
                {full && full.deliveries.some(d => within7(d.delivered_at)) ? <Badge variant="warning" className="ms-auto">{t('households.served_7d')}</Badge> : <Badge variant="secondary" className="ms-auto">{t('households.not_served_7d')}</Badge>}
              </div>

              <div className="grid gap-3">
                <h2 className="text-lg">{t('households.timeline')}</h2>
                {!full || !full.deliveries.length ? (
                  <EmptyState text={t('households.empty_history')} />
                ) : (
                  <ol className="relative grid gap-0 border-s ps-6 ms-2">
                    {[...full.deliveries].sort((a, b) => b.delivered_at.localeCompare(a.delivered_at)).map((d, i) => (
                      <li key={i} className="relative pb-5 last:pb-0">
                        <span className="absolute -start-[31px] top-1 grid size-4 place-items-center rounded-full border-2 border-card bg-border" />
                        <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
                          <span className="flex items-center gap-1.5 font-medium"><CategoryIcon c={d.category} className="size-4" />{catLabel(d.category)}</span>
                          <span className="num text-sm">× {num(d.quantity)}</span>
                          <span className="text-sm text-muted-foreground">{d.association_name}</span>
                          <span className="num ms-auto text-[13px] text-muted-foreground">{dateTime(d.delivered_at)}</span>
                        </div>
                      </li>
                    ))}
                  </ol>
                )}
              </div>
            </div>
          )}
        </section>
      </div>

      <ConfirmDialog open={camera} onOpenChange={setCamera} title={t('households.scan')} actions={<Button variant="outline" onClick={() => setCamera(false)}>{t('common.close')}</Button>}>
        {camera ? <QrScanner onCode={c => { setCode(c); void find(c) }} className="aspect-square w-full" /> : null}
      </ConfirmDialog>
    </div>
  )
}
