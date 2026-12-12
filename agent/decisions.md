# Decision Log

Newest first. Before re-deciding anything, check here. To change a decision, add a new entry; don't edit old ones.

## Dec 11, 2026

| # | Decision | Why |
| --- | --- | --- |
| D-20 | **Envelope, sealed body and receipt use the short field names** (`v,id,k,p,exp,h,b`; body `id,p,exp,cat,sev,lat,lon,acc,age,n,cnd,nt,hh`; receipt `k,id,st,ts,sig`). Replaces D-03. `backend/app/crypto.py` is restored to the backend developer's compact version, and `docs/contracts.md` §2–5 and `/mesh/sync` now describe what the backend and the phone mesh code actually do. | The backend schema and the phone mesh code were both built on short names; merging PR #9 had swapped in a long-name `crypto.py`, so every upload was rejected and ingest could crash. Short names are also smaller (helps SMS later). |
| D-21 | **Phone-to-phone uses Android's own Wi-Fi Direct (`flutter_p2p_connection`) with a native Bluetooth fallback. No Google Nearby Connections or other vendor SDK.** The family app's logic is Taha's mesh code (`mobile/lib/crypto`, `data`, `mesh`) behind the new UI's `SosService`. | No third-party services. The mesh code already covers sealing, the queue, the exchange, upload and receipts. |
| D-19 | **The volunteer "share the app" screen points to `GET /app/nidaa.apk`.** This route is **not in the contract**. Until the backend agrees to serve the release APK there, the QR code leads nowhere and only the phone's own share sheet works. | Lets a volunteer give the family app to families who don't have it. Needs backend agreement before it is added to the contract. |
| D-18 | **Contract gaps the dashboard works around without changing the contract:** (1) the coordinator can't list volunteers or associations (ADMIN-only routes), so the assignment window offers the suggested volunteer plus volunteers already assigned elsewhere; (2) `/inventory` lots carry no association name, so the coordinator's stock page takes names from `/inventory/surplus` and shows `#id` otherwise; (3) there is no household list route, so the household history page is a lookup by QR token (paste or scan). | Keeps the contract frozen. If the backend adds names to these responses, the dashboard shows them with a small change. |
| D-17 | **Dashboard mock mode** (`npm run dev:mock`, `VITE_USE_MOCK=1`): an in-browser fake backend that follows contract §6 and the role matrix, with fake seed data. | The dashboard can be built and demoed before the backend is ready, and it serves as a fallback for the video. |
| D-16 | **Dashboard UI stack:** Tailwind v4 + shadcn-style components written in the repo (Radix only for the sheet and dialogs), lucide icons, sonner toasts, `@yudiel/react-qr-scanner` for the camera, `qrcode.react` for the share QR. Tokens match the Figma kit. | Matches the approved Figma screens, which use the shadcn kit. No component library to install or theme. |
| D-15 | **Volunteers use the same web app on their phone** (`/v/...`, one column, actions at the bottom). The family app stays Flutter. | One codebase for every staff role. The phone layout follows the approved Figma screens VO-01 to VO-08. |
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
