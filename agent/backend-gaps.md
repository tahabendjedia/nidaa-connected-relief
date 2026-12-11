# Backend gaps found by the dashboard

For the backend developer. Checked against `origin/main` on Dec 11. The dashboard now calls the backend as it is on `main` (`/api/v1`, short categories, `full_name`, and so on), so nothing below asks you to rename fields. This list is only what's missing or broken.

The dashboard hides each missing feature behind a flag in [dashboard/src/api/capabilities.ts](../dashboard/src/api/capabilities.ts). When you ship one, tell the web developer and the flag gets switched on.

## 1. Blocking the demo

These stop the dashboard from working at all.

| # | Gap | What we need |
| --- | --- | --- |
| 1 | **Nobody can sign in.** No seed script, and `POST /users` needs an ADMIN, so the first admin can't be created. | A seed script (`python -m app.seed` or similar) that creates the fake associations and test accounts in [backend.md](backend.md#seed-data-all-fake), all with password `Nidaa-Demo-2026`, plus a few SOS and stock lots. |
| 2 | **Delivery is recorded even when stock runs short.** Lots never go negative, but the missing quantity is silently ignored, so the delivery says 10 while only 4 left stock. | Reject with 409 (or 422) when the association's lots of that category hold less than `quantity`. |
| 3 | **Delivery doesn't check the linked SOS.** With `request_id` set, any household and any volunteer can close any SOS. | When `request_id` is given: the SOS's household must match the scanned `hh_token`, and a VOLUNTEER must be the assigned volunteer (an ASSOCIATION user must be from the assigned association). |

## 2. Missing routes

The dashboard works around these for now.

| Route | Who | Workaround today |
| --- | --- | --- |
| `GET /requests/{id}` | ADMIN, COORDINATOR, ASSOCIATION | Dashboard loads the whole list and picks the one. Fine for the demo. |
| `PATCH /users/{id}` | ADMIN | **Hidden.** Admin can't edit a user or verify a volunteer after creating them, so set `verified` at creation or in the seed. |
| `DELETE /users/{id}` | ADMIN | Hidden. |
| `PATCH /associations/{id}`, `DELETE /associations/{id}` | ADMIN | Hidden. |
| `PATCH /inventory/{id}` accepting `category` and `item_name` | ASSOCIATION | Only quantity and expiry can be edited; name and category are locked in the form. |
| `GET /app/nidaa.apk` (public) | anyone | The volunteer "share the app" QR code leads nowhere. Only the phone's share menu works. Not in the contract (decision D-19). |
| Receipts routes | mobile | Module exists, no endpoints. Not a dashboard issue; listed so it isn't forgotten. |

## 3. Behaviour the dashboard had to drop

Each is hidden with a flag. Nice to have, not blocking.

| Feature | Why it's off | To turn it back on |
| --- | --- | --- |
| Volunteer picks the lot at delivery (FEFO pre-selected) | `/aid/deliver` has no `inventory_item_id`, and VOLUNTEER gets 403 on `GET /inventory`. | Accept an optional `inventory_item_id`, and let VOLUNTEER read their own association's lots. |
| Delivery with no stock used (for example a rescue) | `quantity` must be ≥ 1 and stock is always taken. | Allow `inventory_item_id: null` meaning "record the delivery, take no stock". |
| Stock without an expiry date (tents, blankets) | `expiry_date` is required on `POST /inventory`. | Make it nullable. |
| Coordinator sees "known" family vs new family | `/households/qr/{t}` returns 404 for an unknown code. | Works as is: the dashboard reads 404 as "new family". No change needed. |

## 4. Small things worth knowing

- **Requests have no creation time.** The dashboard shows `received_at` as the SOS time. If you add `created_at` (from the envelope), the dashboard will use it.
- **`/stats` has no assigned/delivered counts.** The dashboard counts them from `/requests`. Fine for the demo.
- **Category strings on requests are free text.** The dashboard maps `MED/WAT/FOD/SHL` and the long names; anything else shows as medical. Keep to those values.
- **`docs/contracts.md` and `agent/` are not on `main`.** They're on the unmerged branch `docs/contracts-and-agent-briefing`. The backend was built without them, so the contract is out of date; it will be updated to match the backend rather than the other way round.
