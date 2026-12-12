// Adapter for the backend (FastAPI, /api/v1, Dec 11). The pages keep the contract shapes from ./types;
// this file translates requests and responses. Every difference is listed in agent/backend-gaps.md.
import { api, ApiError, tokenStore } from './client'
import type {
  AdminUser, AssignResponse, AssignedRef, Association, AssociationBody, Condition, DeliverBody, DeliverResponse,
  DuplicateDetail, HouseholdLookup, InventoryLot, LoginResponse, LotBody, Priority, Receipt, RequestItem, RequestStatus,
  Role, Severity, Skill, SosCategory, Stats, StockCategory, SurplusLot, User, UserBody,
} from './types'

// ---------- raw backend shapes ----------
interface BUser { id: number; email: string; full_name: string; role: string; skill: string; association_id: number | null; lat: number | null; lon: number | null; verified: boolean }
interface BReceipt { k?: string; id: string; st: string; ts: number; sig: string }
interface BRequest {
  message_id: string; household_id: number | null; kind: string; category: string; priority: number; severity: number
  lat: number | null; lon: number | null; accuracy: number | null; fix_age_s: number | null; people_count: number
  condition: string | null; note: string | null; hops: number; status: string
  assigned_user_id: number | null; assigned_association_id: number | null; created_at?: string | null; received_at: string
  suggested_volunteers?: { id: number; full_name: string; skill: string; association_id: number | null; skill_match: boolean; distance_km: number }[]
  suggested_stock?: { association_id: number; association_name: string; item_name: string; quantity: number; distance_km: number }[]
}
interface BLot { id: number; association_id: number; association_name: string; category: string; item_name: string; quantity: number; expiry_date: string | null; is_low_stock: boolean; is_expiring_soon: boolean; is_own: boolean }
interface BAssociation { id: number; name: string; wilaya: string; lat: number | null; lon: number | null; verified: boolean }

// ---------- value mapping ----------
const CAT_IN: Record<string, SosCategory> = {
  MED: 'MEDICAL', MEDICAL: 'MEDICAL', WAT: 'WATER', WATER: 'WATER', FOD: 'FOOD', FOOD: 'FOOD',
  SHL: 'SHELTER', SHELTER: 'SHELTER', TRP: 'TRAPPED', TRAPPED: 'TRAPPED',
}
const CAT_OUT: Record<StockCategory, string> = { MEDICAL: 'MED', WATER: 'WAT', FOOD: 'FOD', SHELTER: 'SHL' }
const sosCat = (c: string): SosCategory => CAT_IN[c?.toUpperCase()] ?? 'MEDICAL'
const stockCat = (c: string): StockCategory => { const v = sosCat(c); return v === 'TRAPPED' ? 'MEDICAL' : v }
const condition = (c: string | null): Condition => (c === 'INJURED' || c === 'ILL' || c === 'TRAPPED' ? c : 'NONE')
const clamp3 = (n: number, d: 1 | 2 | 3) => (n === 1 || n === 2 || n === 3 ? n : d)
const status = (s: string): RequestStatus => (s === 'ASSIGNED' || s === 'DELIVERED' ? s : 'OPEN')
const role = (r: string): Role => (['ADMIN', 'COORDINATOR', 'ASSOCIATION', 'VOLUNTEER'].includes(r) ? (r as Role) : 'VOLUNTEER')
const skill = (s: string): Skill => (s === 'MEDICAL' || s === 'LOGISTICS' ? s : 'GENERAL')
const DAY = 86_400_000
const todayIso = () => new Date().toISOString().slice(0, 10)

const user = (u: BUser): User => ({ id: u.id, email: u.email, role: role(u.role), display_name: u.full_name, association_id: u.association_id })
const adminUser = (u: BUser): AdminUser => ({
  ...user(u), skill: role(u.role) === 'VOLUNTEER' ? skill(u.skill) : null, lat: u.lat, lon: u.lon, verified: u.verified,
})
const receipt = (r: BReceipt | null | undefined): Receipt | null =>
  r ? { message_id: r.id, status: r.st as Receipt['status'], signed_at: r.ts, sig: r.sig } : null

