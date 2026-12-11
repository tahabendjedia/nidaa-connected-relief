// In-browser fake backend that follows docs/contracts.md §6, for building and demoing the dashboard
// before the API is ready (`npm run dev:mock`). All data is invented. Role checks mirror §6.1 so the
// UI behaves the same way it will against the real server. State is kept in localStorage.

import type {
  AdminUser, Association, InventoryLot, Receipt, ReceiptStatus, RequestItem, RequestStatus, Role, Skill, SosCategory,
  StockCategory,
} from './types'

type Res = { status: number; body: unknown }

interface MockUser extends AdminUser { password: string }
interface MockHousehold {
  id: number
  token: string
  members_count: number
  commune: string | null
  duplicate_warnings: number
  deliveries: { category: StockCategory; quantity: number; association_id: number; delivered_at: string; override: boolean }[]
}
interface MockRequest extends Omit<RequestItem, 'assigned_user' | 'assigned_association' | 'suggestion'> {
  assigned_user_id: number | null
  assigned_association_id: number | null
  hh_token: string | null
  commune: string
}
interface DB {
  users: MockUser[]
  associations: Association[]
  lots: Omit<InventoryLot, 'is_low' | 'is_expiring' | 'is_expired'>[]
  requests: MockRequest[]
  households: MockHousehold[]
  receipts: Receipt[]
  seq: number
}

const KEY = 'nidaa.mock.db.v1'
const DAY = 86_400_000
const now = () => Date.now()
const iso = (ms: number) => new Date(ms).toISOString()
const isoDate = (ms: number) => new Date(ms).toISOString().slice(0, 10)
const PASSWORD = 'Nidaa-Demo-2026'

