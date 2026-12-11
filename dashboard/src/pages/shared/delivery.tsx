import { useEffect, useMemo, useState } from 'react'
import { toast } from 'sonner'
import { AlertTriangle, House, Sparkles } from 'lucide-react'
import { t } from '@/i18n'
import { endpoints } from '@/api/endpoints'
import { ApiError } from '@/api/client'
import { CAN } from '@/api/capabilities'
import { errorText } from '@/lib/errors'
import { catLabel, daysAgoText, hhCode, isoDay, num, peopleLabel, shortId } from '@/lib/format'
import { cn } from '@/lib/utils'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { Field, Label } from '@/components/ui/label'
import { NativeSelect } from '@/components/ui/native-select'
import { Checkbox } from '@/components/ui/checkbox'
import { ConfirmDialog } from '@/components/ui/sheet'
import { CategoryIcon } from '@/components/domain'
import { CategoryPicker, Stepper } from './LotSheet'
import type { DeliverResponse, DuplicateDetail, HouseholdLookup, InventoryLot, RequestItem, StockCategory } from '@/api/types'

export const isStockCategory = (c: string): c is StockCategory => ['MEDICAL', 'WATER', 'FOOD', 'SHELTER'].includes(c)

/** The family card: code, size, and (for associations and volunteers) "served in the last 7 days" chips. */
export function HouseholdCard({ token, lookup, onChange, className }: { token: string; lookup: HouseholdLookup | null; onChange?: () => void; className?: string }) {
  const known = lookup?.known
  const recent = lookup && lookup.known && 'last_7_days' in lookup ? lookup.last_7_days : lookup && lookup.known && 'deliveries' in lookup
    ? lookup.deliveries.filter(d => Date.now() - Date.parse(d.delivered_at) < 7 * 86_400_000).map(d => ({ category: d.category, days_ago: Math.floor((Date.now() - Date.parse(d.delivered_at)) / 86_400_000) }))
    : []
  return (
    <div className={cn('grid gap-3 rounded-lg border p-4', className)}>
      <div className="flex items-center gap-3">
        <span className="grid size-10 place-items-center rounded-md bg-muted"><House className="size-5" /></span>
        <div className="grid flex-1 gap-0.5">
          <span className="num font-medium"><bdi>{hhCode(token)}</bdi></span>
          <span className="text-[13px] text-muted-foreground">
            {known && lookup ? peopleLabel(lookup.members_count) : t('deliver.new_family')}
            {lookup && lookup.known && 'commune' in lookup && lookup.commune ? ` · ${lookup.commune}` : ''}
          </span>
        </div>
        {onChange ? <Button variant="link" size="sm" onClick={onChange}>{t('deliver.change')}</Button> : null}
      </div>
      {!known ? (
        <p className="flex items-center gap-2 text-[13px] text-muted-foreground"><Sparkles className="size-3.5" />{t('deliver.new_family_hint')}</p>
      ) : recent.length ? (
        <div className="flex flex-wrap items-center gap-1.5">
          <span className="text-[13px] text-muted-foreground">{t('deliver.served_recent')}:</span>
          {recent.map((r, i) => <Badge key={i} variant="destructive" className="gap-1"><CategoryIcon c={r.category} className="size-3" />{catLabel(r.category)} · {daysAgoText(r.days_ago)}</Badge>)}
        </div>
      ) : (
        <p className="text-[13px] text-muted-foreground">{t('households.not_served_7d')}</p>
      )}
    </div>
  )
}

/** Red warning on 409 DUPLICATE_AID. Cancel is the primary action; "confirm anyway" resends with confirm_duplicate. */
export function DuplicateDialog({ dup, onCancel, onConfirm, busy }: { dup: DuplicateDetail | null; onCancel: () => void; onConfirm: () => void; busy?: boolean }) {
  return (
    <ConfirmDialog
      open={!!dup}
      onOpenChange={o => !o && onCancel()}
      tone="destructive"
      title={<span className="flex items-center gap-2"><AlertTriangle className="size-5" />{t('deliver.dup_title')}</span>}
      body={dup ? t('deliver.dup_body', { cat: catLabel(dup.category), days: daysAgoText(dup.days_ago) }) : ''}
      actions={
        <>
          <Button size="lg" onClick={onCancel} className="w-full sm:w-auto">{t('deliver.dup_cancel')}</Button>
          <Button size="lg" variant="destructive-outline" onClick={onConfirm} disabled={busy} className="w-full sm:w-auto">{t('deliver.dup_confirm')}</Button>
        </>
      }
    >
      {dup ? (
        <div className="grid gap-2 rounded-lg border border-destructive/30 bg-p1-bg/60 p-3 text-sm">
          <span className="flex items-center gap-2 font-medium"><CategoryIcon c={dup.category} />{catLabel(dup.category)} <span className="num font-normal text-muted-foreground">{isoDay(dup.last_delivered_at)}</span></span>
          <span className="text-[13px] text-muted-foreground">{t('deliver.dup_privacy')}</span>
        </div>
      ) : null}
    </ConfirmDialog>
  )
}

export interface DeliveryDone { res: DeliverResponse; category: StockCategory; quantity: number; lot: InventoryLot | null; token: string }

/**
 * W7 + W8. Category → lot (FEFO: the server already sorts by expiry; the first non-expired lot is pre-selected,
 * D-09) → quantity → send. "No stock used" is allowed for rescue or first aid.
 */
