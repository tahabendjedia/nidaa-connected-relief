# Decision Log

Newest first. Before re-deciding anything, check here. To change a decision, add a new entry; don't edit old ones.

## Dec 11, 2026

| # | Decision | Why |
| --- | --- | --- |
| D-14 | **Duplicate warnings are counted** in `households.duplicate_warnings`. Overridden deliveries set `aid_deliveries.duplicate_override = true`. Stat: `duplicates_blocked = sum(duplicate_warnings) - count(duplicate_override)`. | Gives the "duplicates blocked" statistic without an eighth table. |
| D-13 | **`users.display_name` column added** (fake names in seed). | The board and assignment window need a name to show. The spec's users table had none. |
| D-12 | **`requests.fix_age_s` column added.** `created_at` is derived as `expiry - 172800`. | Shows "location x minutes old" and a real request time without changing the sealed body. |
| D-11 | **Every VOLUNTEER and ASSOCIATION user belongs to one association.** ADMIN and COORDINATOR have none. | Deliveries take stock from the volunteer's association, and duplicate checks need an association. |
| D-10 | **Stock is kept simple:** a fixed low-stock threshold (quantity < 10), the surplus list is view-only (transfers happen off the platform), no movement log, no reservation on assignment. | Hackathon MVP. Plan B11 lists only these. |
| D-09 | **Deliveries use FEFO (first expired, first out).** The delivery form pre-selects the lot of that category with the earliest expiry; the volunteer may pick another; the server takes the quantity from the chosen lot. | Spends stock before it spoils, while the volunteer keeps control. |
| D-08 | **Stock categories are `MEDICAL`, `WATER`, `FOOD`, `SHELTER`.** `TRAPPED` exists only as an SOS category. | One list for matching, stock and the 7-day duplicate rule. |
| D-07 | **One `inventory_items` row per lot** (item + expiry date). The same item with two expiry dates is two rows. | Exact expiry flags; no catalog table. |
| D-06 | **The demo server runs on a laptop.** Phones reach it by joining its Wi-Fi/hotspot, and `GET /health` succeeding means online. | No third-party cloud; works in the venue. |
| D-05 | **PostGIS** (`postgis/postgis:16-3.4` image + `geoalchemy2`) is used for nearest-volunteer and nearest-stock matching. | The team chose it over plain Haversine. The image has no native ARM build, so on Apple Silicon it runs under emulation (slower, but it works). |
| D-04 | **The platform signs a `RECEIVED` receipt** as soon as `/mesh/sync` first stores an SOS. Any valid receipt, `RECEIVED` included, makes relays delete the SOS. | The sender learns quickly that the SOS arrived, and mesh storage frees up sooner. |
| D-03 | **Envelope and receipt use the spec's long field names** (`message_id`, `priority`, `expiry`, `sealed_body`, `status`, `signed_at`, `sig`). `backend/app/crypto.py` was changed from its compact keys to match. The header check covers `message_id`, `priority` and `expiry`. | The spec is the contract. |
| D-02 | **The 450-byte target is not met.** Measured with long names: about 530 B with no note, 571 B for the spec example. The note is capped at 60 characters. | Honest numbers. This matters only for LoRa (Later) and SMS (Should). If SMS (X9) is built, revisit with a compact SMS-only encoding. |
| D-01 | **The web folder is `dashboard/`**, not `web/` as in the plan. | It already exists in the repo. |

## Defaults, until the owner changes them

These were not discussed. They are the simplest choices; the owner may change them and record the change here.

- **Dashboard:** React + Vite + TypeScript, react-router, react-leaflet with OSM tiles, one `ar.json` translation file, token kept in `sessionStorage`.
- **Backend:** settings through `pydantic-settings`. JSON (not form) login body. JWT valid 12 h.
- **Mobile:** state management is the mobile developer's choice; keep it simple.
