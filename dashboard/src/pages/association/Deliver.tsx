import { useState } from 'react'
import { useSearchParams } from 'react-router'
import { toast } from 'sonner'
import { Camera, CheckCircle2, ScanLine } from 'lucide-react'
import { t } from '@/i18n'
import { endpoints } from '@/api/endpoints'
import { useAuth } from '@/auth/AuthContext'
import { useApi } from '@/lib/useApi'
import { errorText } from '@/lib/errors'
import { catLabel, num, refId } from '@/lib/format'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Field } from '@/components/ui/label'
import { Badge } from '@/components/ui/badge'
import { PageHeader } from '@/components/domain'
import { QrScanner } from '@/components/QrScanner'
import { DeliveryForm, HouseholdCard, type DeliveryDone } from '@/pages/shared/delivery'
import type { HouseholdLookup } from '@/api/types'

/** AS-06 / AS-07. Association staff record a delivery from the desktop: identify the family, then the form. */
export default function AssociationDeliver() {
  const { user } = useAuth()
  const [params] = useSearchParams()
  const requestId = params.get('request')
  const [code, setCode] = useState('')
  const [camera, setCamera] = useState(false)
  const [token, setToken] = useState<string | null>(null)
  const [lookup, setLookup] = useState<HouseholdLookup | null>(null)
  const [busy, setBusy] = useState(false)
  const [done, setDone] = useState<DeliveryDone | null>(null)

  // SOS assigned to this association can be linked to the delivery (closes it as DELIVERED).
  const reqs = useApi(() => endpoints.requests(['ASSIGNED']), [])
  const linkable = (reqs.data ?? []).filter(r => refId(r.assigned_association) === user?.association_id)

  async function identify(raw: string) {
    const v = raw.trim()
    if (!v) return
    setBusy(true)
    try {
      setLookup(await endpoints.household(v))
      setToken(v)
      setCamera(false)
    } catch (e) {
      toast.error(errorText(e))
    } finally {
      setBusy(false)
    }
  }

  const reset = () => { setToken(null); setLookup(null); setCode(''); setDone(null) }
  const step = token ? 2 : 1

  return (
    <div className="grid gap-6">
      <PageHeader title={t('deliver.title')} subtitle={t('deliver.subtitle')} actions={<Badge variant="secondary">{t('deliver.step', { n: step })}</Badge>} />

      {done ? (
        <div className="mx-auto grid w-full max-w-lg gap-5 rounded-xl border p-6 text-center">
          <CheckCircle2 className="mx-auto size-10 text-success" />
          <div className="grid gap-1">
            <h2 className="text-xl">{t('deliver.done_title')}</h2>
            <p className="text-sm text-muted-foreground">{catLabel(done.category)} · {num(done.quantity)}</p>
          </div>
          {done.res.remaining_quantity !== null ? (
            <div className="flex items-center justify-between rounded-lg bg-muted px-4 py-3 text-sm">
              <span className="text-muted-foreground">{t('deliver.remaining')}{done.lot ? ` · ${done.lot.item_name}` : ''}</span>
              <span className="num font-medium">{num(done.res.remaining_quantity)}</span>
            </div>
          ) : null}
          {done.res.receipt ? <Badge variant="success" className="mx-auto">{t('deliver.receipt')}</Badge> : null}
          <Button size="lg" onClick={reset}>{t('deliver.new_delivery')}</Button>
        </div>
      ) : step === 1 ? (
        <div className="grid max-w-3xl gap-6 lg:grid-cols-2">
          <div className="grid content-start gap-4 rounded-xl border p-5">
            <div className="grid gap-1">
              <h2 className="text-lg">{t('deliver.identify')}</h2>
              <p className="text-sm text-muted-foreground">{t('deliver.identify_hint')}</p>
            </div>
            <form className="grid gap-3" onSubmit={e => { e.preventDefault(); void identify(code) }}>
              <Field label={t('deliver.code')} htmlFor="hh">
                <Input id="hh" dir="ltr" value={code} onChange={e => setCode(e.target.value)} placeholder="7f3a9c1d-…" autoComplete="off" className="num" />
              </Field>
              <Button type="submit" disabled={!code.trim() || busy}>{t('deliver.continue')}</Button>
            </form>
          </div>
          <div className="grid content-start gap-3 rounded-xl border p-5">
            {camera ? (
              <>
                <QrScanner onCode={c => void identify(c)} className="aspect-square w-full" />
                <Button variant="outline" onClick={() => setCamera(false)}>{t('scan.close_camera')}</Button>
              </>
            ) : (
              <button type="button" onClick={() => setCamera(true)} className="grid aspect-square place-items-center gap-3 rounded-lg border border-dashed text-muted-foreground hover:bg-muted/50">
                <span className="grid justify-items-center gap-3"><Camera className="size-8" /><span className="text-sm">{t('deliver.open_camera')}</span></span>
              </button>
            )}
          </div>
        </div>
      ) : (
        <div className="grid gap-6 lg:grid-cols-[minmax(0,1fr)_320px]">
          <div className="grid content-start gap-4 rounded-xl border p-5">
            <h2 className="flex items-center gap-2 text-lg"><ScanLine className="size-5" />{t('deliver.what')}</h2>
            <DeliveryForm key={reqs.data ? 'ready' : 'loading'} token={token!} requestId={requestId} linkable={linkable} onDone={setDone} />
          </div>
          <aside className="grid content-start gap-3">
            <p className="text-sm font-medium">{t('deliver.family')}</p>
            <HouseholdCard token={token!} lookup={lookup} onChange={reset} />
          </aside>
        </div>
      )}
    </div>
  )
}
