import { cn } from '@/lib/utils'

/** Accessible switch (role="switch"). The thumb sits at the start (right) when off, in RTL. */
function Switch({ checked, onCheckedChange, id, disabled, className }: { checked: boolean; onCheckedChange: (v: boolean) => void; id?: string; disabled?: boolean; className?: string }) {
  return (
    <button
      type="button" role="switch" id={id} aria-checked={checked} disabled={disabled}
      onClick={() => onCheckedChange(!checked)}
      className={cn('relative inline-flex h-5 w-9 shrink-0 items-center rounded-full border border-transparent transition-colors outline-none focus-visible:ring-[3px] focus-visible:ring-ring/50 disabled:opacity-50', checked ? 'bg-primary' : 'bg-input', className)}
    >
      <span className={cn('pointer-events-none block size-4 rounded-full bg-white shadow-sm transition-transform', checked ? '-translate-x-4' : 'translate-x-0', 'absolute start-0.5')} />
    </button>
  )
}

export { Switch }
