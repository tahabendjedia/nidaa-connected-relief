# Data Model and Business Rules

Read with [docs/contracts.md](../docs/contracts.md). Route shapes and enums are defined there; this file defines the tables and the rules behind them.

## 1. Tables (7)

Request, need and assignment are merged into one `requests` table. Every location also has a PostGIS `geog geography(Point,4326)` column. The API reads and writes `lat` / `lon`; the server keeps `geog` in step with them (generated column or set on write) and puts a GIST index on it.

| Table | Columns | Rules |
| --- | --- | --- |
| `associations` | id, name, wilaya, lat, lon, geog, verified | `(name, wilaya)` unique |
| `users` | id, email, password_hash (Argon2), role, display_name, skill (`MEDICAL`/`LOGISTICS`/`GENERAL`, volunteers only), association_id, lat, lon, geog, verified, created_at | email unique (lowercased). VOLUNTEER and ASSOCIATION users must have an association_id. |
| `households` | id, token_hash (SHA-256 hex of hh_token), commune (nullable), members_count, duplicate_warnings (int, default 0), created_at | token_hash unique. No name, phone or address, ever. |
| `requests` | message_id (UUID **PK**), household_id, kind, category, priority, severity, lat, lon, geog, accuracy, fix_age_s, people_count, condition, note, hops, status, assigned_user_id, assigned_association_id, created_at, received_at | Insert with `ON CONFLICT (message_id) DO NOTHING`, so re-uploads are harmless. |
| `aid_deliveries` | id, household_id, association_id, volunteer_id (user who recorded it), request_id (nullable), inventory_item_id (nullable), category, quantity, duplicate_override (bool), delivered_at | Index `(household_id, category, delivered_at)` for the 7-day check |
| `inventory_items` | id, association_id, category, item_name, quantity (int ≥ 0), expiry_date (date, nullable), created_at, updated_at | One row per lot. `CHECK (quantity >= 0)`. |
| `receipts` | id, message_id, status, signed_at, signature | `(message_id, status)` unique. Public, no personal data. |

The first Alembic migration runs `CREATE EXTENSION IF NOT EXISTS postgis;`.

## 2. SOS ingest (S1, S2)

For each envelope in `POST /mesh/sync`:

1. Check `v == 1` and `hops < 8`, and that the expiry is in the future and not past now + 48 h + 10 min. Otherwise reject with the matching reason.
2. `open_envelope()` in `app/crypto.py`. Reject as `unreadable` (`ValueError` "Invalid…") or `tampered` (`ValueError` "Header tampering…").
3. Upsert the household by `SHA-256(hh_token)`: create it if new; set `members_count = people`.
4. Insert the request with `ON CONFLICT DO NOTHING`, using `status OPEN`, `created_at = expiry - 172800`, `received_at = now`, and the envelope header's `hops`.
5. If the row is new, sign and store a `RECEIVED` receipt. Otherwise report it in `duplicates`.
6. One database transaction per envelope, so one bad envelope never fails the batch.

## 3. Matching suggestions (W3)

Computed only for `OPEN` requests shown to a COORDINATOR.

- **Volunteer:** the nearest user with `role = VOLUNTEER`, `verified = true` and a location (PostGIS `ST_Distance` on `geog`), with the matching skill:

  | Category | Skill |
  | --- | --- |
  | `MEDICAL`, `TRAPPED` | `MEDICAL` |
  | `WATER`, `FOOD`, `SHELTER` | `LOGISTICS` |

  If nobody has the matching skill, take the nearest verified volunteer of any skill and return `skill_match: false`.
- **Stock:** the nearest **association** (by its own location) holding a lot with the same category, `quantity > 0` and not expired. Among that association's lots, pick the earliest expiry (FEFO). `TRAPPED` → `null`.
- If the request has no location, both suggestions are `null`.

## 4. Assignment and receipts (W4, S3)

- **Who can be assigned:** only a verified VOLUNTEER. The association defaults to the volunteer's.
- **Status:** `OPEN`/`ASSIGNED` → `ASSIGNED`. Reassigning is allowed, but the `ASSIGNED` receipt is signed only once (`(message_id, status)` is unique).
- **Receipt lifecycle:**
  - `RECEIVED` when the SOS is ingested
  - `ASSIGNED` on the first assignment
  - `DELIVERED` when a linked delivery is recorded
