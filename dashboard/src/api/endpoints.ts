import { api, USE_MOCK } from './client'
import { backendEndpoints } from './backend'
import type {
  AdminUser, AssignResponse, Association, AssociationBody, DeliverBody, DeliverResponse, HouseholdLookup,
  InventoryLot, LoginResponse, LotBody, RequestItem, RequestStatus, StockCategory, Stats, SurplusLot, User, UserBody,
} from './types'

/** The routes exactly as written in docs/contracts.md. Mock mode answers these. */
export const contractEndpoints = {
  login: (email: string, password: string) => api.post<LoginResponse>('/auth/login', { email, password }),
  me: () => api.get<User>('/auth/me'),

  requests: (statuses: RequestStatus[] = ['OPEN', 'ASSIGNED']) =>
    api.get<RequestItem[]>(`/requests?status=${statuses.join(',')}`),
  request: (id: string) => api.get<RequestItem>(`/requests/${encodeURIComponent(id)}`),
  assign: (id: string, assigned_user_id: number, assigned_association_id: number | null) =>
    api.patch<AssignResponse>(`/requests/${encodeURIComponent(id)}/assign`, { assigned_user_id, assigned_association_id }),

  myTasks: () => api.get<RequestItem[]>('/me/tasks'),

  household: (hhToken: string) => api.get<HouseholdLookup>(`/households/qr/${encodeURIComponent(hhToken)}`),
  deliver: (body: DeliverBody) => api.post<DeliverResponse>('/aid/deliver', body),

  inventory: (params: { category?: StockCategory; association_id?: number; include_empty?: boolean; own?: boolean } = {}) => {
    const q = new URLSearchParams()
    if (params.category) q.set('category', params.category)
    if (params.association_id) q.set('association_id', String(params.association_id))
    if (params.include_empty) q.set('include_empty', 'true')
    const s = q.toString()
    return api.get<InventoryLot[]>('/inventory' + (s ? `?${s}` : ''))
  },
  createLot: (body: LotBody) => api.post<InventoryLot>('/inventory', body),
  updateLot: (id: number, body: Partial<LotBody>) => api.patch<InventoryLot>(`/inventory/${id}`, body),
  deleteLot: (id: number) => api.del<null>(`/inventory/${id}`),
  surplus: () => api.get<SurplusLot[]>('/inventory/surplus'),

  users: () => api.get<AdminUser[]>('/users'),
  createUser: (body: UserBody) => api.post<AdminUser>('/users', body),
  updateUser: (id: number, body: Partial<UserBody>) => api.patch<AdminUser>(`/users/${id}`, body),
  deleteUser: (id: number) => api.del<null>(`/users/${id}`),

  associations: () => api.get<Association[]>('/associations'),
  createAssociation: (body: AssociationBody) => api.post<Association>('/associations', body),
  updateAssociation: (id: number, body: Partial<AssociationBody>) => api.patch<Association>(`/associations/${id}`, body),
  deleteAssociation: (id: number) => api.del<null>(`/associations/${id}`),

  stats: () => api.get<Stats>('/stats'),
}

/** Mock mode: the contract. Real build: the backend on `main`, through the adapter in ./backend.ts. */
export const endpoints: typeof contractEndpoints = USE_MOCK ? contractEndpoints : backendEndpoints
