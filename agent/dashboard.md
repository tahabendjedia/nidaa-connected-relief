# Web Dashboard Plan (React + Vite) — folder `dashboard/`

Contracts: [docs/contracts.md](../docs/contracts.md) · Rules: [domain.md](domain.md)

## Stack (defaults; the web developer may change them and must log the change in decisions.md)

- **Base:** React + Vite + TypeScript, react-router
- **Map:** react-leaflet with OSM tiles (self-hosted `.pmtiles` only if time)
- **QR scanning:** a browser camera QR library, on the phone-friendly volunteer pages
- **Translations:** one `src/i18n/ar.json` file. All text goes through it; no hard-coded strings.
- **Direction:** `<html lang="ar" dir="rtl">`. Use CSS logical properties (`margin-inline-start`, not `margin-left`).
- **API client:** a `fetch` wrapper with base URL `VITE_API_URL` (default `http://localhost:8000`). It adds `Authorization: Bearer`, and on 401 it sends the user to sign-in.
- **Token:** kept in `sessionStorage`. The menu comes from `user.role` (`GET /auth/me`).
- **Not security:** hiding menus is only for usability; the server enforces roles.

## Look

- Follow the designer's Figma frames D1–D5.
- **Priority colours** (until D1 sets them): 1 red, 2 orange, 3 blue. Never use colour alone: also show a number or icon.
- Large touch targets on the volunteer pages; they are used on phones in the field.

## Screens by role

| Role | Menu |
| --- | --- |
| ADMIN | Users · Associations · Statistics |
| COORDINATOR | SOS map and board · Statistics · Stock (read) · Surplus · Household lookup |
| ASSOCIATION | SOS map and board · My stock · Surplus · Record delivery / scan |
| VOLUNTEER | My tasks · Scan QR · Record delivery |

## Steps

**Status (Dec 11):** V1–V7 are built in `dashboard/` and tested end to end in mock mode (`npm run dev:mock`, D-17). They have not yet been run against the real backend. V8 is not started. How to run it: [dashboard/README.md](../dashboard/README.md).

| Step | Build | Needs | Req | Done when |
| --- | --- | --- | --- | --- |
| V1 | Shell: routing, RTL, `ar.json`, API client, sign-in page, menu per role | B3, D1 | W1 | Each test account signs in and sees only its own menu |
| V2 | SOS map (pins coloured by priority) + board sorted by priority then time, showing hop count; refreshes every 5 s | B6, D2 | W2 | Seeded SOS appear on both map and board |
| V3 | SOS detail with the suggested volunteer and stock (distance, "skill match" badge) + assignment window (choose volunteer, default = suggestion) | B6, B7, D2 | W3, W4 | Assigning changes the status on the board |
| V4 | Volunteer pages, phone-first: my tasks → scan QR (camera) → delivery form → red duplicate warning with "confirm anyway" | B8, B9, B10, D4 | W5–W8 | A second delivery to the same household shows the warning |
| V5 | Household aid history: full for a coordinator, "category · N days ago" for association and volunteer | B9 | W9 | Coordinator and association see different detail |
| V6 | Stock: list with expired / expiring / low badges, add / edit / remove, surplus across associations | B11, D5 | W10, W11 | Expiring items are flagged |
| V7 | Administration (users, verify volunteers, skills, associations) + statistics page | B12, B13, D5 | W12–W14 | Only ADMIN sees administration |
| V8 | *Should:* simulate alert, dispatch an association, node tracking | B14, B15 | W15–W17 | Only if ahead before the freeze |

## Delivery form details (V4)

1. **Scan.** Scanning gives the raw `hh_token` (a UUID). Call `GET /households/qr/{hh_token}` and show the family size and "served in the last 7 days" chips.
2. **Pick a lot.** The user picks a category, then a lot. The list comes from `GET /inventory?category=X` (already in FEFO order), and **the first non-expired lot is pre-selected**. "No stock used" is allowed (rescue or first aid).
3. **Send.** Send `POST /aid/deliver`. If the volunteer opened the form from a task, it carries `request_id`.
4. **On 409 `DUPLICATE_AID`.** Show a full-width red warning: "WATER was delivered to this family N days ago". Offer two buttons:
   - **Cancel** (primary)
   - **Confirm anyway**, which resends with `confirm_duplicate: true`