function seed(): DB {
  const t = now()
  const associations: Association[] = [
    { id: 1, name: 'جمعية نور الخيرية', wilaya: 'بومرداس', lat: 36.7606, lon: 3.4772, verified: true },
    { id: 2, name: 'جمعية الرحمة', wilaya: 'الجزائر', lat: 36.7372, lon: 3.0865, verified: true },
    { id: 3, name: 'جمعية الأمل', wilaya: 'بومرداس', lat: 36.7262, lon: 3.5528, verified: true },
    { id: 4, name: 'جمعية الهلال', wilaya: 'تيزي وزو', lat: 36.7118, lon: 4.0459, verified: false },
  ]
  const u = (id: number, email: string, role: Role, display_name: string, association_id: number | null, skill: Skill | null, verified: boolean, lat: number | null = null, lon: number | null = null): MockUser =>
    ({ id, email, role, display_name, association_id, skill, verified, lat, lon, password: PASSWORD })
  const users: MockUser[] = [
    u(1, 'admin@nidaa.test', 'ADMIN', 'مدير المنصة', null, null, true),
    u(2, 'coord@nidaa.test', 'COORDINATOR', 'منسّق العمليات', null, null, true),
    u(3, 'nour@nidaa.test', 'ASSOCIATION', 'جمعية نور الخيرية', 1, null, true),
    u(4, 'rahma@nidaa.test', 'ASSOCIATION', 'جمعية الرحمة', 2, null, true),
    u(5, 'vol.med@nidaa.test', 'VOLUNTEER', 'د. أمينة ب.', 1, 'MEDICAL', true, 36.7581, 3.4705),
    u(6, 'vol.log@nidaa.test', 'VOLUNTEER', 'كريم س.', 2, 'LOGISTICS', true, 36.7441, 3.4402),
    u(7, 'vol.new@nidaa.test', 'VOLUNTEER', 'ليلى م.', 1, 'GENERAL', false, 36.7652, 3.4911),
    u(8, 'sami@nidaa.test', 'VOLUNTEER', 'سامي ع.', 3, 'GENERAL', true, 36.7301, 3.5422),
    u(9, 'yacine@nidaa.test', 'VOLUNTEER', 'ياسين ح.', 3, 'MEDICAL', true, 36.7203, 3.5651),
  ]
  const exp = (days: number | null) => (days === null ? null : isoDate(t + days * DAY))
  const lots: DB['lots'] = [
    { id: 1, association_id: 1, category: 'MEDICAL', item_name: 'باراسيتامول 500 ملغ', quantity: 40, expiry_date: exp(-6) },
    { id: 2, association_id: 1, category: 'MEDICAL', item_name: 'ضمادات معقّمة', quantity: 6, expiry_date: exp(95) },
    { id: 3, association_id: 1, category: 'FOOD', item_name: 'حليب أطفال مجفّف', quantity: 18, expiry_date: exp(18) },
    { id: 4, association_id: 1, category: 'FOOD', item_name: 'تمر', quantity: 30, expiry_date: exp(24) },
    { id: 5, association_id: 1, category: 'WATER', item_name: 'مياه معدنية 1.5 ل', quantity: 240, expiry_date: exp(201) },
    { id: 6, association_id: 1, category: 'FOOD', item_name: 'أرز 5 كغ', quantity: 60, expiry_date: exp(272) },
    { id: 7, association_id: 1, category: 'SHELTER', item_name: 'بطانيات صوفية', quantity: 85, expiry_date: null },
    { id: 8, association_id: 1, category: 'SHELTER', item_name: 'خيمة عائلية', quantity: 12, expiry_date: null },
    { id: 9, association_id: 2, category: 'WATER', item_name: 'مياه معدنية 0.5 ل', quantity: 320, expiry_date: exp(12) },
    { id: 10, association_id: 2, category: 'MEDICAL', item_name: 'حقيبة إسعافات أولية', quantity: 9, expiry_date: exp(140) },
    { id: 11, association_id: 2, category: 'FOOD', item_name: 'معلّبات عدس', quantity: 75, expiry_date: exp(27) },
    { id: 12, association_id: 3, category: 'FOOD', item_name: 'دقيق 10 كغ', quantity: 22, expiry_date: exp(60) },
    { id: 13, association_id: 3, category: 'WATER', item_name: 'مياه معدنية 1.5 ل', quantity: 90, expiry_date: exp(8) },
    { id: 14, association_id: 3, category: 'SHELTER', item_name: 'فراش إسفنجي', quantity: 4, expiry_date: null },
  ]
  const r = (id: string, category: SosCategory, severity: 1 | 2 | 3, lat: number, lon: number, people: number, cond: RequestItem['condition'], hops: number, minsAgo: number, commune: string, note: string | null, status: RequestStatus = 'OPEN', assigned_user_id: number | null = null, hh: string | null = null): MockRequest => {
    const priority = (category === 'TRAPPED' ? 1 : 4 - severity) as 1 | 2 | 3
    const received = t - minsAgo * 60_000
    return {
      message_id: id, category, priority, severity, lat, lon, accuracy: 12 + (hops * 7) % 30, fix_age_s: 4 + hops * 30,
      people_count: people, condition: cond, note, hops, status,
      created_at: iso(received - (hops + 1) * 6 * 60_000), received_at: iso(received),
      assigned_user_id, assigned_association_id: assigned_user_id ? users.find(x => x.id === assigned_user_id)!.association_id : null,
      hh_token: hh, commune,
    }
  }
  const requests: MockRequest[] = [
    r('3f6a1c2e-8b4d-4e21-9a77-0c5d2e1f9a01', 'MEDICAL', 3, 36.7642, 3.4688, 4, 'INJURED', 3, 4, 'بومرداس', 'قرب المسجد، مسنّ مصاب بالسكري', 'OPEN', null, '7f3a9c1d-2b4e-4f6a-8c1d-3e5f7a9b0c11'),
    r('9d2b7e4f-1a3c-4b5d-8e6f-7a8b9c0d1e02', 'TRAPPED', 3, 36.7466, 3.4321, 2, 'TRAPPED', 1, 9, 'الثنية', 'الطابق الثاني، الدرج منهار'),
    r('a1b2c3d4-e5f6-4a7b-8c9d-0e1f2a3b4c03', 'WATER', 2, 36.7795, 3.5604, 6, 'NONE', 4, 15, 'زموري', null),
    r('b2c3d4e5-f6a7-4b8c-9d0e-1f2a3b4c5d04', 'FOOD', 2, 36.7349, 3.5157, 5, 'NONE', 0, 22, 'قورصو', 'أطفال صغار', 'ASSIGNED', 6, '21c9e5a7-6b3d-4c8e-9f1a-2b4c6d8e0f22'),
    r('c3d4e5f6-a7b8-4c9d-0e1f-2a3b4c5d6e05', 'SHELTER', 1, 36.7581, 3.4842, 3, 'NONE', 2, 38, 'بومرداس', null),
    r('d4e5f6a7-b8c9-4d0e-1f2a-3b4c5d6e7f06', 'MEDICAL', 2, 36.7492, 3.4436, 2, 'ILL', 1, 62, 'الثنية', 'حمّى عند طفل', 'ASSIGNED', 5, '9b1deb4d-3b7d-4bad-9bdd-2b0d7b3dcb6d'),
    r('e5f6a7b8-c9d0-4e1f-2a3b-4c5d6e7f8a07', 'WATER', 1, 36.7251, 3.5482, 7, 'NONE', 5, 85, 'قورصو', null),
    r('f6a7b8c9-d0e1-4f2a-3b4c-5d6e7f8a9b08', 'FOOD', 1, 36.7702, 3.5011, 4, 'NONE', 2, 180, 'بومرداس', null, 'DELIVERED', 5, '5d17a3c9-8e2f-4b6a-9c1d-0e3f5a7b9c55'),
  ]
  const households: MockHousehold[] = [
    { id: 128, token: '7f3a9c1d-2b4e-4f6a-8c1d-3e5f7a9b0c11', members_count: 5, commune: 'الثنية', duplicate_warnings: 1, deliveries: [
      { category: 'WATER', quantity: 12, association_id: 1, delivered_at: iso(t - 1 * DAY), override: false },
      { category: 'WATER', quantity: 6, association_id: 3, delivered_at: iso(t - 2 * DAY), override: true },
      { category: 'FOOD', quantity: 1, association_id: 1, delivered_at: iso(t - 5 * DAY), override: false },
      { category: 'MEDICAL', quantity: 1, association_id: 4, delivered_at: iso(t - 9 * DAY), override: false },
      { category: 'SHELTER', quantity: 1, association_id: 3, delivered_at: iso(t - 13 * DAY), override: false },
    ] },
    { id: 129, token: '21c9e5a7-6b3d-4c8e-9f1a-2b4c6d8e0f22', members_count: 3, commune: 'بومرداس', duplicate_warnings: 0, deliveries: [
      { category: 'SHELTER', quantity: 2, association_id: 1, delivered_at: iso(t - 6 * DAY), override: false },
    ] },
    { id: 130, token: '9b1deb4d-3b7d-4bad-9bdd-2b0d7b3dcb6d', members_count: 4, commune: 'الثنية', duplicate_warnings: 0, deliveries: [
      { category: 'WATER', quantity: 6, association_id: 2, delivered_at: iso(t - 3 * DAY), override: false },
    ] },
    { id: 131, token: '5d17a3c9-8e2f-4b6a-9c1d-0e3f5a7b9c55', members_count: 4, commune: 'بومرداس', duplicate_warnings: 0, deliveries: [
      { category: 'FOOD', quantity: 2, association_id: 1, delivered_at: iso(t - 3 * 3_600_000), override: false },
    ] },
  ]
  const receipts: Receipt[] = requests.flatMap(q => {
    const out: Receipt[] = [sign(q.message_id, 'RECEIVED', Date.parse(q.received_at))]
    if (q.status !== 'OPEN') out.push(sign(q.message_id, 'ASSIGNED', Date.parse(q.received_at) + 5 * 60_000))
    if (q.status === 'DELIVERED') out.push(sign(q.message_id, 'DELIVERED', Date.parse(q.received_at) + 90 * 60_000))
    return out
  })
  return { users, associations, lots, requests, households, receipts, seq: 1000 }
}

