import { QRCodeSVG } from 'qrcode.react'
import { Download, Info, ShieldCheck, Smartphone } from 'lucide-react'
import { t } from '@/i18n'
import { API_URL } from '@/api/client'
import { Button } from '@/components/ui/button'
import { PhoneHeader } from './PhoneHeader'

// Not in docs/contracts.md yet: the backend serves the release APK here (agreed separately, see agent/decisions.md).
const APK_URL = `${API_URL.replace(/\/$/, '')}/app/nidaa.apk`

/** VO-08. Give the family app to a family that does not have it. One QR on this screen. */
export default function Share() {
  const canShare = typeof navigator !== 'undefined' && 'share' in navigator
  const share = () => navigator.share({ title: t('app.name'), text: t('share.subtitle'), url: APK_URL }).catch(() => {})

  return (
    <div className="flex min-h-[calc(100dvh-6rem)] flex-col gap-5">
      <PhoneHeader title={t('share.title')} subtitle={t('share.subtitle')} />
      <div className="grid flex-1 content-start gap-4 px-4">
        <section className="grid justify-items-center gap-3 rounded-xl border bg-card p-5 text-center">
          <h2 className="font-medium">{t('share.qr_title')}</h2>
          <div className="rounded-lg border bg-white p-3"><QRCodeSVG value={APK_URL} size={200} level="M" /></div>
          <bdi className="num text-[13px] text-muted-foreground">{APK_URL.replace(/^https?:\/\//, '')}</bdi>
          <p className="text-[13px] text-muted-foreground">{t('share.qr_hint')}</p>
        </section>

        <section className="grid gap-3 rounded-xl border bg-card p-4">
          <h2 className="text-sm font-medium">{t('share.offline_title')}</h2>
          <div className="flex items-center gap-3">
            <span className="grid size-10 place-items-center rounded-md bg-muted"><Smartphone className="size-5" /></span>
            <div className="grid">
              <bdi className="num text-sm font-medium">{t('share.file')}</bdi>
              <span className="text-[13px] text-muted-foreground">{t('share.send_hint')}</span>
            </div>
          </div>
        </section>

        <p className="flex items-start gap-2 rounded-lg bg-p3-bg px-3 py-2 text-[13px] text-p3"><Info className="mt-0.5 size-4 shrink-0" />{t('share.install_hint')}</p>
        <p className="flex items-start gap-2 text-[13px] text-muted-foreground"><ShieldCheck className="mt-0.5 size-4 shrink-0" />{t('share.privacy')}</p>
      </div>
      <div className="grid gap-2 px-4 pb-5">
        {canShare ? <Button size="xl" onClick={share}>{t('share.send_file')}</Button> : null}
        <Button asChild size="lg" variant={canShare ? 'outline' : 'default'}><a href={APK_URL} download><Download />{t('share.file')}</a></Button>
      </div>
    </div>
  )
}
