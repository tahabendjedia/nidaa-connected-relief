# Nidaa dashboard

The Arabic, right-to-left web dashboard for coordinators, associations and admins, plus the volunteer phone web app (`/v/...`). React + Vite + TypeScript, Tailwind v4 with shadcn-style components, react-router, react-leaflet (OSM tiles).

It follows the frozen contract in [docs/contracts.md](../docs/contracts.md) and the approved Figma screens.

## Run it

```bash
cd dashboard
npm install
cp .env.example .env        # set VITE_API_URL to the backend, with /api/v1, e.g. http://192.168.1.10:8000/api/v1
npm run dev                 # http://localhost:5173 (also on your LAN, for phones)
```

The backend needs data to sign in with. From `backend/`, after migrating, run `python -m app.seed` (fake test accounts; `--demo` adds sample stock, families and SOS; `--reset` starts over).

### Without the backend (mock mode)

```bash
npm run dev:mock
```

Every API call is answered in the browser by [src/api/mock.ts](src/api/mock.ts). It follows the contract, including role checks, the 409 duplicate warning, FEFO lots and receipts. All its data is fake, and changes are kept in `localStorage`. To start over, clear the site's storage. A "بيانات تجريبية" badge shows when mock mode is on.

## Test accounts

The password is `Nidaa-Demo-2026` for every account. These are the seed accounts from [agent/backend.md](../agent/backend.md).

| Email | Role | Lands on |
| --- | --- | --- |
| admin@nidaa.test | ADMIN | Users |
| coord@nidaa.test | COORDINATOR | SOS board |
| nour@nidaa.test | ASSOCIATION | SOS board (read-only) |
| vol.med@nidaa.test | VOLUNTEER | Phone app, my tasks |
| vol.new@nidaa.test | VOLUNTEER (unverified) | Phone app |

**Duplicate-aid demo (mock mode):** sign in as `vol.med@nidaa.test`, open the task, and enter the family code `9b1deb4d-3b7d-4bad-9bdd-2b0d7b3dcb6d`. Choose **ماء** (water). Another association gave this family water 3 days ago, so the red warning appears.

## Pages

| Route | Roles | Requirement |
| --- | --- | --- |
| `/login` | all | W1 |
| `/board` | COORDINATOR (assigns), ASSOCIATION (view only) | W2, W3, W4 |
| `/stats` | ADMIN, COORDINATOR | W14 |
| `/stock` | ASSOCIATION (own, edit), COORDINATOR (all, read-only) | W10, W11 |
| `/surplus` | ASSOCIATION, COORDINATOR | W11 |
| `/households` | COORDINATOR | W9 |
| `/deliver` | ASSOCIATION | W6, W7, W8 |
| `/admin/users`, `/admin/associations` | ADMIN | W12, W13 |
| `/v/tasks`, `/v/scan`, `/v/deliver`, `/v/share` | VOLUNTEER | W5–W8 |

Hiding a page is only for convenience. The server checks the role on every route.

## Fonts

The VI fonts ship with the app in [public/fonts/](public/fonts/): Thmanyah Serif Display (Regular, Medium) for headings and The Year of Handicrafts (Regular, Medium, SemiBold) for body text. Numbers use Gabarito. If a font is installed on the machine, that copy is used first. Noto Sans Arabic is the fallback while the files load. Check the font licences before publishing the repo or the build.

## Scripts

| Command | What it does |
| --- | --- |
| `npm run dev` / `npm run dev:mock` | Dev server, real backend / mock |
| `npm run typecheck` | TypeScript check |
| `npm run build` / `npm run build:mock` | Production build into `dist/` |
