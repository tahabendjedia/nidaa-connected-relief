import { NavLink, Outlet, useNavigate } from 'react-router'
import { ArrowLeftRight, BarChart3, Building2, House, LayoutDashboard, ListChecks, LogOut, Package, ScanLine, Share2, Users } from 'lucide-react'
import { cn } from '@/lib/utils'
import { t } from '@/i18n'
import { useAuth } from '@/auth/AuthContext'
import { USE_MOCK } from '@/api/client'
import { Logo } from '@/components/domain'
import { DevRoleSwitch } from '@/auth/devAccess'
import type { Role } from '@/api/types'

type NavItem = { to: string; label: string; icon: typeof House }
const NAV: Record<Exclude<Role, 'VOLUNTEER'>, { section: string; items: NavItem[] }> = {
  COORDINATOR: {
    section: t('nav.section_ops'),
    items: [
      { to: '/board', label: t('nav.board'), icon: LayoutDashboard },
      { to: '/stats', label: t('nav.stats'), icon: BarChart3 },
      { to: '/stock', label: t('nav.stock_all'), icon: Package },
      { to: '/surplus', label: t('nav.surplus'), icon: ArrowLeftRight },
      { to: '/households', label: t('nav.households'), icon: House },
    ],
  },
  ASSOCIATION: {
    section: t('nav.section_assoc'),
    items: [
      { to: '/board', label: t('nav.board'), icon: LayoutDashboard },
      { to: '/stock', label: t('nav.my_stock'), icon: Package },
      { to: '/surplus', label: t('nav.surplus'), icon: ArrowLeftRight },
      { to: '/deliver', label: t('nav.deliver'), icon: ScanLine },
    ],
  },
  ADMIN: {
    section: t('nav.section_admin'),
    items: [
      { to: '/admin/users', label: t('nav.users'), icon: Users },
      { to: '/admin/associations', label: t('nav.associations'), icon: Building2 },
      { to: '/stats', label: t('nav.stats'), icon: BarChart3 },
    ],
  },
}

function UserCard({ compact }: { compact?: boolean }) {
  const { user, logout } = useAuth()
  const nav = useNavigate()
  if (!user) return null
  const signOut = () => { logout(); nav('/login', { replace: true }) }
  return (
    <div className={cn('flex items-center gap-3 rounded-lg border bg-card p-3', compact && 'border-0 bg-transparent p-0')}>
      <span className="grid size-8 shrink-0 place-items-center rounded-full bg-primary text-sm font-medium text-primary-foreground">{user.display_name.slice(0, 1)}</span>
      {compact ? null : (
        <div className="min-w-0 flex-1">
          <p className="truncate text-sm font-medium">{user.display_name}</p>
          <p className="ltr truncate text-end text-xs text-muted-foreground">{user.email}</p>
        </div>
      )}
      <button onClick={signOut} className="rounded-md p-1.5 text-muted-foreground hover:bg-muted hover:text-foreground" aria-label={t('common.sign_out')} title={t('common.sign_out')}>
        <LogOut className="size-4 -scale-x-100" />
      </button>
    </div>
  )
}

export function AppShell() {
  const { user } = useAuth()
  if (!user || user.role === 'VOLUNTEER') return null
  const nav = NAV[user.role]
  const link = ({ isActive }: { isActive: boolean }) =>
    cn('flex h-9 items-center gap-2.5 rounded-md px-3 text-sm transition-colors', isActive ? 'bg-card font-medium text-foreground shadow-sm ring-1 ring-border' : 'text-muted-foreground hover:bg-card/60 hover:text-foreground')

  return (
    <div className="min-h-dvh md:flex">
      {/* Sidebar (right side in RTL) */}
      <aside className="hidden w-60 shrink-0 flex-col gap-6 px-4 py-6 md:flex">
        <div className="flex items-center justify-between px-2">
          <Logo />
          {USE_MOCK ? <span className="rounded-md bg-warning-bg px-1.5 py-0.5 text-[11px] text-warning">{t('common.mock_mode')}</span> : null}
        </div>
        <nav className="grid gap-1" aria-label={nav.section}>
          <p className="px-3 pb-1 text-[13px] text-muted-foreground">{nav.section}</p>
          {nav.items.map(i => (
            <NavLink key={i.to} to={i.to} className={link}>
              <i.icon className="size-4" aria-hidden />
              <span>{i.label}</span>
            </NavLink>
          ))}
        </nav>
        <div className="mt-auto grid gap-3"><DevRoleSwitch className="px-1" /><UserCard /></div>
      </aside>

      {/* Top bar on small screens */}
      <header className="sticky top-0 z-30 border-b bg-background/95 backdrop-blur md:hidden">
        <div className="flex items-center justify-between px-4 py-3"><Logo /><UserCard compact /></div>
        <DevRoleSwitch className="px-4 pb-2" />
        <nav className="flex gap-1 overflow-x-auto px-3 pb-3">
          {nav.items.map(i => (
            <NavLink key={i.to} to={i.to} className={link}><i.icon className="size-4" aria-hidden /><span className="whitespace-nowrap">{i.label}</span></NavLink>
          ))}
        </nav>
      </header>

      <main className="min-w-0 flex-1 p-3 md:ps-0">
        <div className="min-h-[calc(100dvh-1.5rem)] rounded-xl border bg-card p-5 md:p-8">
          <Outlet />
        </div>
      </main>
    </div>
  )
}

/** Volunteer phone web app: one column, thumb-reach tab bar at the bottom. */
export function PhoneShell() {
  const tab = ({ isActive }: { isActive: boolean }) =>
    cn('flex flex-1 flex-col items-center gap-1 py-2 text-[13px]', isActive ? 'text-primary font-medium' : 'text-muted-foreground')
  return (
    <div className="mx-auto flex min-h-dvh max-w-md flex-col bg-background">
      <div className="flex-1 pb-24"><Outlet /></div>
      <nav className="fixed inset-x-0 bottom-0 z-30 mx-auto flex max-w-md border-t bg-card pb-[env(safe-area-inset-bottom)]" aria-label={t('nav.tasks')}>
        <NavLink to="/v/tasks" className={tab}><ListChecks className="size-5" /><span>{t('nav.tasks')}</span></NavLink>
        <NavLink to="/v/scan" className={tab}><ScanLine className="size-5" /><span>{t('nav.scan')}</span></NavLink>
        <NavLink to="/v/share" className={tab}><Share2 className="size-5" /><span>{t('nav.share')}</span></NavLink>
      </nav>
    </div>
  )
}

export { UserCard }
