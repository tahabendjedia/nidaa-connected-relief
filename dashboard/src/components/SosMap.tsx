import { useEffect, useMemo } from 'react'
import { MapContainer, Marker, TileLayer, Tooltip, useMap } from 'react-leaflet'
import L from 'leaflet'
import { t } from '@/i18n'
import { catLabel, peopleLabel } from '@/lib/format'
import { priorityColorVar } from '@/components/domain'
import type { Priority, RequestItem } from '@/api/types'

const DEFAULT_CENTER: [number, number] = [36.755, 3.48] // Boumerdès
const iconCache = new Map<string, L.DivIcon>()

function pinIcon(p: Priority, selected: boolean, delivered: boolean) {
  const key = `${p}-${selected}-${delivered}`
  let icon = iconCache.get(key)
  if (!icon) {
    const size = selected ? 34 : 26
    const color = delivered ? '#6b7c86' : priorityColorVar(p)
    icon = L.divIcon({
      className: 'nidaa-pin',
      iconSize: [size, size],
      iconAnchor: [size / 2, size / 2],
      html: `<div style="width:${size}px;height:${size}px;border-radius:999px;background:${color};color:#fff;display:grid;place-items:center;font:600 ${selected ? 14 : 12}px Gabarito,sans-serif;border:2px solid #fff;box-shadow:0 1px 3px rgba(0,0,0,.25)${selected ? ',0 0 0 4px rgba(0,75,136,.25)' : ''}">${p}</div>`,
    })
    iconCache.set(key, icon)
  }
  return icon
}

function FitBounds({ points }: { points: [number, number][] }) {
  const map = useMap()
  const key = points.map(p => p.join(',')).join('|')
  useEffect(() => {
    if (points.length === 0) return
    if (points.length === 1) map.setView(points[0], 13)
    else map.fitBounds(L.latLngBounds(points), { padding: [40, 40], maxZoom: 14 })
    // Fit only when the set of points changes, not on every poll.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key, map])
  return null
}

export function SosMap({ requests, selectedId, onSelect, className }: { requests: RequestItem[]; selectedId?: string | null; onSelect?: (id: string) => void; className?: string }) {
  const located = useMemo(() => requests.filter(r => r.lat !== null && r.lon !== null), [requests])
  const points = useMemo(() => located.map(r => [r.lat!, r.lon!] as [number, number]), [located])
  const missing = requests.length - located.length

  return (
    <div className={className}>
      <div className="relative isolate z-0 h-full overflow-hidden rounded-lg border">
        <MapContainer center={DEFAULT_CENTER} zoom={12} scrollWheelZoom className="h-full w-full" attributionControl>
          <TileLayer url="https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png" attribution='&copy; OpenStreetMap' />
          <FitBounds points={points} />
          {located.map(r => (
            <Marker
              key={r.message_id}
              position={[r.lat!, r.lon!]}
              icon={pinIcon(r.priority, r.message_id === selectedId, r.status === 'DELIVERED')}
              zIndexOffset={r.message_id === selectedId ? 1000 : (4 - r.priority) * 100}
              eventHandlers={{ click: () => onSelect?.(r.message_id) }}
            >
              <Tooltip direction="top" offset={[0, -14]}>{`${catLabel(r.category)} · ${peopleLabel(r.people_count)}`}</Tooltip>
            </Marker>
          ))}
        </MapContainer>
        <div className="pointer-events-none absolute bottom-3 right-3 z-[500] flex items-center gap-3 rounded-md border bg-card/95 px-3 py-1.5 text-xs" dir="rtl">
          <span className="text-muted-foreground">{t('board.legend')}</span>
          {([1, 2, 3] as Priority[]).map(p => (
            <span key={p} className="flex items-center gap-1.5">
              <span className="num grid size-4 place-items-center rounded-full text-[10px] text-white" style={{ background: priorityColorVar(p) }}>{p}</span>
              {t(`priority.${p}`)}
            </span>
          ))}
          {missing > 0 ? <span className="text-muted-foreground">· {t('board.map_no_location', { n: missing })}</span> : null}
        </div>
      </div>
    </div>
  )
}
