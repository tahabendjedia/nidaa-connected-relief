import { useState } from 'react'
import { Scanner, type IScannerError } from '@yudiel/react-qr-scanner'
import { CameraOff } from 'lucide-react'
import { t } from '@/i18n'
import { cn } from '@/lib/utils'

/** Camera QR reader. The household QR holds the raw hh_token (a UUID). */
export function QrScanner({ onCode, className }: { onCode: (code: string) => void; className?: string }) {
  const [error, setError] = useState<string | null>(null)
  const onError = (e: IScannerError) => setError(e.kind === 'permission-denied' ? t('scan.camera_denied') : t('scan.camera_unavailable'))
  return (
    <div className={cn('relative overflow-hidden rounded-lg bg-black', className)}>
      {error ? (
        <div className="grid h-full min-h-64 place-items-center gap-2 p-6 text-center text-sm text-white/80">
          <CameraOff className="size-6" aria-hidden />
          <p>{error}</p>
        </div>
      ) : (
        <Scanner
          onScan={codes => { const v = codes[0]?.rawValue?.trim(); if (v) onCode(v) }}
          onError={onError}
          formats={['qr_code']}
          sound={false}
          components={{ finder: true, torch: true }}
          styles={{ container: { width: '100%', height: '100%' }, video: { objectFit: 'cover' } }}
        />
      )}
    </div>
  )
}
