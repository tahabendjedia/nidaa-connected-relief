import { useEffect, useState } from 'react'
import { Navigate, useNavigate } from 'react-router'
import { ArrowLeftRight, Lock, Radio, ShieldCheck, Smartphone } from 'lucide-react'
import { t } from '@/i18n'
import { useAuth, homeFor } from '@/auth/AuthContext'
import { API_URL, ApiError, USE_MOCK, api } from '@/api/client'
import { errorText } from '@/lib/errors'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Field } from '@/components/ui/label'
import { InlineAlert, Logo } from '@/components/domain'
import { cn } from '@/lib/utils'
import { DEV_ACCESS, DevEntry } from '@/auth/devAccess'

function ServerStatus() {
  const [ok, setOk] = useState<boolean | null>(null)
  useEffect(() => {
    let alive = true
    const timer = setTimeout(() => alive && setOk(false), 3000)
    api.get('/health').then(() => alive && setOk(true)).catch(() => alive && setOk(false)).finally(() => clearTimeout(timer))
    return () => { alive = false; clearTimeout(timer) }
  }, [])
  const host = USE_MOCK ? t('common.mock_mode') : API_URL.replace(/^https?:\/\//, '')
  return (
    <p className="flex items-center justify-center gap-2 text-[13px] text-muted-foreground">
      <span className={cn('size-2 rounded-full', ok === null ? 'bg-muted-foreground/40' : ok ? 'bg-success' : 'bg-destructive')} aria-hidden />
      <span>{t('login.server')}</span>
      <span className="ltr num">{host}</span>
    </p>
  )
}

export default function Login() {
  const { user, login } = useAuth()
  const nav = useNavigate()
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)

  if (user) return <Navigate to={homeFor(user.role)} replace />

  async function submit(e: React.FormEvent) {
    e.preventDefault()
    setBusy(true); setError(null)
    try {
      const u = await login(email.trim(), password)
      nav(homeFor(u.role), { replace: true })
    } catch (err) {
      setError(err instanceof ApiError && err.status === 401 ? t('login.error') : errorText(err))
    } finally {
      setBusy(false)
    }
  }

  const features = [
    { icon: Smartphone, title: t('login.f1_title'), body: t('login.f1_body') },
    { icon: ArrowLeftRight, title: t('login.f2_title'), body: t('login.f2_body') },
    { icon: ShieldCheck, title: t('login.f3_title'), body: t('login.f3_body') },
  ]

  return (
    <div className="grid min-h-dvh lg:grid-cols-[1fr_1.1fr]">
      {/* Brand panel (right in RTL) */}
      <section className="relative m-3 hidden overflow-hidden rounded-xl bg-primary p-10 text-primary-foreground lg:flex lg:flex-col">
        <svg className="pointer-events-none absolute -top-40 -left-40 size-[640px] text-white/10" viewBox="0 0 200 200" aria-hidden>
          {[30, 55, 80, 100].map(r => <circle key={r} cx="100" cy="100" r={r} fill="none" stroke="currentColor" strokeWidth="0.6" />)}
        </svg>
        <Logo light />
        <div className="mt-auto grid max-w-lg gap-5">
          <h2 className="whitespace-pre-line text-4xl leading-tight">{t('login.hero_title')}</h2>
          <p className="text-base text-white/75">{t('login.hero_body')}</p>
          <ul className="mt-4 grid gap-4">
            {features.map(f => (
              <li key={f.title} className="flex items-center gap-3">
                <span className="grid size-9 place-items-center rounded-md bg-white/10"><f.icon className="size-4" aria-hidden /></span>
                <span className="grid">
                  <span className="text-sm font-medium">{f.title}</span>
                  <span className="text-[13px] text-white/70">{f.body}</span>
                </span>
              </li>
            ))}
          </ul>
        </div>
      </section>

      {/* Form */}
      <section className="flex flex-col px-5 py-8 lg:items-center lg:justify-center">
        <div className="mb-8 grid gap-4 lg:hidden">
          <Logo />
        </div>
        <form onSubmit={submit} className="flex w-full max-w-sm flex-1 flex-col gap-5 lg:flex-none lg:rounded-xl lg:border lg:bg-card lg:p-7" noValidate>
          <div className="grid gap-1">
            <h1 className="text-2xl">{t('login.title')}</h1>
            <p className="text-sm text-muted-foreground">{t('login.subtitle')}</p>
          </div>
          {DEV_ACCESS ? <DevEntry /> : null}
          {DEV_ACCESS ? <p className="flex items-center gap-3 text-[13px] text-muted-foreground before:h-px before:flex-1 before:bg-border after:h-px after:flex-1 after:bg-border">{t('dev.or')}</p> : null}
          <Field label={t('login.email')} htmlFor="email">
            <Input id="email" type="email" dir="ltr" autoComplete="username" inputMode="email" required value={email} onChange={e => setEmail(e.target.value)} className="h-11 text-end lg:h-9" />
          </Field>
          <Field label={t('login.password')} htmlFor="password">
            <Input id="password" type="password" dir="ltr" autoComplete="current-password" required value={password} onChange={e => setPassword(e.target.value)} className="h-11 text-end lg:h-9" />
          </Field>
          {error ? <InlineAlert tone="destructive" title={error} /> : null}
          <div className="mt-auto grid gap-4 lg:mt-0">
            <Button type="submit" size="xl" className="w-full lg:h-9 lg:text-sm lg:font-medium" disabled={busy || !email || (!password && !DEV_ACCESS)}>
              {t('login.submit')}
            </Button>
            <p className="flex items-center gap-2 text-[13px] text-muted-foreground"><Lock className="size-3.5 shrink-0" aria-hidden />{t('login.accounts_note')}</p>
          </div>
        </form>
        <div className="mt-6 grid gap-2 lg:mt-8">
          <ServerStatus />
          <p className="ltr text-center text-xs text-muted-foreground/80"><Radio className="me-1 inline size-3" aria-hidden />{t('login.footer')}</p>
        </div>
      </section>
    </div>
  )
}
