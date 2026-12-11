import { useEffect, useState } from 'react'
import { toast } from 'sonner'
import { Info, Minus, Plus, Trash2 } from 'lucide-react'
import { t } from '@/i18n'
import { endpoints } from '@/api/endpoints'
import { errorText } from '@/lib/errors'
import { cn } from '@/lib/utils'
import { Sheet, ConfirmDialog } from '@/components/ui/sheet'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Field, Label } from '@/components/ui/label'
import { Checkbox } from '@/components/ui/checkbox'
import { CategoryIcon, InlineAlert } from '@/components/domain'
import { STOCK_CATEGORIES, type InventoryLot, type StockCategory } from '@/api/types'
import { CAN } from '@/api/capabilities'

export function CategoryPicker({ value, onChange, large }: { value: StockCategory | null; onChange: (c: StockCategory) => void; large?: boolean }) {
  return (
    <div className="grid grid-cols-2 gap-2 sm:grid-cols-4" role="radiogroup">
      {STOCK_CATEGORIES.map(c => (
        <button
          key={c} type="button" role="radio" aria-checked={value === c} onClick={() => onChange(c)}
          className={cn('flex items-center justify-center gap-2 rounded-lg border bg-card text-sm transition-colors hover:bg-muted/50', large ? 'h-14 flex-col gap-1' : 'h-11', value === c && 'border-primary bg-accent/40 font-medium ring-1 ring-primary')}
        >
          <CategoryIcon c={c} className={large ? 'size-5' : undefined} />
          {t(`categories.${c}`)}
        </button>
      ))}
    </div>
  )
}

export function Stepper({ value, onChange, min = 1, max, large }: { value: number; onChange: (n: number) => void; min?: number; max?: number; large?: boolean }) {
  const h = large ? 'h-13' : 'h-10'
  return (
    <div className="flex items-stretch gap-2">
      <Button type="button" variant="outline" className={cn(h, 'aspect-square px-0')} onClick={() => onChange(value + 1)} disabled={max !== undefined && value >= max} aria-label="+"><Plus /></Button>
      <Input type="number" inputMode="numeric" value={Number.isFinite(value) ? value : ''} min={min} max={max} onChange={e => onChange(Math.max(min, Number(e.target.value) || min))} className={cn(h, 'num flex-1 text-center text-lg font-medium')} />
      <Button type="button" variant="outline" className={cn(h, 'aspect-square px-0')} onClick={() => onChange(Math.max(min, value - 1))} disabled={value <= min} aria-label="−"><Minus /></Button>
    </div>
  )
}

/** Add / edit / delete one lot (one row per item + expiry date, D-07). */
export function LotSheet({ lot, onClose, onSaved, onDeleted }: { lot: InventoryLot | 'new' | null; onClose: () => void; onSaved: () => void; onDeleted: () => void }) {
  const editing = lot && lot !== 'new' ? lot : null
  const [category, setCategory] = useState<StockCategory | null>(null)
  const [name, setName] = useState('')
  const [qty, setQty] = useState(1)
  const [expiry, setExpiry] = useState('')
  const [noExpiry, setNoExpiry] = useState(false)
  const [busy, setBusy] = useState(false)
  const [confirmDelete, setConfirmDelete] = useState(false)

  useEffect(() => {
    setCategory(editing?.category ?? null)
    setName(editing?.item_name ?? '')
    setQty(editing?.quantity ?? 1)
    setExpiry(editing?.expiry_date ?? '')
    setNoExpiry(editing ? editing.expiry_date === null : false)
  }, [lot]) // eslint-disable-line react-hooks/exhaustive-deps

  const valid = category && name.trim() && qty >= 0 && ((noExpiry && CAN.lotWithoutExpiry) || expiry)
  const lockDetails = !!editing && !CAN.editLotDetails

  async function save() {
    if (!valid || !category) return
    setBusy(true)
    const body = { category, item_name: name.trim(), quantity: qty, expiry_date: noExpiry ? null : expiry }
    try {
      if (editing) await endpoints.updateLot(editing.id, body)
      else await endpoints.createLot(body)
      onSaved()
    } catch (e) { toast.error(errorText(e)) } finally { setBusy(false) }
  }

  async function remove() {
    if (!editing) return
    setBusy(true)
    try { await endpoints.deleteLot(editing.id); setConfirmDelete(false); onDeleted() } catch (e) { toast.error(errorText(e)) } finally { setBusy(false) }
  }

  return (
    <>
      <Sheet
        open={!!lot}
        onOpenChange={o => !o && onClose()}
        title={editing ? t('stock.lot_edit') : t('stock.lot_new')}
        footer={
          <>
            <Button onClick={save} disabled={!valid || busy}>{t('common.save')}</Button>
            <Button variant="outline" onClick={onClose}>{t('common.cancel')}</Button>
            {editing ? <Button variant="destructive-outline" className="ms-auto" onClick={() => setConfirmDelete(true)}><Trash2 />{t('stock.delete_lot')}</Button> : null}
          </>
        }
      >
        <form className="grid gap-5" onSubmit={e => { e.preventDefault(); void save() }}>
          <InlineAlert icon={Info} tone="info">{t('stock.lot_hint')}</InlineAlert>
          <div className="grid gap-2">
            <Label>{t('stock.category')}</Label>
            <div className={lockDetails ? 'pointer-events-none opacity-60' : undefined} aria-disabled={lockDetails}>
              <CategoryPicker value={category} onChange={setCategory} />
            </div>
          </div>
          <Field label={t('stock.item_name')} htmlFor="item">
            <Input id="item" value={name} onChange={e => setName(e.target.value)} placeholder={t('stock.item_placeholder')} disabled={lockDetails} />
          </Field>
          <Field label={t('stock.quantity')}>
            <Stepper value={qty} onChange={setQty} min={0} />
          </Field>
          <div className="grid gap-3">
            <Field label={t('stock.expiry_date')} htmlFor="expiry">
              <Input id="expiry" type="date" dir="ltr" className="num text-end" value={expiry} onChange={e => setExpiry(e.target.value)} disabled={noExpiry && CAN.lotWithoutExpiry} />
            </Field>
            {CAN.lotWithoutExpiry ? (
              <label className="flex items-center gap-2 text-sm">
                <Checkbox checked={noExpiry} onChange={e => setNoExpiry(e.target.checked)} />
                {t('stock.no_expiry_check')}
              </label>
            ) : null}
          </div>
        </form>
      </Sheet>
      <ConfirmDialog
        open={confirmDelete}
        onOpenChange={setConfirmDelete}
        tone="destructive"
        title={t('stock.delete_lot')}
        body={t('stock.delete_confirm')}
        actions={
          <>
            <Button variant="outline" onClick={() => setConfirmDelete(false)}>{t('common.cancel')}</Button>
            <Button variant="destructive" onClick={remove} disabled={busy}>{t('common.delete')}</Button>
          </>
        }
      />
    </>
  )
}
