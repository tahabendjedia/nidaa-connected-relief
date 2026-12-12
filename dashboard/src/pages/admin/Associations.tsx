import { useEffect, useState } from 'react'
import { toast } from 'sonner'
import { Pencil, Plus, Trash2 } from 'lucide-react'
import { t } from '@/i18n'
import { endpoints } from '@/api/endpoints'
import { USE_MOCK } from '@/api/client'
import { CAN } from '@/api/capabilities'
import { useApi } from '@/lib/useApi'
import { errorText } from '@/lib/errors'
import { num } from '@/lib/format'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Field } from '@/components/ui/label'
import { Switch } from '@/components/ui/switch'
import { Badge } from '@/components/ui/badge'
import { Sheet, ConfirmDialog } from '@/components/ui/sheet'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table'
import { EmptyState, ErrorState, LoadingState, PageHeader } from '@/components/domain'
import type { Association } from '@/api/types'

const numOrNull = (s: string) => (s.trim() === '' || Number.isNaN(Number(s)) ? null : Number(s))

function AssociationSheet({ assoc, onClose, onSaved }: { assoc: Association | 'new' | null; onClose: () => void; onSaved: () => void }) {
  const editing = assoc && assoc !== 'new' ? assoc : null
  const [f, setF] = useState({ name: '', wilaya: '', lat: '', lon: '', verified: true })
  const [busy, setBusy] = useState(false)
  const [confirmDelete, setConfirmDelete] = useState(false)

  useEffect(() => {
    if (!assoc) return
    setF({
      name: editing?.name ?? '', wilaya: editing?.wilaya ?? '',
      lat: editing?.lat != null ? String(editing.lat) : '', lon: editing?.lon != null ? String(editing.lon) : '',
      verified: editing?.verified ?? true,
    })
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [assoc])

  const set = <K extends keyof typeof f>(k: K, v: (typeof f)[K]) => setF(p => ({ ...p, [k]: v }))
  // The backend requires coordinates on creation and whenever editing real DB rows.
  const needsLocation = !USE_MOCK || !editing
  const valid = f.name.trim() && f.wilaya.trim() && (!needsLocation || (numOrNull(f.lat) != null && numOrNull(f.lon) != null))

  async function save() {
    setBusy(true)
    const body = { name: f.name.trim(), wilaya: f.wilaya.trim(), lat: numOrNull(f.lat), lon: numOrNull(f.lon), verified: f.verified }
    try {
      if (editing) await endpoints.updateAssociation(editing.id, body)
      else await endpoints.createAssociation(body)
      toast.success(t('stock.saved'))
      onSaved()
    } catch (e) { toast.error(errorText(e)) } finally { setBusy(false) }
  }

  async function remove() {
    if (!editing) return
    try { await endpoints.deleteAssociation(editing.id); toast.success(t('stock.deleted')); setConfirmDelete(false); onSaved() } catch (e) { toast.error(errorText(e)) }
  }

  return (
    <Sheet
      open={!!assoc} onOpenChange={o => !o && onClose()}
      title={editing ? t('admin.assoc_edit') : t('admin.assoc_new')}
      footer={
        <>
          <Button onClick={save} disabled={!valid || busy}>{t('common.save')}</Button>
          <Button variant="outline" onClick={onClose}>{t('common.cancel')}</Button>
          {editing ? <Button variant="ghost" className="ms-auto text-destructive hover:text-destructive" onClick={() => setConfirmDelete(true)}><Trash2 />{t('admin.delete_assoc')}</Button> : null}
        </>
      }
    >
      <div className="grid gap-4">
        <Field label={t('admin.assoc_name')} htmlFor="a-name"><Input id="a-name" value={f.name} onChange={e => set('name', e.target.value)} /></Field>
        <Field label={t('admin.wilaya')} htmlFor="a-wilaya"><Input id="a-wilaya" value={f.wilaya} onChange={e => set('wilaya', e.target.value)} /></Field>
        <div className="grid grid-cols-2 gap-3">
          <Field label={t('admin.lat')} htmlFor="a-lat"><Input id="a-lat" dir="ltr" inputMode="decimal" value={f.lat} onChange={e => set('lat', e.target.value)} className="num" /></Field>
          <Field label={t('admin.lon')} htmlFor="a-lon"><Input id="a-lon" dir="ltr" inputMode="decimal" value={f.lon} onChange={e => set('lon', e.target.value)} className="num" /></Field>
        </div>
        <label className="flex items-center justify-between gap-4 rounded-lg border p-3">
          <span className="text-sm font-medium">{t('common.verified')}</span>
          <Switch checked={f.verified} onCheckedChange={v => set('verified', v)} />
        </label>
      </div>
      <ConfirmDialog open={confirmDelete} onOpenChange={setConfirmDelete} tone="destructive" title={t('admin.delete_assoc')} body={t('admin.delete_assoc_confirm')}
        actions={<><Button variant="destructive" onClick={remove}>{t('common.delete')}</Button><Button variant="outline" onClick={() => setConfirmDelete(false)}>{t('common.cancel')}</Button></>} />
    </Sheet>
  )
}

/** W13. Associations taking part in the operation. ADMIN only. */
export default function Associations() {
  const assocs = useApi(() => endpoints.associations(), [])
  const users = useApi(() => endpoints.users(), [])
  const [editing, setEditing] = useState<Association | 'new' | null>(null)
  const members = (id: number) => (users.data ?? []).filter(u => u.association_id === id).length

  return (
    <div className="grid gap-6">
      <PageHeader title={t('admin.assocs_title')} subtitle={t('admin.assocs_subtitle')} actions={<Button onClick={() => setEditing('new')}><Plus />{t('admin.assoc_add')}</Button>} />

      {assocs.loading && !assocs.data ? <LoadingState /> : assocs.error ? <ErrorState text={errorText(assocs.error)} onRetry={assocs.reload} /> : !assocs.data?.length ? <EmptyState text={t('admin.empty_assocs')} /> : (
        <div className="overflow-x-auto rounded-lg border">
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead>{t('admin.assoc_name')}</TableHead>
                <TableHead>{t('admin.wilaya')}</TableHead>
                <TableHead>{t('admin.members')}</TableHead>
                <TableHead>{t('admin.location')}</TableHead>
                <TableHead>{t('admin.verified')}</TableHead>
                <TableHead className="w-12"><span className="sr-only">{t('common.edit')}</span></TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {assocs.data.map(a => (
                <TableRow key={a.id}>
                  <TableCell className="font-medium">{a.name}</TableCell>
                  <TableCell>{a.wilaya}</TableCell>
                  <TableCell className="num">{num(members(a.id))}</TableCell>
                  <TableCell>{a.lat != null && a.lon != null ? <bdi className="num text-muted-foreground">{a.lat.toFixed(3)}, {a.lon.toFixed(3)}</bdi> : t('common.none')}</TableCell>
                  <TableCell>{a.verified ? <Badge variant="success">{t('common.verified')}</Badge> : <Badge variant="warning">{t('common.unverified')}</Badge>}</TableCell>
                  <TableCell>{CAN.editAssociations ? <Button variant="ghost" size="icon-sm" onClick={() => setEditing(a)} aria-label={t('common.edit')}><Pencil /></Button> : null}</TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        </div>
      )}

      <AssociationSheet assoc={editing} onClose={() => setEditing(null)} onSaved={() => { setEditing(null); void assocs.reload() }} />
    </div>
  )
}
