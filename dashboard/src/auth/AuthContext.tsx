import { createContext, useCallback, useContext, useEffect, useMemo, useState } from 'react'
import { Navigate, useLocation } from 'react-router'
import { endpoints } from '@/api/endpoints'
import { tokenStore } from '@/api/client'
import type { Role, User } from '@/api/types'

interface AuthState {
  user: User | null
  ready: boolean
  login: (email: string, password: string) => Promise<User>
  logout: () => void
}

const Ctx = createContext<AuthState | null>(null)

// Set when the person signs out on purpose, so mock-mode direct entry doesn't sign them straight back in.
const SIGNED_OUT_KEY = 'nidaa.signedOut'
export const signedOutOnPurpose = () => sessionStorage.getItem(SIGNED_OUT_KEY) === '1'

export function AuthProvider({ children }: { children: React.ReactNode }) {
  const [user, setUser] = useState<User | null>(null)
  const [ready, setReady] = useState(false)

  useEffect(() => {
    if (!tokenStore.get()) { setReady(true); return }
    endpoints.me().then(setUser).catch(() => tokenStore.clear()).finally(() => setReady(true))
  }, [])

  const login = useCallback(async (email: string, password: string) => {
    const res = await endpoints.login(email, password)
    tokenStore.set(res.access_token)
    sessionStorage.removeItem(SIGNED_OUT_KEY)
    setUser(res.user)
    return res.user
  }, [])

  const logout = useCallback(() => {
    tokenStore.clear()
    sessionStorage.setItem(SIGNED_OUT_KEY, '1')
    setUser(null)
  }, [])

  const value = useMemo(() => ({ user, ready, login, logout }), [user, ready, login, logout])
  return <Ctx.Provider value={value}>{children}</Ctx.Provider>
}

export function useAuth() {
  const v = useContext(Ctx)
  if (!v) throw new Error('useAuth outside AuthProvider')
  return v
}

/** Where each role lands after sign-in. */
export function homeFor(role: Role): string {
  switch (role) {
    case 'ADMIN': return '/admin/users'
    case 'VOLUNTEER': return '/v/tasks'
    default: return '/board'
  }
}

/** Route guard. Hiding pages is for usability only: the server enforces every role. */
export function RequireRole({ roles, children }: { roles: Role[]; children: React.ReactNode }) {
  const { user, ready } = useAuth()
  const loc = useLocation()
  if (!ready) return null
  if (!user) return <Navigate to="/login" replace state={{ from: loc.pathname }} />
  if (!roles.includes(user.role)) return <Navigate to={homeFor(user.role)} replace />
  return <>{children}</>
}
