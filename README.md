# Nidaa (نداء), Connected Relief

**DevFest Algiers 2026, Challenge 02 "Connected Relief".**

When networks go down in a disaster, Nidaa lets a family call for help from an Android phone with no internet and no phone signal. The call goes phone to phone over Bluetooth until a phone reaches the relief platform. It then appears on the coordinators' Arabic dashboard, a team is assigned, and a signed answer travels back to the family through the same phones. Relief teams deliver against a family QR code. A 7-day check across all associations stops one family from getting the same aid twice while another family gets nothing.

It is one loop, not two apps:

```
SOS on a phone ─► sealed, relayed phone to phone ─► platform ─► dashboard: priority, suggested volunteer and stock
       ▲                                                                       │
       └──────── signed receipt back through the phones ◄── coordinator assigns ┘
                                         volunteer delivers ─► scans the family QR ─► stock −1, duplicate check
```

- **Solution document (5 pages):** [docs/solution-document.pdf](docs/solution-document.pdf)
- **Architecture diagram:** [docs/architecture.svg](docs/architecture.svg)
- **Frozen API and message formats:** [docs/contracts.md](docs/contracts.md)

![Architecture](docs/architecture.svg)

## What's in the repo

| Folder | What | Stack |
| --- | --- | --- |
| [backend/](backend/) | Platform API: ingests relayed SOS, signs receipts, matching, aid, stock, users | Python 3.12, FastAPI, SQLAlchemy 2, Alembic, PostgreSQL 16 + PostGIS, Docker Compose |
| [dashboard/](dashboard/) | Arabic RTL web dashboard for coordinators, associations and admins, plus the volunteer phone web app | React 19, Vite, TypeScript, Tailwind v4 |
| [mobile/](mobile/) | Family app: SOS, Bluetooth relay (Ferry Mode), status, family QR, offline app sharing | Flutter (Android), Kotlin for Bluetooth and the hotspot |
| [docs/](docs/) | Contracts, solution document, architecture diagram | |
| [agent/](agent/) | Team plan, data model, decision log | |

## Run it

You need Docker (with Compose), Node.js 20+, and for the app either an Android phone or Flutter 3.

### 1. Backend (laptop)

```bash
cp backend/.env.example backend/.env
docker compose run --rm --no-deps backend python gen_keys.py
```

`gen_keys.py` prints a fresh database URL, `JWT_SECRET` and the platform key pairs. Paste its first block into `backend/.env`. That file is git-ignored and never committed.

```bash
docker compose up -d --build                                   # Postgres/PostGIS + API on :8000
docker compose exec backend alembic upgrade head               # create the tables
docker compose exec backend python -m app.seed --demo          # fake accounts, stock, families and SOS
```

Check it at http://localhost:8000/api/v1/health. The API docs are at http://localhost:8000/docs.

`python -m app.seed --reset --demo` empties every table and seeds again.

### 2. Dashboard

```bash
cd dashboard
npm install
cp .env.example .env      # VITE_API_URL=http://<laptop-ip>:8000/api/v1
npm run dev -- --host     # http://localhost:5173, also reachable from phones on the same network
```

`npm run dev:mock` runs the dashboard with fake data in the browser, without the backend.

### 3. Family app (Android)

```bash
cd mobile
flutter pub get
flutter build apk --release   # build/app/outputs/flutter-apk/app-release.apk
```

Install the APK on the phones. To let volunteers download it from the dashboard's "share the app" QR, copy it to `backend/static/nidaa.apk`. The backend serves it at `/api/v1/app/nidaa.apk`.

**Platform keys.** Each SOS is sealed on the phone with the platform's public key, which is built into the app in [mobile/lib/config/keys.dart](mobile/lib/config/keys.dart). If you generated your own keys in step 1, paste the public half that `gen_keys.py` printed into `keys.dart` and rebuild the APK. Otherwise the server can't open the SOS and rejects them.

**No setup on the phones.**
- The app needs no account.
- A phone on the laptop's Wi-Fi or hotspot finds the platform by itself: it scans the local network for `/api/v1/health` on port 8000. To set the address by hand, long-press "نداء" on the home screen.
- Phones away from that network relay over Bluetooth. They need no pairing, and on Android 12 and later they don't need Location turned on.

## Test accounts

All accounts are fake. The password is **`Nidaa-Demo-2026`** for every one. Created by `python -m app.seed`.

| Email | Role | What to try |
| --- | --- | --- |
| admin@nidaa.test | ADMIN | Users, verify volunteers and their skill, associations, statistics |
| coord@nidaa.test | COORDINATOR | SOS map and board by priority, suggested volunteer, assign |
| nour@nidaa.test | ASSOCIATION (Nour, Alger) | Own stock lots, expiring and low stock, other associations' surplus |
| rahma@nidaa.test | ASSOCIATION (Rahma, Boumerdès) | Same, for the second association |
| vol.med@nidaa.test | VOLUNTEER, MEDICAL, verified | My tasks, scan the family QR, record a delivery |
| vol.log@nidaa.test | VOLUNTEER, LOGISTICS, verified | Same, from the other association |
| vol.new@nidaa.test | VOLUNTEER, not verified | The "verify volunteer" flow |

