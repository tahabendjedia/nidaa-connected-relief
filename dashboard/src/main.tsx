import { StrictMode, useEffect, useRef } from 'react'
import { createRoot } from 'react-dom/client'
import { createBrowserRouter, Navigate, RouterProvider, useLocation } from 'react-router'
import { Toaster } from 'sonner'
import './index.css'
import { AuthProvider, RequireRole, homeFor, signedOutOnPurpose, useAuth } from '@/auth/AuthContext'
import { AppShell, PhoneShell } from '@/components/layout'
import Login from '@/pages/shared/Login'
import Board from '@/pages/shared/Board'
import Stats from '@/pages/shared/Stats'
import Stock from '@/pages/shared/Stock'
import Surplus from '@/pages/shared/Surplus'
import NotFound from '@/pages/shared/NotFound'
import Households from '@/pages/coordinator/Households'
import AssociationDeliver from '@/pages/association/Deliver'
import Users from '@/pages/admin/Users'
import Associations from '@/pages/admin/Associations'
import Tasks from '@/pages/volunteer/Tasks'
import Scan from '@/pages/volunteer/Scan'
import VolunteerDeliver from '@/pages/volunteer/Deliver'
import Share from '@/pages/volunteer/Share'
import { DEV_ACCESS, DEV_ACCOUNTS } from '@/auth/devAccess'
import type { Role } from '@/api/types'

/**
 * Mock mode only: with nobody signed in, enter directly as the first test account allowed on this page
 * (coordinator for "/"). With the real backend this does nothing and the sign-in page is used.
 */
function DirectEntry({ roles }: { roles: Role[] }) {
  const { user, ready, login } = useAuth()
  const { pathname } = useLocation()
  const started = useRef(false)
  // Pages owned by one role open as that role, so a deep link lands on the page itself.
  const byPath: Role | null = pathname.startsWith('/admin') ? 'ADMIN' : pathname.startsWith('/v') ? 'VOLUNTEER'
    : pathname.startsWith('/households') ? 'COORDINATOR' : pathname.startsWith('/deliver') ? 'ASSOCIATION' : null
  const account = DEV_ACCOUNTS.find(a => a.role === byPath) ?? DEV_ACCOUNTS.find(a => roles.includes(a.role))
  const skip = signedOutOnPurpose()
  useEffect(() => {
    if (!DEV_ACCESS || skip || !ready || user || !account || started.current) return
    started.current = true
    void login(account.email, '')
  }, [skip, ready, user, account, login])
  return skip ? <Navigate to="/login" replace /> : null
}

function Home() {
  const { user, ready } = useAuth()
  if (!ready) return null
  if (!user) return DEV_ACCESS ? <DirectEntry roles={['COORDINATOR']} /> : <Navigate to="/login" replace />
  return <Navigate to={homeFor(user.role)} replace />
}

function Guard({ roles, children }: { roles: Role[]; children: React.ReactNode }) {
  const { user, ready } = useAuth()
  if (DEV_ACCESS && ready && !user) return <DirectEntry roles={roles} />
  return <RequireRole roles={roles}>{children}</RequireRole>
}

// Guards only steer people to their own pages. Every route is checked again on the server (contracts §7).
const only = (roles: Role[], el: React.ReactNode) => <Guard roles={roles}>{el}</Guard>

const router = createBrowserRouter([
  { path: '/', element: <Home /> },
  { path: '/login', element: <Login /> },
  {
    element: only(['ADMIN', 'COORDINATOR', 'ASSOCIATION'], <AppShell />),
    children: [
      { path: '/board', element: only(['COORDINATOR', 'ASSOCIATION'], <Board />) },
      { path: '/stats', element: only(['ADMIN', 'COORDINATOR'], <Stats />) },
      { path: '/stock', element: only(['COORDINATOR', 'ASSOCIATION'], <Stock />) },
      { path: '/surplus', element: only(['COORDINATOR', 'ASSOCIATION'], <Surplus />) },
      { path: '/households', element: only(['COORDINATOR'], <Households />) },
      { path: '/deliver', element: only(['ASSOCIATION'], <AssociationDeliver />) },
      { path: '/admin/users', element: only(['ADMIN'], <Users />) },
      { path: '/admin/associations', element: only(['ADMIN'], <Associations />) },
    ],
  },
  {
    path: '/v',
    element: only(['VOLUNTEER'], <PhoneShell />),
    children: [
      { index: true, element: <Navigate to="/v/tasks" replace /> },
      { path: 'tasks', element: <Tasks /> },
      { path: 'scan', element: <Scan /> },
      { path: 'deliver', element: <VolunteerDeliver /> },
      { path: 'share', element: <Share /> },
    ],
  },
  { path: '*', element: <NotFound /> },
])

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <AuthProvider>
      <RouterProvider router={router} />
      <Toaster dir="rtl" position="top-center" richColors closeButton />
    </AuthProvider>
  </StrictMode>,
)
