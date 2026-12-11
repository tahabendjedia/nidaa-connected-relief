import { useNavigate } from 'react-router'
import { ArrowRight, LogOut } from 'lucide-react'
import { t } from '@/i18n'
import { useAuth } from '@/auth/AuthContext'
import { USE_MOCK } from '@/api/client'
import { cn } from '@/lib/utils'
import { DevRoleSwitch } from '@/auth/devAccess'

/** Top of every volunteer phone screen: title, connection pill, sign-out (or back). Actions live at the bottom. */
export function PhoneHeader({ title, subtitle, online, back }: { title: string; subtitle?: string; online?: boolean; back?: boolean }) {
  const { logout } = useAuth()
  const nav = useNavigate()
  return (
    <>
    {back ? null : <DevRoleSwitch className="mx-4 mt-3 rounded-lg border border-dashed px-3 py-1.5" />}
    <header className="flex items-center gap-3 px-4 pt-5">
      {back ? (
        <button onClick={() => nav(-1)} className="grid size-10 place-items-center rounded-md border bg-card" aria-label={t('common.back')}><ArrowRight className="size-5" /></button>
      ) : null}
      <div className="grid min-w-0 flex-1 gap-0.5">
        <h1 className="truncate text-xl">{title}</h1>
        {subtitle ? <p className="truncate text-[13px] text-muted-foreground">{subtitle}</p> : null}
      </div>
      {online !== undefined ? (
        <span className="flex items-center gap-1.5 rounded-full border bg-card px-2.5 py-1 text-[13px]">
          <span className={cn('size-2 rounded-full', online ? 'bg-success' : 'bg-destructive')} />
          {USE_MOCK ? t('common.mock_mode') : online ? t('tasks.online') : t('tasks.offline')}
        </span>
      ) : null}
      {back ? null : (
        <button onClick={() => { logout(); nav('/login', { replace: true }) }} className="grid size-10 place-items-center rounded-md text-muted-foreground hover:bg-muted" aria-label={t('common.sign_out')}>
          <LogOut className="size-5 -scale-x-100" />
        </button>
      )}
    </header>
    </>
  )
}
