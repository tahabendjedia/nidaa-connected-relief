import { Link } from 'react-router'
import { t } from '@/i18n'
import { useAuth, homeFor } from '@/auth/AuthContext'
import { Button } from '@/components/ui/button'
import { Logo } from '@/components/domain'

export default function NotFound() {
  const { user } = useAuth()
  return (
    <div className="grid min-h-dvh place-items-center p-6">
      <div className="grid justify-items-center gap-4 text-center">
        <Logo />
        <p className="num text-5xl font-medium text-muted-foreground">404</p>
        <h1 className="text-xl">{t('notfound.title')}</h1>
        <Button asChild><Link to={user ? homeFor(user.role) : '/login'}>{t('notfound.home')}</Link></Button>
      </div>
    </div>
  )
}
