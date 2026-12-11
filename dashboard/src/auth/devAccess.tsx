import { useNavigate } from 'react-router'
import { toast } from 'sonner'
import { Building2, ClipboardList, Shield, Smartphone } from 'lucide-react'
import { t } from '@/i18n'
import { USE_MOCK } from '@/api/client'
import { errorText } from '@/lib/errors'
import { cn } from '@/lib/utils'
import { useAuth, homeFor } from './AuthContext'
import type { Role } from '@/api/types'

/**
 * Direct access for mock mode only (`npm run dev:mock`): no password, one click per role.
 * With the real backend (USE_MOCK off) none of this renders and the normal sign-in applies.
 */
export const DEV_ACCESS = USE_MOCK

export const DEV_ACCOUNTS: { role: Role; email: string; icon: typeof Shield }[] = [
  { role: 'COORDINATOR', email: 'coord@nidaa.test', icon: ClipboardList },
  { role: 'ASSOCIATION', email: 'nour@nidaa.test', icon: Building2 },
  { role: 'ADMIN', email: 'admin@nidaa.test', icon: Shield },
  { role: 'VOLUNTEER', email: 'vol.med@nidaa.test', icon: Smartphone },
]

export function useEnterAs() {
  const { login } = useAuth()
  const nav = useNavigate()
  return async (email: string) => {
    try {
      const u = await login(email, '')
      nav(homeFor(u.role), { replace: true })
    } catch (e) {
      toast.error(errorText(e))
    }
  }
}

/** One button per role (sign-in page). */
export function DevEntry({ className }: { className?: string }) {
  const enter = useEnterAs()
  if (!DEV_ACCESS) return null
  return (
    <div className={cn('grid gap-2', className)}>
      <p className="text-sm font-medium">{t('dev.enter_title')}</p>
      <div className="grid grid-cols-2 gap-2">
        {DEV_ACCOUNTS.map(a => (
          <button key={a.role} type="button" onClick={() => void enter(a.email)}
            className="flex h-12 items-center gap-2 rounded-lg border bg-card px-3 text-sm transition-colors hover:bg-muted">
            <a.icon className="size-4 text-muted-foreground" />
            {t(`roles.${a.role}`)}
          </button>
        ))}
      </div>
    </div>
  )
}

/** Compact role switcher shown inside the app (sidebar, phone header). */
export function DevRoleSwitch({ className }: { className?: string }) {
  const { user } = useAuth()
  const enter = useEnterAs()
  if (!DEV_ACCESS || !user) return null
  return (
    <label className={cn('flex items-center gap-2 text-[13px] text-muted-foreground', className)}>
      <span className="shrink-0">{t('dev.view_as')}</span>
      <select
        value={DEV_ACCOUNTS.find(a => a.role === user.role)?.email ?? ''}
        onChange={e => void enter(e.target.value)}
        className="h-8 min-w-0 flex-1 rounded-md border bg-card px-2 text-[13px] text-foreground outline-none focus-visible:ring-[3px] focus-visible:ring-ring/40"
      >
        {DEV_ACCOUNTS.map(a => <option key={a.role} value={a.email}>{t(`roles.${a.role}`)}</option>)}
      </select>
    </label>
  )
}
