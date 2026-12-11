import { useState } from 'react'
import { useNavigate, useSearchParams } from 'react-router'
import { t } from '@/i18n'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { QrScanner } from '@/components/QrScanner'
import { PhoneHeader } from './PhoneHeader'

/** VO-03 · W6. Scan the family's household QR, or type the code. Leads to the delivery form. */
export default function Scan() {
  const nav = useNavigate()
  const [params] = useSearchParams()
  const request = params.get('request')
  const [code, setCode] = useState('')

  const go = (raw: string) => {
    const v = raw.trim()
    if (!v) return
    const q = new URLSearchParams({ hh: v })
    if (request) q.set('request', request)
    nav(`/v/deliver?${q}`)
  }

  return (
    <div className="flex min-h-[calc(100dvh-6rem)] flex-col gap-4">
      <PhoneHeader title={t('scan.title')} subtitle={t('scan.hint')} back={!!request} />
      <div className="flex-1 px-4">
        <QrScanner onCode={go} className="h-full min-h-72 w-full" />
      </div>
      {/* Manual entry sits at the bottom, within thumb reach. */}
      <form className="grid gap-3 rounded-t-2xl border-t bg-card px-4 pt-4 pb-5" onSubmit={e => { e.preventDefault(); go(code) }}>
        <label htmlFor="hh" className="text-sm font-medium">{t('scan.manual')}</label>
        <div className="flex gap-2">
          <Input id="hh" dir="ltr" value={code} onChange={e => setCode(e.target.value)} placeholder={t('scan.manual_placeholder')} className="num h-12 flex-1" autoComplete="off" />
          <Button type="submit" size="lg" className="h-12" disabled={!code.trim()}>{t('scan.use')}</Button>
        </div>
      </form>
    </div>
  )
}
