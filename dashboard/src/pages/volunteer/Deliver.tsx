import { Link, useSearchParams } from 'react-router'
import { CheckCircle2, ListChecks, Plus, Share2 } from 'lucide-react'
import { useState } from 'react'
import { t } from '@/i18n'
import { endpoints } from '@/api/endpoints'
import { useApi } from '@/lib/useApi'
import { errorText } from '@/lib/errors'
import { catLabel, num } from '@/lib/format'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { ErrorState, LoadingState } from '@/components/domain'
import { DeliveryForm, HouseholdCard, type DeliveryDone } from '@/pages/shared/delivery'
import { PhoneHeader } from './PhoneHeader'

/** VO-06. The end of the loop: stock went down and a DELIVERED receipt goes back to the family's phone. */
function Done({ d }: { d: DeliveryDone }) {
  return (
    <div className="flex min-h-[calc(100dvh-6rem)] flex-col">
      <div className="grid flex-1 content-center justify-items-center gap-4 px-6 text-center">
        <span className="grid size-16 place-items-center rounded-full bg-success-bg"><CheckCircle2 className="size-8 text-success" /></span>
        <div className="grid gap-1">
          <h1 className="text-2xl">{t('deliver.done_title')}</h1>
          <p className="text-sm text-muted-foreground">{catLabel(d.category)} · {num(d.quantity)}</p>
          <p className="text-sm text-muted-foreground">{t('deliver.done_body')}</p>
        </div>
        {d.res.remaining_quantity !== null ? (
          <div className="flex w-full items-center justify-between rounded-xl border bg-card px-4 py-3 text-sm">
            <span className="text-muted-foreground">{t('deliver.remaining')}{d.lot ? ` · ${d.lot.item_name}` : ''}</span>
            <span className="num font-medium">{num(d.res.remaining_quantity)}</span>
          </div>
        ) : null}
        {d.res.receipt ? <Badge variant="success">{t('deliver.receipt')}</Badge> : null}
      </div>
      <div className="grid gap-2 px-4 pb-5">
        <Button asChild size="xl" variant="outline"><Link to="/v/share"><Share2 />{t('deliver.share_with_family')}</Link></Button>
        <div className="grid grid-cols-2 gap-2">
          <Button asChild size="lg" variant="secondary"><Link to="/v/scan"><Plus />{t('deliver.new_delivery')}</Link></Button>
          <Button asChild size="lg"><Link to="/v/tasks"><ListChecks />{t('deliver.back_tasks')}</Link></Button>
        </div>
      </div>
    </div>
  )
}

/** VO-04 / VO-05 / VO-07 · W7 + W8. Phone delivery form; the confirm button sits at the bottom. */
export default function VolunteerDeliver() {
  const [params] = useSearchParams()
  const hh = params.get('hh') ?? ''
  const request = params.get('request')
  const [done, setDone] = useState<DeliveryDone | null>(null)

  const lookup = useApi(() => endpoints.household(hh), [hh])
  const tasks = useApi(() => endpoints.myTasks(), [])
  const linkable = (tasks.data ?? []).filter(r => r.status === 'ASSIGNED')

  if (done) return <Done d={done} />

  return (
    <div className="grid gap-5">
      <PhoneHeader title={t('deliver.title')} back />
      <div className="grid gap-5 px-4">
        {lookup.loading || tasks.loading ? <LoadingState /> : lookup.error ? <ErrorState text={errorText(lookup.error)} onRetry={lookup.reload} /> : (
          <>
            <HouseholdCard token={hh} lookup={lookup.data} className="bg-card" />
            <DeliveryForm
              token={hh}
              requestId={request}
              linkable={linkable}
              large
              onDone={setDone}
              renderSubmit={submit => (
                <div className="sticky bottom-[calc(4.5rem+env(safe-area-inset-bottom))] -mx-4 border-t bg-background/95 px-4 py-3 backdrop-blur">{submit}</div>
              )}
            />
          </>
        )}
      </div>
    </div>
  )
}
