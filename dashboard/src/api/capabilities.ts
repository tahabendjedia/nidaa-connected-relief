/**
 * What the server behind the dashboard can do. Since Dec 11 the backend supports every feature the mock has
 * (see agent/backend-gaps.md, all closed), so every flag is on. Kept so a feature can be switched off quickly
 * if a server without it is used for the demo.
 */
export const CAN = {
  /** Delivery form lets the person pick the lot (earliest expiry pre-selected). */
  pickLot: true,
  /** "Delivered without using stock", for example a rescue. */
  deliverWithoutStock: true,
  /** Lots without an expiry date, e.g. blankets. */
  lotWithoutExpiry: true,
  /** Change a lot's name or category after creation. */
  editLotDetails: true,
  /** PATCH / DELETE /users. */
  editUsers: true,
  /** PATCH / DELETE /associations. */
  editAssociations: true,
}
