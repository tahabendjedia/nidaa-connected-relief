import * as React from 'react'
import { Dialog as D } from 'radix-ui'
import { X } from 'lucide-react'
import { cn } from '@/lib/utils'
import { t } from '@/i18n'

/** Side sheet (desktop forms, SOS detail). Slides in from the start edge (left in RTL is the far side). */
function Sheet({ open, onOpenChange, title, description, children, footer, className }: {
  open: boolean; onOpenChange: (o: boolean) => void; title: React.ReactNode; description?: React.ReactNode
  children: React.ReactNode; footer?: React.ReactNode; className?: string
}) {
  return (
    <D.Root open={open} onOpenChange={onOpenChange}>
      <D.Portal>
        <D.Overlay className="fixed inset-0 z-50 bg-black/30 data-[state=open]:animate-in data-[state=open]:fade-in-0 data-[state=closed]:animate-out data-[state=closed]:fade-out-0" />
        <D.Content
          dir="rtl"
          className={cn(
            'fixed inset-y-0 left-0 z-50 flex w-full max-w-md flex-col border-e bg-card shadow-xl outline-none',
            'data-[state=open]:animate-in data-[state=open]:slide-in-from-left data-[state=closed]:animate-out data-[state=closed]:slide-out-to-left',
            className,
          )}
        >
          <div className="flex items-start justify-between gap-4 border-b px-6 py-5">
            <div className="grid gap-1">
              <D.Title className="font-heading text-lg font-medium">{title}</D.Title>
              {description ? <D.Description className="text-sm text-muted-foreground">{description}</D.Description> : <D.Description className="sr-only">{title}</D.Description>}
            </div>
            <D.Close className="rounded-md p-1 text-muted-foreground hover:bg-muted" aria-label={t('common.close')}><X className="size-5" /></D.Close>
          </div>
          <div className="flex-1 overflow-y-auto px-6 py-5">{children}</div>
          {footer ? <div className="flex items-center gap-2 border-t px-6 py-4">{footer}</div> : null}
        </D.Content>
      </D.Portal>
    </D.Root>
  )
}

/** Centered confirm dialog (shadcn AlertDialog look). */
function ConfirmDialog({ open, onOpenChange, title, body, children, actions, tone = 'default' }: {
  open: boolean; onOpenChange: (o: boolean) => void; title: React.ReactNode; body?: React.ReactNode
  children?: React.ReactNode; actions: React.ReactNode; tone?: 'default' | 'destructive'
}) {
  return (
    <D.Root open={open} onOpenChange={onOpenChange}>
      <D.Portal>
        <D.Overlay className="fixed inset-0 z-50 bg-black/40 data-[state=open]:animate-in data-[state=open]:fade-in-0" />
        <D.Content dir="rtl" className={cn(
          'fixed z-50 grid w-full gap-4 border bg-card p-6 shadow-xl outline-none',
          'inset-x-0 bottom-0 rounded-t-xl sm:inset-x-auto sm:bottom-auto sm:top-1/2 sm:left-1/2 sm:max-w-md sm:-translate-x-1/2 sm:-translate-y-1/2 sm:rounded-xl',
          'data-[state=open]:animate-in data-[state=open]:fade-in-0 data-[state=open]:slide-in-from-bottom-4',
          tone === 'destructive' && 'border-destructive/40',
        )}>
          <div className="grid gap-1.5">
            <D.Title className={cn('font-heading text-lg font-medium', tone === 'destructive' && 'text-destructive')}>{title}</D.Title>
            <D.Description className="text-sm text-muted-foreground">{body ?? ''}</D.Description>
          </div>
          {children}
          <div className="grid gap-2 sm:flex sm:flex-row sm:justify-start">{actions}</div>
        </D.Content>
      </D.Portal>
    </D.Root>
  )
}

export { Sheet, ConfirmDialog }
