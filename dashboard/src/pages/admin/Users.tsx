import { useEffect, useState } from 'react'
import { toast } from 'sonner'
import { Pencil, Plus, Trash2 } from 'lucide-react'
import { t } from '@/i18n'
import { endpoints } from '@/api/endpoints'
import { CAN } from '@/api/capabilities'
import { useApi } from '@/lib/useApi'
import { errorText } from '@/lib/errors'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Field } from '@/components/ui/label'
import { NativeSelect } from '@/components/ui/native-select'
import { Switch } from '@/components/ui/switch'
import { Badge } from '@/components/ui/badge'
import { Sheet, ConfirmDialog } from '@/components/ui/sheet'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table'
import { EmptyState, ErrorState, LoadingState, PageHeader } from '@/components/domain'
import { ROLES, SKILLS, type AdminUser, type Association, type Role, type Skill, type UserBody } from '@/api/types'

const numOrNull = (s: string) => (s.trim() === '' || Number.isNaN(Number(s)) ? null : Number(s))

function UserSheet({ user, associations, onClose, onSaved }: { user: AdminUser | 'new' | null; associations: Association[]; onClose: () => void; onSaved: () => void }) {
  const editing = user && user !== 'new' ? user : null
  const [f, setF] = useState({ display_name: '', email: '', password: '', role: 'VOLUNTEER' as Role, association_id: '', skill: 'GENERAL' as Skill | '', verified: false, lat: '', lon: '' })
  const [busy, setBusy] = useState(false)
  const [confirmDelete, setConfirmDelete] = useState(false)

  useEffect(() => {
    if (!user) return
    const u = editing
    setF({
      display_name: u?.display_name ?? '', email: u?.email ?? '', password: '',
      role: u?.role ?? 'VOLUNTEER', association_id: u?.association_id ? String(u.association_id) : '',
      skill: u ? u.skill ?? '' : 'GENERAL', verified: u?.verified ?? false,
      lat: u?.lat != null ? String(u.lat) : '', lon: u?.lon != null ? String(u.lon) : '',
    })
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [user])

  const set = <K extends keyof typeof f>(k: K, v: (typeof f)[K]) => setF(p => ({ ...p, [k]: v }))
  const isVol = f.role === 'VOLUNTEER'
  const needsAssoc = f.role === 'VOLUNTEER' || f.role === 'ASSOCIATION'
  const pwOk = editing ? f.password === '' || f.password.length >= 8 : f.password.length >= 8
  const valid = f.display_name.trim() && (editing || /\S+@\S+\.\S+/.test(f.email)) && pwOk && (!needsAssoc || f.association_id)

  async function save() {
    setBusy(true)
    const body: UserBody = {
      display_name: f.display_name.trim(), role: f.role,
      association_id: needsAssoc ? Number(f.association_id) : null,
      skill: isVol && f.skill ? f.skill : null,
      verified: f.verified, lat: numOrNull(f.lat), lon: numOrNull(f.lon),
    }
    if (!editing) body.email = f.email.trim()
    if (f.password) body.password = f.password
    try {
      if (editing) await endpoints.updateUser(editing.id, body)
      else await endpoints.createUser(body)
      toast.success(t('stock.saved'))
      onSaved()
    } catch (e) { toast.error(errorText(e)) } finally { setBusy(false) }
  }

  async function remove() {
    if (!editing) return
    try { await endpoints.deleteUser(editing.id); toast.success(t('stock.deleted')); setConfirmDelete(false); onSaved() } catch (e) { toast.error(errorText(e)) }
  }

  return (
    <Sheet
      open={!!user} onOpenChange={o => !o && onClose()}
      title={editing ? t('admin.user_edit') : t('admin.user_new')}
      footer={
        <>
          <Button onClick={save} disabled={!valid || busy}>{t('common.save')}</Button>
          <Button variant="outline" onClick={onClose}>{t('common.cancel')}</Button>
          {editing ? <Button variant="ghost" className="ms-auto text-destructive hover:text-destructive" onClick={() => setConfirmDelete(true)}><Trash2 />{t('admin.delete_user')}</Button> : null}
        </>
      }
    >
      <div className="grid gap-4">
        <Field label={t('admin.name')} htmlFor="u-name"><Input id="u-name" value={f.display_name} onChange={e => set('display_name', e.target.value)} /></Field>
        <Field label={t('admin.email')} htmlFor="u-email">
          <Input id="u-email" type="email" dir="ltr" value={f.email} onChange={e => set('email', e.target.value)} disabled={!!editing} />
        </Field>
        <Field label={t('admin.password')} htmlFor="u-pw" hint={editing ? t('admin.password_keep') : t('admin.password_hint')}>
          <Input id="u-pw" type="password" dir="ltr" value={f.password} onChange={e => set('password', e.target.value)} autoComplete="new-password" aria-invalid={!pwOk && f.password !== ''} />
        </Field>
        <div className="grid grid-cols-2 gap-3">
          <Field label={t('admin.role')} htmlFor="u-role">
            <NativeSelect id="u-role" value={f.role} onChange={e => set('role', e.target.value as Role)}>
              {ROLES.map(r => <option key={r} value={r}>{t(`roles.${r}`)}</option>)}
            </NativeSelect>
          </Field>
          <Field label={t('admin.skill')} htmlFor="u-skill">
            <NativeSelect id="u-skill" value={f.skill} onChange={e => set('skill', e.target.value as Skill)} disabled={!isVol}>
              {!isVol ? <option value="">{t('common.none')}</option> : null}
              {SKILLS.map(s => <option key={s} value={s}>{t(`skills.${s}`)}</option>)}
            </NativeSelect>
          </Field>
        </div>
        <Field label={t('admin.association')} htmlFor="u-assoc">
          <NativeSelect id="u-assoc" value={f.association_id} onChange={e => set('association_id', e.target.value)} disabled={!needsAssoc}>
            <option value="">{t('common.none')}</option>
            {associations.map(a => <option key={a.id} value={a.id}>{a.name}</option>)}
          </NativeSelect>
        </Field>
        <div className="grid grid-cols-2 gap-3">
          <Field label={t('admin.lat')} htmlFor="u-lat"><Input id="u-lat" dir="ltr" inputMode="decimal" value={f.lat} onChange={e => set('lat', e.target.value)} className="num" /></Field>
          <Field label={t('admin.lon')} htmlFor="u-lon"><Input id="u-lon" dir="ltr" inputMode="decimal" value={f.lon} onChange={e => set('lon', e.target.value)} className="num" /></Field>
        </div>
        <label className="flex items-start justify-between gap-4 rounded-lg border p-3">
          <span className="grid gap-0.5"><span className="text-sm font-medium">{t('common.verified')}</span><span className="text-[13px] text-muted-foreground">{t('admin.verified_hint')}</span></span>
          <Switch checked={f.verified} onCheckedChange={v => set('verified', v)} />
        </label>
      </div>
      <ConfirmDialog open={confirmDelete} onOpenChange={setConfirmDelete} tone="destructive" title={t('admin.delete_user')} body={t('admin.delete_user_confirm')}
        actions={<><Button variant="destructive" onClick={remove}>{t('common.delete')}</Button><Button variant="outline" onClick={() => setConfirmDelete(false)}>{t('common.cancel')}</Button></>} />
    </Sheet>
  )
}

/** W12. Accounts, roles, skills and volunteer verification. ADMIN only (enforced by the server). */
export default function Users() {
  const users = useApi(() => endpoints.users(), [])
  const assocs = useApi(() => endpoints.associations(), [])
  const [role, setRole] = useState<'' | Role>('')
  const [editing, setEditing] = useState<AdminUser | 'new' | null>(null)

  const assocName = (id: number | null) => (id ? assocs.data?.find(a => a.id === id)?.name ?? `#${id}` : t('common.none'))
  const list = (users.data ?? []).filter(u => !role || u.role === role)
  const pending = (users.data ?? []).filter(u => u.role === 'VOLUNTEER' && !u.verified).length

  async function toggleVerified(u: AdminUser, v: boolean) {
    users.setData(prev => prev?.map(x => (x.id === u.id ? { ...x, verified: v } : x)) ?? null)
    try { await endpoints.updateUser(u.id, { verified: v }) } catch (e) { toast.error(errorText(e)); void users.reload() }
  }

  return (
    <div className="grid gap-6">
      <PageHeader
        title={t('admin.users_title')}
        subtitle={t('admin.users_subtitle')}
        actions={
          <>
            <NativeSelect value={role} onChange={e => setRole(e.target.value as Role | '')} className="w-44">
              <option value="">{t('admin.filter_role')}</option>
              {ROLES.map(r => <option key={r} value={r}>{t(`roles.${r}`)}</option>)}
            </NativeSelect>
            <Button onClick={() => setEditing('new')}><Plus />{t('admin.users_add')}</Button>
          </>
        }
      />
      {pending ? <p className="text-sm text-muted-foreground"><Badge variant="warning" className="me-2"><span className="num">{pending}</span></Badge>{t('admin.pending')}</p> : null}

      {users.loading && !users.data ? <LoadingState /> : users.error ? <ErrorState text={errorText(users.error)} onRetry={users.reload} /> : !list.length ? <EmptyState text={t('admin.empty_users')} /> : (
        <div className="overflow-x-auto rounded-lg border">
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead>{t('admin.name')}</TableHead>
                <TableHead>{t('admin.email')}</TableHead>
                <TableHead>{t('admin.role')}</TableHead>
                <TableHead>{t('admin.association')}</TableHead>
                <TableHead>{t('admin.skill')}</TableHead>
                <TableHead>{t('admin.verified')}</TableHead>
                <TableHead className="w-12"><span className="sr-only">{t('common.edit')}</span></TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {list.map(u => (
                <TableRow key={u.id}>
                  <TableCell className="font-medium">{u.display_name}</TableCell>
                  <TableCell><bdi className="text-muted-foreground">{u.email}</bdi></TableCell>
                  <TableCell><Badge variant={u.role === 'ADMIN' ? 'default' : 'secondary'}>{t(`roles.${u.role}`)}</Badge></TableCell>
                  <TableCell>{assocName(u.association_id)}</TableCell>
                  <TableCell>{u.skill ? t(`skills.${u.skill}`) : t('common.none')}</TableCell>
                  <TableCell>
                    {u.role === 'VOLUNTEER' ? (
                      <span className="flex items-center gap-2">
                        {CAN.editUsers ? <Switch checked={u.verified} onCheckedChange={v => toggleVerified(u, v)} /> : null}
                        {CAN.editUsers
                          ? <span className="text-[13px] text-muted-foreground">{u.verified ? t('common.verified') : t('common.unverified')}</span>
                          : u.verified ? <Badge variant="success">{t('common.verified')}</Badge> : <Badge variant="warning">{t('common.unverified')}</Badge>}
                      </span>
                    ) : <span className="text-muted-foreground">{t('common.none')}</span>}
                  </TableCell>
                  <TableCell>{CAN.editUsers ? <Button variant="ghost" size="icon-sm" onClick={() => setEditing(u)} aria-label={t('common.edit')}><Pencil /></Button> : null}</TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        </div>
      )}

      <UserSheet user={editing} associations={assocs.data ?? []} onClose={() => setEditing(null)} onSaved={() => { setEditing(null); void users.reload() }} />
    </div>
  )
}
