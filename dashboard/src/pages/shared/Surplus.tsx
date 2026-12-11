import { ArrowLeftRight, Info } from 'lucide-react'
import { t } from '@/i18n'
import { endpoints } from '@/api/endpoints'
import { useAuth } from '@/auth/AuthContext'
import { useApi } from '@/lib/useApi'
import { errorText } from '@/lib/errors'
import { isoDay, num } from '@/lib/format'
import { Badge } from '@/components/ui/badge'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table'
import { CategoryTile, EmptyState, ErrorState, InlineAlert, LoadingState, LotStateBadge, PageHeader } from '@/components/domain'

/** W11: lots expiring within 30 days across all associations. View only; transfers happen off the platform (D-10). */
export default function Surplus() {
  const { user } = useAuth()
  const { data, error, loading, reload } = useApi(() => endpoints.surplus(), [])
  return (
    <div className="grid gap-6">
      <PageHeader title={t('surplus.title')} subtitle={t('surplus.subtitle')} />
      <InlineAlert icon={Info} tone="info">{t('surplus.note')}</InlineAlert>
      <div className="rounded-lg border">
        {loading && !data ? <LoadingState /> : error ? <ErrorState text={errorText(error)} onRetry={reload} /> : !data?.length ? <EmptyState icon={ArrowLeftRight} text={t('surplus.empty')} /> : (
          <Table>
            <TableHeader>
              <TableRow className="hover:bg-transparent">
                <TableHead>{t('stock.item')}</TableHead>
                <TableHead>{t('stock.association')}</TableHead>
                <TableHead>{t('surplus.wilaya')}</TableHead>
                <TableHead>{t('stock.quantity')}</TableHead>
                <TableHead>{t('stock.expiry')}</TableHead>
                <TableHead>{t('surplus.expires_in')}</TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {data.map(l => (
                <TableRow key={l.id}>
                  <TableCell>
                    <div className="flex items-center gap-3">
                      <CategoryTile c={l.category} />
                      <div className="grid"><span className="font-medium">{l.item_name}</span><span className="text-[13px] text-muted-foreground">{t(`categories.${l.category}`)}</span></div>
                    </div>
                  </TableCell>
                  <TableCell>
                    <span className="flex items-center gap-2">{l.association_name}{user?.association_id === l.association_id ? <Badge variant="secondary">{t('nav.my_stock')}</Badge> : null}</span>
                  </TableCell>
                  <TableCell className="text-muted-foreground">{l.wilaya}</TableCell>
                  <TableCell className="num font-medium">{num(l.quantity)}</TableCell>
                  <TableCell className="num">{l.expiry_date ? isoDay(l.expiry_date) : '—'}</TableCell>
                  <TableCell><LotStateBadge lot={l} /></TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        )}
      </div>
    </div>
  )
}