function request(r: BRequest): RequestItem {
  const v = r.suggested_volunteers?.[0]
  const s = r.suggested_stock?.[0]
  return {
    message_id: r.message_id,
    category: sosCat(r.category),
    priority: clamp3(r.priority, 3) as Priority,
    severity: clamp3(r.severity, 2) as Severity,
    lat: r.lat, lon: r.lon, accuracy: r.accuracy, fix_age_s: r.fix_age_s,
    people_count: r.people_count, condition: condition(r.condition), note: r.note || null, hops: r.hops,
    status: status(r.status),
    created_at: r.created_at ?? r.received_at,
    received_at: r.received_at,
    assigned_user: (r.assigned_user_id ?? null) as AssignedRef | null,
    assigned_association: (r.assigned_association_id ?? null) as AssignedRef | null,
    suggestion: r.suggested_volunteers || r.suggested_stock ? {
      volunteer: v ? { id: v.id, display_name: v.full_name, skill: skill(v.skill), distance_km: v.distance_km, skill_match: v.skill_match } : null,
      stock: s ? { association_id: s.association_id, association_name: s.association_name, item_id: 0, item_name: s.item_name, quantity: s.quantity, distance_km: s.distance_km } : null,
    } : null,
  }
}

function lot(l: BLot): InventoryLot {
  const expired = l.expiry_date !== null && l.expiry_date < todayIso()
  return {
    id: l.id, association_id: l.association_id, association_name: l.association_name, category: stockCat(l.category),
    item_name: l.item_name, quantity: l.quantity, expiry_date: l.expiry_date,
    is_low: l.is_low_stock, is_expiring: l.is_expiring_soon && !expired, is_expired: expired,
  }
}

const association = (a: BAssociation): Association => ({ id: a.id, name: a.name, wilaya: a.wilaya, lat: a.lat, lon: a.lon, verified: a.verified })
const sortByCatThenExpiry = (a: InventoryLot, b: InventoryLot) =>
  a.category.localeCompare(b.category) || (a.expiry_date ?? '9999').localeCompare(b.expiry_date ?? '9999')

// Requests carry only assigned_user_id / assigned_association_id. Names come from /users (ADMIN, COORDINATOR)
// and /associations (any role), cached for a minute because the board refreshes every 5 s.
// Only ADMIN and COORDINATOR may read /users; the role is in the JWT payload.
function canListUsers(): boolean {
  try {
    const role = JSON.parse(atob((tokenStore.get() ?? '').split('.')[1].replace(/-/g, '+').replace(/_/g, '/'))).role
    return role === 'ADMIN' || role === 'COORDINATOR'
  } catch { return false }
}
let names: { at: number; users: Map<number, string>; assocs: Map<number, string> } | null = null
async function nameMaps() {
  if (names && Date.now() - names.at < 60_000) return names
  const [us, as] = await Promise.all([
    canListUsers() ? api.get<BUser[]>('/users').catch(() => [] as BUser[]) : Promise.resolve([] as BUser[]),
    api.get<BAssociation[]>('/associations').catch(() => [] as BAssociation[]),
  ])
  names = { at: Date.now(), users: new Map(us.map(u => [u.id, u.full_name])), assocs: new Map(as.map(a => [a.id, a.name])) }
  return names
}
async function withNames(list: RequestItem[]): Promise<RequestItem[]> {
  if (!list.some(r => r.assigned_user !== null || r.assigned_association !== null)) return list
  const n = await nameMaps()
  return list.map(r => {
    const uid = typeof r.assigned_user === 'number' ? r.assigned_user : null
    const aid = typeof r.assigned_association === 'number' ? r.assigned_association : null
    return {
      ...r,
      assigned_user: uid !== null && n.users.has(uid) ? { id: uid, display_name: n.users.get(uid) } : r.assigned_user,
      assigned_association: aid !== null && n.assocs.has(aid) ? { id: aid, name: n.assocs.get(aid) } : r.assigned_association,
    }
  })
}

// ---------- endpoints (same signatures as the contract endpoints) ----------
async function inventoryRaw() { return (await api.get<BLot[]>('/inventory')) }