function sign(message_id: string, status: ReceiptStatus, ms: number): Receipt {
  return { message_id, status, signed_at: Math.floor(ms / 1000), sig: btoa(`mock|${message_id}|${status}`) }
}

let db: DB = load()
function load(): DB {
  try {
    const raw = localStorage.getItem(KEY)
    if (raw) return JSON.parse(raw) as DB
  } catch { /* ignore */ }
  return seed()
}
function save() {
  localStorage.setItem(KEY, JSON.stringify(db))
}
export function resetMock() {
  db = seed()
  save()
}

// ---------- helpers ----------
const ok = (body: unknown, status = 200): Res => ({ status, body })
const err = (status: number, detail: unknown): Res => ({ status, body: { detail } })

function km(aLat: number, aLon: number, bLat: number, bLon: number) {
  const R = 6371, r = Math.PI / 180
  const dLat = (bLat - aLat) * r, dLon = (bLon - aLon) * r
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(aLat * r) * Math.cos(bLat * r) * Math.sin(dLon / 2) ** 2
  return Math.round(2 * R * Math.asin(Math.sqrt(h)) * 10) / 10
}
const CAT_ORDER: StockCategory[] = ['MEDICAL', 'WATER', 'FOOD', 'SHELTER']
function flags(l: DB['lots'][number]): InventoryLot {
  const today = isoDate(now())
  const in30 = isoDate(now() + 30 * DAY)
  const is_expired = !!l.expiry_date && l.expiry_date < today
  const is_expiring = !!l.expiry_date && !is_expired && l.expiry_date <= in30
  return { ...l, is_low: l.quantity < 10, is_expiring, is_expired }
}
function sortLots(a: InventoryLot, b: InventoryLot) {
  const c = CAT_ORDER.indexOf(a.category) - CAT_ORDER.indexOf(b.category)
  if (c) return c
  if (a.expiry_date === b.expiry_date) return a.id - b.id
  if (!a.expiry_date) return 1
  if (!b.expiry_date) return -1
  return a.expiry_date < b.expiry_date ? -1 : 1
}
const SKILL_FOR: Record<SosCategory, Skill> = { MEDICAL: 'MEDICAL', TRAPPED: 'GENERAL', WATER: 'LOGISTICS', FOOD: 'LOGISTICS', SHELTER: 'LOGISTICS' }