Families use the Android app and have no account.

## Demo walkthrough

1. **Phones:** take three phones, A, B and C.
   - A and B have no network (airplane mode with Bluetooth on).
   - C is on the laptop's Wi-Fi or hotspot.
   - A, B and C are in a line, so A reaches C only through B.
2. **SOS:** on A, press SOS, choose a need and severity, and send. A shows "saved", and the notification says it will go out at the first link.
3. **Relay:** A passes the sealed SOS to B, and B passes it to C. B can't read it. C uploads it.
4. **Dashboard:** the SOS appears within about 5 s on the dashboard (`coord@nidaa.test`), with its priority and hop count.
5. **Assign:** the coordinator assigns the suggested volunteer. The signed "team assigned" receipt goes back C → B → A. A shows it, and B deletes its copy.
6. **Deliver:** as `vol.med@nidaa.test`, open the task, scan the family QR shown on A, and record the delivery. Stock goes down by one.
7. **Duplicate:** a second delivery of the same aid to that family within 7 days, from either association, shows the duplicate warning.

To watch the phone ↔ platform traffic live, run `python backend/scripts/sync_monitor.py --announce` on the laptop and point a phone at port 8080.

## Security and privacy

- **Sealed SOS:** sealed on the phone (libsodium sealed box, X25519). Relay phones carry it but can't read it.
- **Tamper check:** the server rejects an envelope whose readable header doesn't match the sealed copy.
- **Signed receipts:** receipts are signed by the platform (Ed25519) and checked on every phone, so they can't be forged.
- **Accounts:** passwords are hashed with Argon2, sessions use JWT, and each route checks the role on the server (403 otherwise).
- **No personal data:** no names, phone numbers or device ids travel. The family QR is a random token, and the server stores only its hash.
- **No secrets in the repo:** all data in the repo is fake. Secrets live only in `backend/.env`, which git ignores.

## Tests

```bash
cd backend && pip install -r requirements.txt && python -m unittest discover -s tests   # API, roles, mesh sync, duplicates (SQLite, no Docker)
cd mobile && flutter test                              # mesh protocol and app sharing (needs libsodium, as on Linux)
```

## Libraries and tools used

All core code was written during the hackathon. We used the following open-source libraries and tools.

| Part | Libraries and tools | Used for |
| --- | --- | --- |
| Backend | FastAPI, Uvicorn, Pydantic, pydantic-settings, python-dotenv | API, validation, settings |
| Backend | SQLAlchemy, Alembic, GeoAlchemy2, psycopg | Database access and migrations |
| Backend | PostgreSQL 16, PostGIS (`postgis/postgis` Docker image) | Database, distances |
| Backend | PyNaCl (libsodium) | Opening sealed SOS, signing receipts |
| Backend | argon2-cffi, PyJWT | Password hashing, sessions |
| Dashboard | React, React Router, Vite, TypeScript | Web app |
| Dashboard | Tailwind CSS, Radix UI, class-variance-authority, clsx, tailwind-merge, tw-animate-css, sonner, lucide-react | UI components and icons |
| Dashboard | Leaflet, react-leaflet, OpenStreetMap tiles | SOS map |
| Dashboard | qrcode.react, @yudiel/react-qr-scanner | Showing and scanning QR codes |
| Dashboard | Noto Sans Arabic, Gabarito (Fontsource) | Fonts |
| Mobile | Flutter, Dart | App |
| Mobile | sodium, sodium_libs (libsodium) | Sealing SOS, checking receipts |
| Mobile | sqflite, path | Local queue |
| Mobile | geolocator, connectivity_plus, http, uuid, qr_flutter | Location, network state, upload, ids, QR codes |
| Mobile | flutter_p2p_connection | Wi-Fi Direct path, kept as an alternative; the live relay uses Android's own Bluetooth APIs |
| Mobile | Thmanyah Serif Display, The Year of Handicrafts | Arabic fonts |
| Tools | Docker Compose, Gradle, Figma | Build, run, design |
| Tools | Claude Code (AI assistant) | Help writing and reviewing parts of the code and documents. The team reviewed it and can explain everything submitted. |

## Known limits

- Android only; no iOS.
- Bluetooth reaches tens of metres, so the mesh relies on people moving or phones being spread out.
- The platform is one server (a laptop for the demo).
- The upload route is open by design, because families have no accounts. Rate limits are the next step.
- Not built this weekend: SMS fallback, real alert feeds, LoRa gateways.