export const backendEndpoints = {
  login: async (email: string, password: string): Promise<LoginResponse> => {
    const r = await api.post<{ access_token: string; token_type: 'bearer'; user: BUser }>('/auth/login', { email, password })
    return { access_token: r.access_token, token_type: 'bearer', user: user(r.user) }
  },
  me: async (): Promise<User> => user(await api.get<BUser>('/auth/me')),

  requests: async (statuses: RequestStatus[] = ['OPEN', 'ASSIGNED']): Promise<RequestItem[]> =>
    withNames((await api.get<BRequest[]>('/requests')).map(request).filter(r => statuses.includes(r.status))),
  request: async (id: string): Promise<RequestItem> =>
    (await withNames([request(await api.get<BRequest>(`/requests/${encodeURIComponent(id)}`))]))[0],
  assign: async (id: string, assigned_user_id: number, assigned_association_id: number | null): Promise<AssignResponse> => {
    const r = await api.patch<{ request: BRequest; receipt: BReceipt }>(`/requests/${encodeURIComponent(id)}/assign`, { assigned_user_id, assigned_association_id })
    names = null // a new assignee may not be cached yet
    return { request: (await withNames([request(r.request)]))[0], receipt: receipt(r.receipt)! }
  },

  myTasks: async (): Promise<RequestItem[]> => (await api.get<BRequest[]>('/requests/mine')).map(request),

  household: async (hhToken: string): Promise<HouseholdLookup> => {
    let qr: { household_id: number; members_count: number; recent_7d_aid: { category: string; delivered_at: string }[] }
    try {
      qr = await api.get(`/households/qr/${encodeURIComponent(hhToken)}`)
    } catch (e) {
      if (e instanceof ApiError && e.status === 404) return { known: false }
      throw e
    }
    // Coordinator and admin get the full history from a second route; other roles get 403 or a summary.
    try {
      const h = await api.get<{ deliveries?: { category: string; quantity: number; association_id: number; delivered_at: string }[] }>(`/households/${qr.household_id}/history`)
      if (h.deliveries) {
        const names = new Map((await api.get<BAssociation[]>('/associations').catch(() => [])).map(a => [a.id, a.name]))
        return {
          known: true, household_id: qr.household_id, members_count: qr.members_count, commune: null,
          deliveries: h.deliveries.map(d => ({ category: stockCat(d.category), quantity: d.quantity, association_name: names.get(d.association_id) ?? `#${d.association_id}`, delivered_at: d.delivered_at })),
        }
      }
    } catch { /* not allowed for this role: fall through to the 7-day summary */ }
    return {
      known: true, members_count: qr.members_count,
      last_7_days: qr.recent_7d_aid.map(d => ({ category: stockCat(d.category), days_ago: Math.max(0, Math.floor((Date.now() - Date.parse(d.delivered_at)) / DAY)) })),
    }
  },

  deliver: async (b: DeliverBody): Promise<DeliverResponse> => {
    try {
      const r = await api.post<{ delivery_id: number; remaining_quantity?: number | null; receipt: BReceipt | null }>('/aid/deliver', {
        hh_token: b.hh_token, category: CAT_OUT[b.category], quantity: b.quantity,
        request_id: b.request_id ?? null, force_override: b.confirm_duplicate,
        // Contract: a lot id takes stock from that lot; null means "no stock used"; absent means FEFO.
        ...(b.inventory_item_id === undefined ? {} : b.inventory_item_id === null ? { use_stock: false } : { inventory_item_id: b.inventory_item_id }),
      })
      return { delivery_id: r.delivery_id, remaining_quantity: r.remaining_quantity ?? null, receipt: receipt(r.receipt) }
    } catch (e) {
      // 409 {code: DUPLICATE_AID_7D, category, hours_ago} → the contract's DUPLICATE_AID shape.
      const d = e instanceof ApiError && e.status === 409 ? (e.detail as { code?: string; category?: string; hours_ago?: number }) : null
      if (d && typeof d === 'object' && d.code?.startsWith('DUPLICATE_AID')) {
        const hours = d.hours_ago ?? 0
        const dup: DuplicateDetail = {
          code: 'DUPLICATE_AID', category: stockCat(d.category ?? CAT_OUT[b.category]),
          last_delivered_at: new Date(Date.now() - hours * 3_600_000).toISOString(), days_ago: Math.floor(hours / 24),
        }
        throw new ApiError(409, dup)
      }
      throw e
    }
  },

  inventory: async (params: { category?: StockCategory; association_id?: number; include_empty?: boolean; own?: boolean } = {}): Promise<InventoryLot[]> => {
    const raw = await inventoryRaw()
    return raw
      // An association also receives other associations' expiring lots (the surplus); its stock page shows its own.
      .filter(l => !params.own || l.is_own)
      .map(lot)
      .filter(l => (!params.category || l.category === params.category) && (!params.association_id || l.association_id === params.association_id))
      .sort(sortByCatThenExpiry)
  },
  createLot: async (b: LotBody): Promise<InventoryLot> => {
    const r = await api.post<{ id: number }>('/inventory', { category: CAT_OUT[b.category], item_name: b.item_name, quantity: b.quantity, expiry_date: b.expiry_date })
    return (await backendEndpoints.inventory()).find(l => l.id === r.id)
      ?? { id: r.id, association_id: 0, category: b.category, item_name: b.item_name, quantity: b.quantity, expiry_date: b.expiry_date, is_low: b.quantity < 10, is_expiring: false, is_expired: false }
  },
  updateLot: async (id: number, b: Partial<LotBody>): Promise<InventoryLot> => {
    await api.patch(`/inventory/${id}`, {
      category: b.category ? CAT_OUT[b.category] : undefined, item_name: b.item_name, quantity: b.quantity,
      // null clears the expiry (no-expiry lot); undefined leaves it unchanged
      ...(b.expiry_date === undefined ? {} : { expiry_date: b.expiry_date }),
    })
    return (await backendEndpoints.inventory()).find(l => l.id === id)!
  },
  deleteLot: (id: number) => api.del<null>(`/inventory/${id}`),
  // No /inventory/surplus yet: lots expiring within 30 days, from /inventory, with the wilaya from /associations.
  surplus: async (): Promise<SurplusLot[]> => {
    const [raw, assocs] = await Promise.all([inventoryRaw(), api.get<BAssociation[]>('/associations').catch(() => [])])
    const wilaya = new Map(assocs.map(a => [a.id, a.wilaya]))
    return raw.map(l => ({ ...lot(l), association_name: l.association_name, wilaya: wilaya.get(l.association_id) ?? '' }))
      .filter(l => l.is_expiring && l.quantity > 0)
      .sort((a, b) => (a.expiry_date ?? '').localeCompare(b.expiry_date ?? ''))
  },

  users: async (): Promise<AdminUser[]> => (await api.get<BUser[]>('/users')).map(adminUser),
  createUser: async (b: UserBody): Promise<AdminUser> => { names = null; return adminUser(await api.post<BUser>('/users', {
    email: b.email, full_name: b.display_name, password: b.password, role: b.role, skill: b.skill ?? 'GENERAL',
    association_id: b.association_id, lat: b.lat, lon: b.lon, verified: b.verified,
  })) },
  updateUser: async (id: number, b: Partial<UserBody>): Promise<AdminUser> => {
    names = null
    const body: Record<string, unknown> = {}
    if (b.email !== undefined) body.email = b.email
    if (b.password) body.password = b.password
    if (b.role !== undefined) body.role = b.role
    if (b.display_name !== undefined) body.full_name = b.display_name
    if (b.skill !== undefined && b.skill !== null) body.skill = b.skill
    if (b.association_id !== undefined) body.association_id = b.association_id
    if (b.lat !== undefined) body.lat = b.lat
    if (b.lon !== undefined) body.lon = b.lon
    if (b.verified !== undefined) body.verified = b.verified
    return adminUser(await api.patch<BUser>(`/users/${id}`, body))
  },
  deleteUser: (id: number): Promise<null> => { names = null; return api.del<null>(`/users/${id}`) },

  associations: async (): Promise<Association[]> => (await api.get<BAssociation[]>('/associations')).map(association),
  createAssociation: async (b: AssociationBody): Promise<Association> => {
    names = null
    return association(await api.post<BAssociation>('/associations', {
      name: b.name, wilaya: b.wilaya, lat: b.lat, lon: b.lon, verified: b.verified,
    }))
  },
  updateAssociation: async (id: number, b: Partial<AssociationBody>): Promise<Association> => {
    names = null
    return association(await api.patch<BAssociation>(`/associations/${id}`, {
      name: b.name, wilaya: b.wilaya, lat: b.lat ?? undefined, lon: b.lon ?? undefined, verified: b.verified,
    }))
  },
  deleteAssociation: (id: number): Promise<null> => { names = null; return api.del<null>(`/associations/${id}`) },

  // /stats has no assigned/delivered counts: count them from /requests (both routes allow ADMIN and COORDINATOR).
  stats: async (): Promise<Stats> => {
    const [s, reqs] = await Promise.all([
      api.get<{ open_sos: number; offline_relayed: number; avg_hops: number; families_served: number; duplicates_blocked: number; expiring_stock: number }>('/stats'),
      api.get<BRequest[]>('/requests').catch(() => [] as BRequest[]),
    ])
    return {
      open_sos: s.open_sos,
      assigned_sos: reqs.filter(r => r.status === 'ASSIGNED').length,
      delivered_sos: reqs.filter(r => r.status === 'DELIVERED').length,
      avg_hops: Math.round(s.avg_hops * 10) / 10,
      families_served: s.families_served,
      duplicates_blocked: s.duplicates_blocked,
      expiring_items: s.expiring_stock,
    }
  },
}