function toItem(q: MockRequest, withSuggestion: boolean): RequestItem {
  const au = q.assigned_user_id ? db.users.find(u => u.id === q.assigned_user_id) : null
  const aa = q.assigned_association_id ? db.associations.find(a => a.id === q.assigned_association_id) : null
  // eslint-disable-next-line @typescript-eslint/no-unused-vars
  const { assigned_user_id, assigned_association_id, hh_token, commune, ...rest } = q
  const item: RequestItem = {
    ...rest,
    assigned_user: au ? { id: au.id, display_name: au.display_name } : null,
    assigned_association: aa ? { id: aa.id, name: aa.name } : null,
  }
  if (withSuggestion && q.status === 'OPEN' && q.lat !== null && q.lon !== null) {
    const want = SKILL_FOR[q.category]
    const vols = db.users
      .filter(u => u.role === 'VOLUNTEER' && u.verified && u.lat !== null && u.lon !== null)
      .map(u => ({ u, d: km(q.lat!, q.lon!, u.lat!, u.lon!), m: u.skill === want }))
      .sort((a, b) => Number(b.m) - Number(a.m) || a.d - b.d)
    const v = vols[0]
    let stock = null
    if (q.category !== 'TRAPPED') {
      const cands = db.lots.map(flags)
        .filter(l => l.category === q.category && l.quantity > 0 && !l.is_expired)
        .map(l => { const a = db.associations.find(x => x.id === l.association_id)!; return { l, a, d: a.lat !== null ? km(q.lat!, q.lon!, a.lat, a.lon!) : 9999 } })
        .sort((x, y) => x.d - y.d)
      const s = cands[0]
      if (s) stock = { association_id: s.a.id, association_name: s.a.name, item_id: s.l.id, item_name: s.l.item_name, quantity: s.l.quantity, distance_km: s.d }
    }
    item.suggestion = {
      volunteer: v ? { id: v.u.id, display_name: v.u.display_name, skill: v.u.skill!, distance_km: v.d, skill_match: v.m } : null,
      stock,
    }
  }
  return item
}

function userFromToken(token: string | null): MockUser | null {
  if (!token?.startsWith('mock.')) return null
  const id = Number(token.slice(5))
  return db.users.find(u => u.id === id) ?? null
}
function publicUser(u: MockUser) {
  return { id: u.id, email: u.email, role: u.role, display_name: u.display_name, association_id: u.association_id }
}
function adminUser(u: MockUser): AdminUser {
  // eslint-disable-next-line @typescript-eslint/no-unused-vars
  const { password, ...rest } = u
  return rest
}

