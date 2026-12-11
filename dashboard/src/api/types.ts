// Types mirror docs/contracts.md §1 and §6 exactly. Change them only with the contract.

export type Role = 'ADMIN' | 'COORDINATOR' | 'ASSOCIATION' | 'VOLUNTEER'
export type SosCategory = 'MEDICAL' | 'WATER' | 'FOOD' | 'SHELTER' | 'TRAPPED'
export type StockCategory = 'MEDICAL' | 'WATER' | 'FOOD' | 'SHELTER'
export type Priority = 1 | 2 | 3
export type Severity = 1 | 2 | 3
export type Condition = 'NONE' | 'INJURED' | 'ILL' | 'TRAPPED'
export type RequestStatus = 'OPEN' | 'ASSIGNED' | 'DELIVERED'
export type ReceiptStatus = 'RECEIVED' | 'ASSIGNED' | 'DELIVERED'
export type Skill = 'MEDICAL' | 'LOGISTICS' | 'GENERAL'

export const STOCK_CATEGORIES: StockCategory[] = ['MEDICAL', 'WATER', 'FOOD', 'SHELTER']
export const SKILLS: Skill[] = ['MEDICAL', 'LOGISTICS', 'GENERAL']
export const ROLES: Role[] = ['ADMIN', 'COORDINATOR', 'ASSOCIATION', 'VOLUNTEER']

export interface User {
  id: number
  email: string
  role: Role
  display_name: string
  association_id: number | null
}

export interface LoginResponse {
  access_token: string
  token_type: 'bearer'
  user: User
}

export interface Receipt {
  message_id: string
  status: ReceiptStatus
  signed_at: number
  sig: string
}

export interface Suggestion {
  volunteer: {
    id: number
    display_name: string
    skill: Skill
    distance_km: number
    skill_match: boolean
  } | null
  stock: {
    association_id: number
    association_name: string
    item_id: number
    item_name: string
    quantity: number
    distance_km: number
  } | null
}

export interface RequestItem {
  message_id: string
  category: SosCategory
  priority: Priority
  severity: Severity
  lat: number | null
  lon: number | null
  accuracy: number | null
  fix_age_s: number | null
  people_count: number
  condition: Condition
  note: string | null
  hops: number
  status: RequestStatus
  created_at: string
  received_at: string
  // The contract shows these as null when unassigned; the backend may send an id or an object.
  assigned_user: AssignedRef | null
  assigned_association: AssignedRef | null
  suggestion?: Suggestion | null
}

export type AssignedRef = number | { id: number; display_name?: string; name?: string }

export interface AssignResponse {
  request: RequestItem
  receipt: Receipt
}

export interface HouseholdCoordinator {
  known: true
  household_id: number
  members_count: number
  commune: string | null
  deliveries: { category: StockCategory; quantity: number; association_name: string; delivered_at: string }[]
}

export interface HouseholdLimited {
  known: true
  members_count: number
  last_7_days: { category: StockCategory; days_ago: number }[]
}

export type HouseholdLookup = { known: false } | HouseholdCoordinator | HouseholdLimited

export interface DeliverBody {
  hh_token: string
  category: StockCategory
  inventory_item_id?: number | null
  quantity: number
  request_id?: string | null
  confirm_duplicate: boolean
}

export interface DeliverResponse {
  delivery_id: number
  remaining_quantity: number | null
  receipt: Receipt | null
}

export interface DuplicateDetail {
  code: 'DUPLICATE_AID'
  category: StockCategory
  last_delivered_at: string
  days_ago: number
}

export interface InventoryLot {
  id: number
  association_id: number
  /** Sent by the backend on main, not in the contract. */
  association_name?: string
  category: StockCategory
  item_name: string
  quantity: number
  expiry_date: string | null
  is_low: boolean
  is_expiring: boolean
  is_expired: boolean
}

export interface SurplusLot extends InventoryLot {
  association_name: string
  wilaya: string
}

export interface LotBody {
  category: StockCategory
  item_name: string
  quantity: number
  expiry_date: string | null
}

export interface AdminUser {
  id: number
  email: string
  role: Role
  display_name: string
  skill: Skill | null
  association_id: number | null
  lat: number | null
  lon: number | null
  verified: boolean
}

export interface UserBody {
  email?: string
  password?: string
  role: Role
  display_name: string
  skill: Skill | null
  association_id: number | null
  lat: number | null
  lon: number | null
  verified: boolean
}

export interface Association {
  id: number
  name: string
  wilaya: string
  lat: number | null
  lon: number | null
  verified: boolean
}

export type AssociationBody = Omit<Association, 'id'>

export interface Stats {
  open_sos: number
  assigned_sos: number
  delivered_sos: number
  avg_hops: number
  families_served: number
  duplicates_blocked: number
  expiring_items: number
}
