import { USE_MOCK } from './client'

/**
 * What the server behind the dashboard can do. The mock follows docs/contracts.md in full; the backend on `main`
 * (Dec 11) does not have these yet, so the matching controls are hidden instead of failing.
 * Flip a flag to true once the backend supports it (see agent/backend-gaps.md).
 */
export const CAN = {
  /** Delivery form lets the person pick the lot (backend: always takes the earliest-expiring lots itself). */
  pickLot: USE_MOCK,
  /** "Delivered without using stock" (backend: always deducts stock). */
  deliverWithoutStock: USE_MOCK,
  /** Lots without an expiry date, e.g. blankets (backend: expiry_date required). */
  lotWithoutExpiry: USE_MOCK,
  /** Change a lot's name or category after creation (backend: PATCH /inventory/{id} supports category & item_name). */
  editLotDetails: true,
  /** PATCH / DELETE /users (backend: enabled). */
  editUsers: true,
  /** PATCH / DELETE /associations (backend: enabled). */
  editAssociations: true,
}
