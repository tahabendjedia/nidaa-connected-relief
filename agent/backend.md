# Backend Plan (FastAPI + PostgreSQL/PostGIS)

Contracts: [docs/contracts.md](../docs/contracts.md) · Rules and tables: [domain.md](domain.md)

## Stack (already in `backend/requirements.txt`)

- **Framework:** FastAPI, uvicorn
- **Database:** SQLAlchemy 2 (**sync**) with psycopg 3, Alembic, PostGIS through geoalchemy2
- **Settings and validation:** Pydantic v2 and pydantic-settings
- **Security:** PyNaCl (sealed boxes and Ed25519), argon2-cffi, PyJWT

Docker Compose runs two services:

- `db`: `postgis/postgis:16-3.4`, port 5432
- `backend`: Python 3.12, port 8000, hot reload, `backend/app` mounted

## Layout to follow

```
backend/
  app/
    main.py            FastAPI app, CORS (CORS_ORIGINS from .env), routers, GET /health
    config.py          pydantic-settings Settings (reads .env)
    db.py              engine, SessionLocal, Base, get_db        [exists]
    crypto.py          open_envelope, sign_receipt, hash_household_token   [exists]
    security.py        argon2 hash/verify, JWT create/decode, get_current_user, require_roles(*roles)
    models.py          the 7 tables (see domain.md)
    schemas.py         Pydantic request/response models (match contracts.md field names)
    services/
      matching.py      nearest volunteer / nearest stock (PostGIS)
      stock.py         flags, FEFO ordering, deduction
    routers/
      auth.py mesh.py receipts.py requests.py tasks.py households.py
      aid.py inventory.py users.py associations.py stats.py
  alembic/ + alembic.ini
  scripts/
    seed.py            fake data + test accounts
    make_test_vectors.py  writes docs/test-vectors.json
    test_crypto.py     manual check with a Flutter-sealed envelope   [exists]
  gen_keys.py          prints keys for backend/.env and mobile keys.dart   [exists]
```

## Commands

```bash
# first time
python backend/gen_keys.py          # paste output into backend/.env (never commit it)
docker compose up --build
docker compose exec backend alembic upgrade head
docker compose exec backend python -m scripts.seed
# API docs: http://localhost:8000/docs
```

## Known gaps to fix in B1

- `Dockerfile` runs `app.main:app`, which doesn't exist yet, so the container crashes until `main.py` is added.
- `Dockerfile` copies only `app/` and `scripts/`. Add `alembic/` and `alembic.ini`.
- `db.py` reads `os.environ` directly. Fine to keep, or move it to `config.py`.
- Add `CORS_ORIGINS` to `backend/.env.example` (default `http://localhost:5173`).
- The root `.env.example` is empty. Either delete it, or move the Postgres password out of `docker-compose.yml` into it.

## Steps (MVP: B1–B13; Should: B14–B15)

Each step is finished only when its "done when" check passes.

| Step | Build | Routes | Req | Done when | Status |
| --- | --- | --- | --- | --- | --- |
| B1 | App, Compose, settings, CORS | `GET /health` | — | `docker compose up` starts everything; `/health` answers; `/docs` opens | Docker and db.py done; `main.py` missing |
| B2 | 7 tables + Alembic (PostGIS extension first) + seed script | — | data model | Migration runs on an empty database; the seed creates every test account | todo |
| B3 | Argon2 + JWT + `require_roles` on every route + Pydantic validation | `POST /auth/login`, `GET /auth/me` | W1 | Each role signs in; a forbidden route returns 403 | todo |
| B4 | Crypto helpers + `docs/test-vectors.json` | — | S3, S4 | Test vectors open and verify in Python | helpers done (long names, Dec 11); vectors todo |
| B5 | Ingest (domain.md §2) | `POST /mesh/sync` | S1, S2, M6 | Same batch sent twice gives one row; a changed priority is rejected | todo |
| B6 | Board + suggestions (domain.md §3) | `GET /requests`, `GET /requests/{id}` | W2, W3 | Each seeded SOS comes back with a suggestion | todo |
| B7 | Assign + receipts | `PATCH /requests/{id}/assign`, `GET /receipts?since=` | W4, S3, M7 | The receipt verifies with the public key | todo |
| B8 | Volunteer tasks | `GET /me/tasks` | W5 | A volunteer sees only their own tasks | todo |
| B9 | Household lookup by role | `GET /households/qr/{hh_token}` | W6, W9 | Two roles get two different answers | todo |
| B10 | Delivery + 7-day duplicate check + stock deduction + DELIVERED receipt (domain.md §6) | `POST /aid/deliver` | W7, W8 | A second delivery of the same category within 7 days returns 409 | todo |
| B11 | Stock CRUD (own association only) + flags + surplus (domain.md §5) | `GET/POST/PATCH/DELETE /inventory`, `GET /inventory/surplus` | W10, W11 | An association can't edit another's stock (403) | todo |
| B12 | Users (create, verify, skill) + associations | CRUD `/users`, CRUD `/associations` | W12, W13 | Only ADMIN reaches these routes | todo |
| B13 | Statistics (domain.md §7) | `GET /stats` | W14 | Numbers match the seed data | todo |
| B14 | *Should:* SMS intake (shared secret) into the B5 pipeline; simulated alert; association ranking; dispatch | `POST /sms/inbound`, `POST /alerts/simulate`, `GET /alerts/{id}/associations`, `POST /dispatch`, `PATCH /dispatch/{id}` | M4, W15, W16 | An SMS-delivered SOS appears on the board | only if ahead |
| B15 | *Should:* connection-node tracking | `POST /nodes`, `GET /nodes` | W17, S5 | Only if B14 is done before the freeze | only if ahead |

## Test vectors (B4)

`scripts/make_test_vectors.py` generates a **throwaway test key pair** and writes it into `docs/test-vectors.json` together with these:

- one sealed SOS envelope (spec example body)
- the same envelope with `priority` changed, which must be rejected
- one signed `ASSIGNED` receipt

Because the keys are test-only, the file is safe to commit. The mobile developer checks that Dart opens and verifies the same bytes.

## Seed data (all fake)

**Associations:**

| Name | Wilaya | Location |
| --- | --- | --- |
| Association Test Nour | Alger | 36.75, 3.06 |
| Association Test Rahma | Boumerdès | 36.76, 3.47 |

**Test accounts** (password `Nidaa-Demo-2026` for all; put it in the README):

| Email | Role | Association | Skill | Verified |
| --- | --- | --- | --- | --- |
| admin@nidaa.test | ADMIN | — | — | ✓ |
| coord@nidaa.test | COORDINATOR | — | — | ✓ |
| nour@nidaa.test | ASSOCIATION | Nour | — | ✓ |
| rahma@nidaa.test | ASSOCIATION | Rahma | — | ✓ |
| vol.med@nidaa.test | VOLUNTEER | Nour | MEDICAL | ✓ |
| vol.log@nidaa.test | VOLUNTEER | Rahma | LOGISTICS | ✓ |
| vol.new@nidaa.test | VOLUNTEER | Nour | GENERAL | ✗ (shows the "verify volunteer" flow) |

**Stock:** for each association, lots in all four categories:

- some expiring within 30 days
- one already expired
- one with quantity < 10

**Households and SOS:**

- 5 households
- 6 sample SOS: priorities 1–3, hops 0–4, mixed categories, around Boumerdès / Algiers
- one household that already received WATER 2 days ago from Nour, so a WATER delivery by Rahma triggers the duplicate warning in the demo