// ---------- router ----------
export async function mockFetch(method: string, fullPath: string, body: unknown, token: string | null): Promise<Res> {
  await new Promise(r => setTimeout(r, 120))
  const res = route(method, fullPath, (body ?? {}) as Record<string, unknown>, token)
  save()
  return JSON.parse(JSON.stringify(res)) as Res
}

function route(method: string, fullPath: string, b: Record<string, unknown>, token: string | null): Res {
  const [path, qs = ''] = fullPath.split('?')
  const q = new URLSearchParams(qs)
  const seg = path.split('/').filter(Boolean)

  if (method === 'GET' && path === '/health') return ok({ status: 'ok' })
  if (method === 'POST' && path === '/auth/login') {
    const u = db.users.find(x => x.email.toLowerCase() === String(b.email ?? '').toLowerCase().trim())
    // Mock mode skips the password check so every screen can be opened directly. The real backend checks it.
    if (!u) return err(401, 'Invalid email or password')
    return ok({ access_token: `mock.${u.id}`, token_type: 'bearer', user: publicUser(u) })
  }

  const me = userFromToken(token)
  if (!me) return err(401, 'Not authenticated')
  const role = me.role
  const allow = (...roles: Role[]) => roles.includes(role)
  const forbid = () => err(403, 'Not allowed for this role')

  if (method === 'GET' && path === '/auth/me') return ok(publicUser(me))

  // ----- requests -----
  if (seg[0] === 'requests') {
    if (!allow('COORDINATOR', 'ASSOCIATION')) return forbid()
    if (method === 'GET' && seg.length === 1) {
      const statuses = (q.get('status') || 'OPEN,ASSIGNED').split(',') as RequestStatus[]
      const list = db.requests.filter(r => statuses.includes(r.status))
        .sort((a, c) => a.priority - c.priority || a.received_at.localeCompare(c.received_at))
      return ok(list.map(r => toItem(r, role === 'COORDINATOR')))
    }
    const r = db.requests.find(x => x.message_id === seg[1])
    if (!r) return err(404, 'Request not found')
    if (method === 'GET' && seg.length === 2) return ok(toItem(r, role === 'COORDINATOR'))
    if (method === 'PATCH' && seg[2] === 'assign') {
      if (!allow('COORDINATOR')) return forbid()
      if (r.status === 'DELIVERED') return err(400, 'Request already delivered')
      const v = db.users.find(u => u.id === Number(b.assigned_user_id))
      if (!v || v.role !== 'VOLUNTEER' || !v.verified) return err(400, 'User must be a verified volunteer')
      const first = r.status === 'OPEN'
      r.assigned_user_id = v.id
      r.assigned_association_id = (b.assigned_association_id as number | null) ?? v.association_id
      r.status = 'ASSIGNED'
      let receipt = db.receipts.find(x => x.message_id === r.message_id && x.status === 'ASSIGNED')
      if (first || !receipt) { receipt = sign(r.message_id, 'ASSIGNED', now()); db.receipts.push(receipt) }
      return ok({ request: toItem(r, false), receipt })
    }
  }

  if (method === 'GET' && path === '/me/tasks') {
    if (!allow('VOLUNTEER')) return forbid()
    const since = now() - DAY
    const mine = db.requests.filter(r => r.assigned_user_id === me.id && (r.status === 'ASSIGNED' || (r.status === 'DELIVERED' && deliveredAt(r) >= since)))
      .sort((a, c) => a.priority - c.priority || a.received_at.localeCompare(c.received_at))
    return ok(mine.map(r => toItem(r, false)))
  }

  // ----- households -----
  if (method === 'GET' && seg[0] === 'households' && seg[1] === 'qr' && seg[2]) {
    if (!allow('COORDINATOR', 'ASSOCIATION', 'VOLUNTEER')) return forbid()
    const h = db.households.find(x => x.token === decodeURIComponent(seg[2]))
    if (!h) return ok({ known: false })
    if (role === 'COORDINATOR') {
      return ok({
        known: true, household_id: h.id, members_count: h.members_count, commune: h.commune,
        deliveries: [...h.deliveries].sort((a, c) => c.delivered_at.localeCompare(a.delivered_at)).map(d => ({
          category: d.category, quantity: d.quantity, delivered_at: d.delivered_at,
          association_name: db.associations.find(a => a.id === d.association_id)?.name ?? '',
        })),
      })
    }
    const recent = h.deliveries.filter(d => now() - Date.parse(d.delivered_at) < 7 * DAY)
      .sort((a, c) => c.delivered_at.localeCompare(a.delivered_at))
      .map(d => ({ category: d.category, days_ago: Math.floor((now() - Date.parse(d.delivered_at)) / DAY) }))
    return ok({ known: true, members_count: h.members_count, last_7_days: recent })
  }

  // ----- deliveries -----
  if (method === 'POST' && path === '/aid/deliver') {
    if (!allow('ASSOCIATION', 'VOLUNTEER')) return forbid()
    const token = String(b.hh_token ?? '').trim()
    const category = b.category as StockCategory
    const quantity = Number(b.quantity)
    if (!token || !CAT_ORDER.includes(category) || !(quantity > 0)) return err(422, 'Invalid delivery')
    let lot: DB['lots'][number] | undefined
    if (b.inventory_item_id) {
      lot = db.lots.find(l => l.id === Number(b.inventory_item_id))
      const f = lot && flags(lot)
      if (!lot || !f || lot.association_id !== me.association_id || lot.category !== category || f.is_expired || lot.quantity < quantity)
        return err(400, 'Lot not usable for this delivery')
    }
    let req: MockRequest | undefined
    if (b.request_id) {
      req = db.requests.find(r => r.message_id === b.request_id)
      if (!req || req.status !== 'ASSIGNED' || !(req.assigned_user_id === me.id || req.assigned_association_id === me.association_id))
        return err(400, 'Request is not assigned to you')
      if (req.hh_token && req.hh_token !== token) return err(400, 'Household does not match the request')
    }
    let h = db.households.find(x => x.token === token)
    const last = h?.deliveries.filter(d => d.category === category).sort((a, c) => c.delivered_at.localeCompare(a.delivered_at))[0]
    if (h && last && now() - Date.parse(last.delivered_at) < 7 * DAY && !b.confirm_duplicate) {
      h.duplicate_warnings += 1
      return err(409, { code: 'DUPLICATE_AID', category, last_delivered_at: last.delivered_at, days_ago: Math.floor((now() - Date.parse(last.delivered_at)) / DAY) })
    }
    if (!h) {
      h = { id: ++db.seq, token, members_count: req?.people_count ?? 1, commune: req?.commune ?? null, duplicate_warnings: 0, deliveries: [] }
      db.households.push(h)
    }
    if (lot) lot.quantity -= quantity
    h.deliveries.push({ category, quantity, association_id: me.association_id!, delivered_at: iso(now()), override: !!(last && b.confirm_duplicate) })
    let receipt: Receipt | null = null
    if (req) {
      req.status = 'DELIVERED'
      req.hh_token = token
      receipt = sign(req.message_id, 'DELIVERED', now())
      db.receipts.push(receipt)
    }
    return ok({ delivery_id: ++db.seq, remaining_quantity: lot ? lot.quantity : null, receipt }, 201)
  }

  // ----- inventory -----
  if (seg[0] === 'inventory') {
    if (method === 'GET' && seg[1] === 'surplus') {
      if (!allow('COORDINATOR', 'ASSOCIATION')) return forbid()
      return ok(db.lots.map(flags).filter(l => l.is_expiring && l.quantity > 0).sort(sortLots).map(l => {
        const a = db.associations.find(x => x.id === l.association_id)!
        return { ...l, association_name: a.name, wilaya: a.wilaya }
      }))
    }
    if (method === 'GET' && seg.length === 1) {
      if (!allow('COORDINATOR', 'ASSOCIATION', 'VOLUNTEER')) return forbid()
      let list = db.lots.map(flags)
      if (role === 'COORDINATOR') { const a = q.get('association_id'); if (a) list = list.filter(l => l.association_id === Number(a)) }
      else list = list.filter(l => l.association_id === me.association_id)
      const c = q.get('category'); if (c) list = list.filter(l => l.category === c)
      if (q.get('include_empty') !== 'true') list = list.filter(l => l.quantity > 0)
      return ok(list.sort(sortLots))
    }
    if (!allow('ASSOCIATION')) return forbid()
    if (method === 'POST' && seg.length === 1) {
      if (!CAT_ORDER.includes(b.category as StockCategory) || !String(b.item_name ?? '').trim() || !(Number(b.quantity) >= 0)) return err(422, 'Invalid lot')
      const lot = { id: ++db.seq, association_id: me.association_id!, category: b.category as StockCategory, item_name: String(b.item_name).trim(), quantity: Number(b.quantity), expiry_date: (b.expiry_date as string | null) || null }
      db.lots.push(lot)
      return ok(flags(lot), 201)
    }
    const lot = db.lots.find(l => l.id === Number(seg[1]))
    if (!lot) return err(404, 'Lot not found')
    if (lot.association_id !== me.association_id) return forbid()
    if (method === 'PATCH') {
      for (const k of ['category', 'item_name', 'quantity', 'expiry_date'] as const) if (k in b) (lot as Record<string, unknown>)[k] = b[k]
      return ok(flags(lot))
    }
    if (method === 'DELETE') { db.lots = db.lots.filter(l => l !== lot); return ok(null, 204) }
  }

  // ----- users / associations (ADMIN) -----
  if (seg[0] === 'users') {
    if (!allow('ADMIN')) return forbid()
    if (method === 'GET') return ok(db.users.map(adminUser))
    if (method === 'POST') {
      if (String(b.password ?? '').length < 8) return err(422, 'Password must be at least 8 characters')
      if (db.users.some(u => u.email === b.email)) return err(400, 'Email already used')
      const nu = { ...(b as unknown as MockUser), id: ++db.seq }
      db.users.push(nu)
      return ok(adminUser(nu), 201)
    }
    const u = db.users.find(x => x.id === Number(seg[1]))
    if (!u) return err(404, 'User not found')
    if (method === 'PATCH') {
      const { email: _ignored, ...rest } = b
      void _ignored
      if (rest.password !== undefined && String(rest.password).length < 8) return err(422, 'Password must be at least 8 characters')
      if (!rest.password) delete rest.password
      Object.assign(u, rest)
      return ok(adminUser(u))
    }
    if (method === 'DELETE') { db.users = db.users.filter(x => x !== u); return ok(null, 204) }
  }
  if (seg[0] === 'associations') {
    if (!allow('ADMIN')) return forbid()
    if (method === 'GET') return ok(db.associations)
    if (method === 'POST') { const a = { ...(b as unknown as Association), id: ++db.seq }; db.associations.push(a); return ok(a, 201) }
    const a = db.associations.find(x => x.id === Number(seg[1]))
    if (!a) return err(404, 'Association not found')
    if (method === 'PATCH') { Object.assign(a, b); return ok(a) }
    if (method === 'DELETE') { db.associations = db.associations.filter(x => x !== a); return ok(null, 204) }
  }

  if (method === 'GET' && path === '/stats') {
    if (!allow('ADMIN', 'COORDINATOR')) return forbid()
    const hops = db.requests.map(r => r.hops)
    const warnings = db.households.reduce((s, h) => s + h.duplicate_warnings, 0)
    const overrides = db.households.reduce((s, h) => s + h.deliveries.filter(d => d.override).length, 0)
    return ok({
      open_sos: db.requests.filter(r => r.status === 'OPEN').length,
      assigned_sos: db.requests.filter(r => r.status === 'ASSIGNED').length,
      delivered_sos: db.requests.filter(r => r.status === 'DELIVERED').length,
      avg_hops: hops.length ? Math.round((hops.reduce((s, x) => s + x, 0) / hops.length) * 10) / 10 : 0,
      families_served: db.households.filter(h => h.deliveries.length > 0).length,
      duplicates_blocked: warnings - overrides,
      expiring_items: db.lots.map(flags).filter(l => l.is_expiring && l.quantity > 0).length,
    })
  }

  return err(404, 'Not found')
}

function deliveredAt(r: MockRequest) {
  const rc = db.receipts.find(x => x.message_id === r.message_id && x.status === 'DELIVERED')
  return rc ? rc.signed_at * 1000 : 0
}