export function DeliveryForm({ token, requestId, linkable, large, onDone, renderSubmit }: {
  token: string
  requestId?: string | null
  linkable?: RequestItem[]
  large?: boolean
  onDone: (d: DeliveryDone) => void
  renderSubmit?: (submit: React.ReactNode) => React.ReactNode
}) {
  const linked = linkable?.find(r => r.message_id === requestId)
  const [category, setCategory] = useState<StockCategory | null>(linked && isStockCategory(linked.category) ? linked.category : null)
  const [lots, setLots] = useState<InventoryLot[] | null>(null)
  const [lotId, setLotId] = useState<string>('')
  const [qty, setQty] = useState(1)
  const [noStock, setNoStock] = useState(false)
  const [reqId, setReqId] = useState<string>(requestId ?? '')
  const [busy, setBusy] = useState(false)
  const [dup, setDup] = useState<DuplicateDetail | null>(null)

  useEffect(() => {
    if (!category || !CAN.pickLot) { setLots(null); return }
    let alive = true
    setLots(null)
    endpoints.inventory({ category }).then(list => {
      if (!alive) return
      setLots(list)
      const first = list.find(l => !l.is_expired && l.quantity > 0)
      setLotId(first ? String(first.id) : '')
    }).catch(e => alive && toast.error(errorText(e)))
    return () => { alive = false }
  }, [category])

  const lot = useMemo(() => lots?.find(l => String(l.id) === lotId) ?? null, [lots, lotId])
  const usable = (lots ?? []).filter(l => !l.is_expired && l.quantity > 0)
  const tooMuch = !noStock && lot !== null && qty > lot.quantity
  const canSend = !!category && qty > 0 && !tooMuch && (noStock || !!lot || !CAN.pickLot) && !busy

  async function send(confirm: boolean) {
    if (!category) return
    setBusy(true)
    try {
      const res = await endpoints.deliver({
        hh_token: token, category, quantity: qty,
        inventory_item_id: noStock ? null : lot?.id ?? null,
        request_id: reqId || null,
        confirm_duplicate: confirm,
      })
      setDup(null)
      onDone({ res, category, quantity: qty, lot: noStock ? null : lot, token })
    } catch (e) {
      const d = e instanceof ApiError && e.status === 409 ? (e.detail as DuplicateDetail) : null
      if (d && d.code === 'DUPLICATE_AID') setDup(d)
      else toast.error(errorText(e))
    } finally {
      setBusy(false)
    }
  }

  const submit = (
    <Button size={large ? 'xl' : 'lg'} className="w-full" disabled={!canSend} onClick={() => send(false)}>{t('deliver.submit')}</Button>
  )

  return (
    <div className="grid gap-5">
      <div className="grid gap-2">
        <Label>{t('deliver.category')}</Label>
        <CategoryPicker value={category} onChange={c => { setCategory(c); setQty(1) }} large={large} />
      </div>

      {category && !CAN.pickLot ? (
        <>
          <p className="rounded-lg bg-muted px-3 py-2 text-[13px] text-muted-foreground">{t('deliver.lot_auto')}</p>
          <Field label={t('deliver.quantity')}>
            <Stepper value={qty} onChange={setQty} large={large} />
          </Field>
        </>
      ) : null}

      {category && CAN.pickLot ? (
        <>
          <Field label={t('deliver.lot')} htmlFor="lot" hint={usable.length ? t('deliver.lot_suggested') : lots ? t('deliver.lot_none') : undefined}>
            <NativeSelect id="lot" value={lotId} onChange={e => setLotId(e.target.value)} disabled={noStock || !usable.length} className={large ? '[&_select]:h-12' : undefined}>
              {!usable.length ? <option value="">—</option> : null}
              {usable.map(l => (
                <option key={l.id} value={l.id}>{l.item_name} · {num(l.quantity)}{l.expiry_date ? ` · ${isoDay(l.expiry_date)}` : ''}</option>
              ))}
            </NativeSelect>
          </Field>
          <Field label={t('deliver.quantity')} hint={lot && !noStock ? <span className={cn(tooMuch && 'text-destructive')}>{tooMuch ? t('deliver.too_much') : t('deliver.available', { n: num(lot.quantity) })}</span> : undefined}>
            <Stepper value={qty} onChange={setQty} max={!noStock && lot ? lot.quantity : undefined} large={large} />
          </Field>
        </>
      ) : null}

      {linkable && linkable.length ? (
        <Field label={t('deliver.linked_sos')} htmlFor="req">
          <NativeSelect id="req" value={reqId} onChange={e => setReqId(e.target.value)}>
            <option value="">{t('deliver.linked_none')}</option>
            {linkable.map(r => <option key={r.message_id} value={r.message_id}>{catLabel(r.category)} · {peopleLabel(r.people_count)} · {shortId(r.message_id)}</option>)}
          </NativeSelect>
        </Field>
      ) : null}

{CAN.deliverWithoutStock ? (
            <label className="flex items-start gap-3 rounded-lg border p-3 text-sm">
        <Checkbox checked={noStock} onChange={e => setNoStock(e.target.checked)} className="mt-0.5" />
        <span className="grid"><span>{t('deliver.no_stock')}</span><span className="text-[13px] text-muted-foreground">{t('deliver.no_stock_hint')}</span></span>
      </label>
      ) : null}

      {renderSubmit ? renderSubmit(submit) : submit}

      <DuplicateDialog dup={dup} busy={busy} onCancel={() => setDup(null)} onConfirm={() => send(true)} />
    </div>
  )
}