- **How receipts reach phones:** gateway phones collect them through `/mesh/sync` (`since`) or `GET /receipts`.

## 5. Stock (W10, W11)

- **A lot** is one row: association, category (`MEDICAL`/`WATER`/`FOOD`/`SHELTER`), item name (e.g. "Water 1.5 L bottle"), quantity (whole units) and expiry date (empty for tents or blankets).
- **Flags,** computed on read and never stored. "Today" is the server date.
  - `is_expired`: `expiry_date < today`. An expired lot can't be delivered.
  - `is_expiring`: `today <= expiry_date <= today + 30 days`. Expiring lots are **surplus**.
  - `is_low`: `quantity < 10` (constant `LOW_STOCK_THRESHOLD = 10`).
- **Who can do what:**
  - An ASSOCIATION user adds, edits and removes lots of **its own association only**; another association's lot gets 403.
  - A COORDINATOR can read all stock and change none of it.
  - A VOLUNTEER can only read their own association's lots (`GET /inventory`); the delivery form needs them for the FEFO pre-selection.
  - ADMIN has no stock routes.
- **Surplus** (`GET /inventory/surplus`): every association's expiring lots with quantity > 0, plus the association's name and wilaya. It's view-only; associations arrange transfers themselves.
- **Sort order:** category, then expiry ascending, then no expiry last. This is the FEFO order.
- **Empty lots:** quantity 0 stays in the table (history of deliveries points at it) and is hidden by default.

## 6. Delivery and duplicates (W6, W7, W8)

`POST /aid/deliver`, in one transaction:

1. Find or create the household from `hh_token` (a family may show a QR without ever having sent an SOS).
2. **Duplicate check** (stock categories only): is there an `aid_deliveries` row with the same `household_id` + `category` and `delivered_at >= now - 7 days`, from **any** association?
   - If yes and `confirm_duplicate` is false, add 1 to `households.duplicate_warnings`, commit only that, and return **409 `DUPLICATE_AID`**.
   - If yes and `confirm_duplicate` is true, continue with `duplicate_override = true`.
3. **Stock:** if `inventory_item_id` is given, lock the row (`SELECT … FOR UPDATE`) and check it:
   - it belongs to the caller's association
   - it has the same category
   - it is not expired
   - `quantity >= requested`

   If all pass, subtract the quantity; otherwise 400.
4. **Request:** if `request_id` is given, check that it is `ASSIGNED` to the caller (VOLUNTEER) or to the caller's association (ASSOCIATION), and that its household is this household. Set it `DELIVERED` and sign the `DELIVERED` receipt.
5. Insert the `aid_deliveries` row.

**Household lookup (`GET /households/qr/{hh_token}`, W9):**

- **COORDINATOR:** full history.
- **ASSOCIATION / VOLUNTEER:** only `{category, days_ago}` for the last 7 days ("water delivered 2 days ago"). Never other associations' names, quantities or notes.

## 7. Statistics (W14)

| Field | Definition |
| --- | --- |
| `open_sos`, `assigned_sos`, `delivered_sos` | count of requests by status |
| `avg_hops` | average `hops` over all requests (shows offline relaying at work) |
| `families_served` | number of distinct households in `aid_deliveries` |
| `duplicates_blocked` | `sum(households.duplicate_warnings) - count(aid_deliveries where duplicate_override)` |
| `expiring_items` | number of lots with `is_expiring` and quantity > 0 |

## 8. Privacy and security (S4)

- **Relays** see only `message_id`, `kind`, `priority`, `expiry`, `hops` and the sealed blob. No device IDs anywhere in the phone-to-phone protocol.
- **Households:** the server stores only `SHA-256(hh_token)`. The QR holds only the raw `hh_token` (a random UUID), with nothing personal in it.
- **Passwords:** Argon2 (`argon2-cffi`). JWT signed with `JWT_SECRET` from `.env`.
- **Database access:** only through the ORM or bound parameters; never build SQL strings from input.
- **Input checks:** Pydantic validates every body: lengths, enums, lat in -90..90, lon in -180..180, quantity > 0.
- **`/mesh/sync`** is public, because people in need have no accounts. It is protected by: at most 200 envelopes per call, a body cap, sealed-box validity, the header check, and the expiry and hop rules.
- **Logs** never print a decrypted sealed body, an `hh_token`, a password or a token.
- **Data** is mock only, everywhere.
