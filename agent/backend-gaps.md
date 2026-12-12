# Backend gaps found by the dashboard

Status on Dec 11, evening. Every gap the dashboard found is now closed on branch `feat/mobile-ui`. All flags in [dashboard/src/api/capabilities.ts](../dashboard/src/api/capabilities.ts) are on. Checked with the backend's tests (3/3) and a browser run of the dashboard against a seeded backend.

## Closed

| Gap | Fix |
| --- | --- |
| Nobody could sign in | `python -m app.seed` creates 2 fake associations and 7 test accounts (password `Nidaa-Demo-2026`). `--demo` adds sample lots, households and SOS. See [backend.md](backend.md#seed-data-all-fake). |
| `/mesh/sync` rejected every SOS | `backend/app/crypto.py` restored to the short field names the rest of the backend and the phone use (D-20). |
| Delivery recorded when stock ran short | 409 `{code: INSUFFICIENT_STOCK, available}`. |
| Delivery didn't check the linked SOS | 422 `HOUSEHOLD_MISMATCH` if the family differs; 403 if the SOS is assigned to another volunteer or association. |
| Volunteer couldn't pick the lot | `/aid/deliver` takes optional `inventory_item_id` (FEFO when absent). VOLUNTEER can read its own association's lots. |
| No "no stock used" delivery | `use_stock: false`. |
| Stock needed an expiry date | `expiry_date` nullable (migration `a1c2e3f4b5d6`). |
| No `GET /requests/{id}` | Added; requests also carry `created_at`. |
| Users and associations couldn't be edited | PATCH/DELETE exist on `main`; the dashboard now uses them. |
| Lot name and category locked | `PATCH /inventory/{id}` accepts them. |
| Volunteer "share the app" QR led nowhere | `GET /app/nidaa.apk` serves `backend/static/nidaa.apk` (or `NIDAA_APK_PATH`). Copy the release APK there before the demo. |

## Still open

- **Migration not run on Postgres/PostGIS.** Tested on SQLite only (Docker isn't on the test PC). Run `alembic upgrade head` once on the real stack.
- **Platform keys must match.** The public keys in `mobile/lib/config/keys.dart` must match the private keys in `backend/.env`, or every SOS is rejected.
- **`/stats` has no assigned/delivered counts.** The dashboard counts them from `/requests`. Fine for the demo.
- **Category strings on requests are free text.** Keep to `MED/WAT/FOD/SHL`.
