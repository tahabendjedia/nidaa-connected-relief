import { cn } from '@/lib/utils'

/** shadcn Tabs list look, used as a filter. */
function Segmented<T extends string>({ value, onChange, options, className }: { value: T; onChange: (v: T) => void; options: { value: T; label: React.ReactNode }[]; className?: string }) {
  return (
    <div role="tablist" className={cn('inline-flex h-9 items-center rounded-lg bg-muted p-1 text-muted-foreground', className)}>
      {options.map(o => (
        <button
          key={o.value} type="button" role="tab" aria-selected={value === o.value}
          onClick={() => onChange(o.value)}
          className={cn('inline-flex h-7 items-center gap-1.5 rounded-md px-3 text-sm font-medium whitespace-nowrap transition-colors', value === o.value ? 'bg-card text-foreground shadow-sm' : 'hover:text-foreground')}
        >
          {o.label}
        </button>
      ))}
    </div>
  )
}

export { Segmented }
