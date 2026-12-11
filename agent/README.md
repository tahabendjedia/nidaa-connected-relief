# Nidaa (نداء): Agent Briefing, start here

Every person and every AI agent on this repo reads this file before writing code. It keeps everyone on the same plan.

## What we are building

Nidaa is a DevFest Algiers 2026 hackathon project, Challenge 02 "Connected Relief". **Submit by Sat Dec 12, 2026, 11:30 CET.**

It is one closed loop, not two apps:

1. A person in a cut-off area presses **SOS** on the Android app. The SOS is sealed so only the platform can read it.
2. It leaves the area by internet, or **hand to hand between phones** (Wi-Fi Direct / BLE), until one phone reaches the server.
3. It appears on the **Arabic RTL web dashboard** with its priority. The platform suggests the nearest verified volunteer with the right skill and the nearest stock.
4. A coordinator assigns it. A **platform-signed receipt** travels back through the phones: the sender sees "team assigned", and the relays delete their copy.
5. The volunteer delivers, scans the family's **household QR**, and stock goes down. A **7-day cross-association duplicate check** stops the same family getting the same aid twice.

## Golden rules

1. **This is an MVP.** One working end-to-end flow beats ten half-built features. Build only what the step tables list. No extra tables, screens, libraries or "nice to haves".
2. **The spec wins.** [docs/contracts.md](../docs/contracts.md) is frozen: field names, enums, routes, roles. If code and contracts disagree, fix the code, or get the whole team's agreement and log it in [decisions.md](decisions.md).
3. **Security is checked on the server.** Every route checks the role on the server. Hiding a button is not security.
4. **No secrets, no real personal data.**
   - Private keys and `JWT_SECRET` live only in `backend/.env`, which git ignores.
   - All seed data is fake. Never paste real personal data into code, logs or AI prompts.
5. **Arabic RTL first** on every screen: large touch targets, high contrast, icons with short words.
6. **Git:** `main` is protected. Work on `feat/<area>-<thing>` branches and merge by pull request. Don't commit `.env`, keys or build output.
7. **Ask before changing a contract.** Anything else inside your step, just do it.

## Read in this order

| File | What it holds |
| --- | --- |
| [docs/contracts.md](../docs/contracts.md) | Frozen formats: envelope, sealed body, receipt, phone-to-phone exchange, every API route, role matrix |
| [domain.md](domain.md) | Data model (tables) and the business rules: stock, duplicates, matching, households, privacy |
| [decisions.md](decisions.md) | Every decision taken and why. Check here before re-deciding anything. |
| [backend.md](backend.md) | Backend steps B1–B15, layout, commands, seed accounts |
| [dashboard.md](dashboard.md) | Web dashboard steps V1–V8 |
| [mobile.md](mobile.md) | Flutter app steps X1–X9, queue and relay rules |

## Repository layout

```
backend/     FastAPI + SQLAlchemy 2 (sync) + Alembic + PostGIS, run by Docker Compose
dashboard/   React + Vite web dashboard (the plan calls it "web"; the folder is dashboard/)
mobile/      Flutter Android app
docs/        contracts.md, test-vectors.json, architecture diagram, solution document
agent/       this briefing
```

## Team and timeline

| Role | Owns |
| --- | --- |
| Backend developer | `backend/`, B steps, seed data, security audit |
| Web developer (doc lead) | `dashboard/`, V steps, README, solution document |
| Mobile developer | `mobile/`, X steps, release APK |
| Designer | Figma screens D1–D5 (Arabic RTL), UI review |

| Phase | Window (CET) | Focus |
| --- | --- | --- |
| 0. Contracts | Fri 02:00–03:00 | Freeze `docs/contracts.md` |
| 1. Foundations | Fri 03:00–10:00 | B1–B4 · V1 · X1–X2 · designs D1–D2 · **gate G1 at 10:00** |
| 2. Core flow | Fri 10:00–15:00 | B5–B7 · V2–V3 · X3–X5 |
| 3. Management and loop | Fri 15:00–20:00 | B8–B13 · V4–V7 · X6–X8 |
| Should (only if ahead) | before Fri 20:00 | B14 · V8 · X9 |
| 4. Freeze and integration | Fri 20:00 – Sat 02:00 | **No new features.** Checklist below only. |
| 5. Polish and ship | Sat 08:00–11:30 | Bug fixes, APK, README, 5-page PDF, 3–5 min video |

**Gate G1 (Fri 10:00):** if `flutter_p2p_connection` is flaky or shows popups on the 3 test phones, switch to BLE GATT.

## Demo setup

- **The server is a laptop.** Docker Compose runs Postgres/PostGIS and the API on port 8000; the dashboard runs on the same laptop.
- **"Internet" means the laptop's Wi-Fi/hotspot.** A phone that joins it and gets `GET /health` back counts as online. Phones away from it are offline and relay hand to hand.
- **The API address is configurable** in the mobile app (for example `http://192.168.1.10:8000`). Android must allow cleartext HTTP for this demo.

## Requirement IDs

These come from the spec. MVP means it must work. Should means only if the MVP loop works before Fri 20:00.

- **Mobile:**
  - MVP: M1 send SOS · M2 follow status · M3 household QR · M5 relay · M6 upload · M7 carry receipts · M8 Ferry Mode
  - Should: M4 SMS
- **Web:**
  - MVP: W1 sign-in · W2 map and list · W3 suggestion · W4 assign · W5 my tasks · W6 scan QR · W7 record delivery · W8 duplicate warning · W9 household history · W10 manage stock · W11 expiring and surplus · W12 users · W13 associations · W14 stats
  - Should: W15 simulate alert · W16 dispatch · W17 nodes
- **Platform:**
  - MVP: S1 ingest without duplicates · S2 households from SOS · S3 sign receipts · S4 protect data
  - Should: S5 alert feeds

**Won't, this weekend:** real alert feeds, accept/decline escalation, LoRa kits, iOS, proof-of-work, fuzzy household merging, voice notes, offline maps in the app, cash transfers, stock transfers between associations, a stock movement log, stock reservation.

## Integration and freeze checklist (from Fri 20:00)

- [ ] Full loop on 3 physical phones: A → B → C → board → assign → receipt back to A; B no longer holds the SOS
- [ ] The same envelope uploaded by two phones creates one SOS
- [ ] A changed envelope is rejected (`tampered`)
- [ ] Every role gets 403 on a route it may not use
- [ ] Two associations delivering the same aid to one household within 7 days trigger the warning
- [ ] Stock goes down after a delivery; expiring items are flagged
- [ ] Arabic RTL correct on every web and mobile screen
- [ ] No real personal data and no secrets in the repo; `.env.example` present
- [ ] Fresh clone → `docker compose up` → migrate → seed works on a clean machine
- [ ] Release APK installs and runs on all 3 phones
