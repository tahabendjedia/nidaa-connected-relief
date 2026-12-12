# Nidaa — Shared Contracts (Step 0)

Frozen on Dec 11, 2026. Change only with the whole team's agreement, and record the change in [agent/decisions.md](../agent/decisions.md).

Backend, dashboard and mobile code must match this file exactly. FastAPI's `/docs` must match it too.

---

## 1. Shared values

| Name | Values |
| --- | --- |
| SOS category (`cat`) | `MEDICAL`, `WATER`, `FOOD`, `SHELTER`, `TRAPPED` |
| Stock / aid category | `MEDICAL`, `WATER`, `FOOD`, `SHELTER` (no `TRAPPED`: that is a rescue need, not stock) |
| Priority | `1` critical SOS · `2` urgent aid · `3` standard |
| Severity (`sev`) | `1` low · `2` serious · `3` life-threatening |
| Condition (`cond`) | `NONE`, `INJURED`, `ILL`, `TRAPPED` |
| Request status | `OPEN` → `ASSIGNED` → `DELIVERED` |
| Receipt status | `RECEIVED`, `ASSIGNED`, `DELIVERED` |
| Roles | `ADMIN`, `COORDINATOR`, `ASSOCIATION`, `VOLUNTEER` (people in need have no server account) |
| Volunteer skill | `MEDICAL`, `LOGISTICS`, `GENERAL` |
| Envelope kind | `SOS` |

**Priority is computed on the phone** from what the person picked:

- `TRAPPED` → priority 1
- otherwise priority = `4 - sev` (sev 3 → 1, sev 2 → 2, sev 1 → 3)

**Times** are Unix seconds (UTC) in envelopes and receipts, and ISO 8601 in REST responses. **Base64** is standard base64 with padding (RFC 4648 §4), not URL-safe.

---

## 2. Envelope (readable by relays)

> **Changed Dec 11 (D-20):** the envelope, sealed body and receipt use the **short field names** that the backend (`backend/app/crypto.py`, `SealedEnvelopeIn`) and the phone mesh code already use. The long names from the first version of this file are retired.

```json
{
  "v": 1,
  "id": "550e8400e29b41d4a716446655440000",
  "k": "SOS",
  "p": 1,
  "exp": 1797113400,
  "h": 0,
  "b": "<base64(crypto_box_seal(plaintext_json, PLATFORM_X25519_PUBKEY))>"
}
```

| Field | Rule |
| --- | --- |
| `v` | Always `1`. |
| `id` | Message id: UUID v4 written as 32 lowercase hex characters (no dashes), made once by the sender's phone. 8–64 characters accepted. |
| `k` | Kind: `SOS` (or `AID`). |
| `p` | Priority 1–3 (1 = most urgent). |
| `exp` | Always **created_at + 172800** (48 h), Unix seconds. |
| `h` | Hops. The sender sets `0`. Each **receiving phone** adds 1. If the result is **≥ 8**, the phone drops the packet. Uploading to the server does not add a hop. The server accepts 0–8. |
| `b` | libsodium sealed box (X25519 + XSalsa20-Poly1305) of the UTF-8 JSON below, base64. |

The note is capped at **60 characters**.

## 3. Sealed body (readable only by the platform)

```json
{
  "id": "550e8400e29b41d4a716446655440000",
  "p": 1,
  "exp": 1797113400,
  "cat": "MED",
  "sev": 3,
  "lat": 36.71312,
  "lon": 3.17934,
  "acc": 12,
  "age": 4,
  "n": 4,
  "cnd": "TRAPPED",
  "nt": "Near mosque, elderly diabetic",
  "hh": "9b1deb4d3b7d4bad9bdd2b0d7b3dcb6d"
}
```

| Field | Rule |
| --- | --- |
| `id`, `p`, `exp` | Must equal the header. The server rejects the envelope if any one differs (`backend/app/crypto.py → open_envelope`). |
| `cat` | `MED`, `WAT`, `FOD` or `SHL`. |
| `sev` | Severity 1–3 (3 = life-threatening). |
| `lat`, `lon` | Decimal degrees, 5 decimals. |
| `acc` | GPS accuracy in metres. `age` is the age in seconds of the fix used. |
| `n` | People, 1–50. |
| `cnd` | Condition, for example `TRAPPED`, `INJURED`, `NEED_HELP`. |
| `nt` | Optional note, at most 60 characters, plain text. |
| `hh` | Household token, created **once** per phone install and stored. The server keeps only `SHA-256(hh)` as lowercase hex. |

JSON is compact (no spaces), UTF-8, and key order is free.

## 4. Receipt (readable by everyone, no personal data)

```json
{
  "k": "RCPT",
  "id": "550e8400e29b41d4a716446655440000",
  "st": "ASSIGNED",
  "ts": 1796941200,
  "sig": "<base64(ed25519_sign_detached(id|st|ts))>"
}
```

- **Signed bytes:** UTF-8 of `f"{id}|{st}|{ts}"`. The signature is 64 bytes, base64.
- **When the server signs:**
  - `RECEIVED` when `/mesh/sync` first stores an SOS
  - `ASSIGNED` on the first assignment
  - `DELIVERED` when a delivery closes the request
- **Uniqueness:** at most one receipt per `(id, st)`. Status order: `RECEIVED < ASSIGNED < DELIVERED`.
- **What a phone does with a receipt:**
  1. Verify the signature with the platform Ed25519 public key built into the app. Drop the receipt if it fails.
  2. Keep valid receipts and forward them first.
  3. Delete any queued envelope with that `id`, and refuse that envelope from then on. **Any** valid status counts, `RECEIVED` included.
  4. The sender's own "my SOS" record shows the highest status seen (it only moves forward).

## 5. Phone-to-phone exchange

One JSON message per text frame, over Wi-Fi Direct (`flutter_p2p_connection`) or the Bluetooth fallback. No device IDs and no names are sent in the messages.

1. As soon as two phones connect, each sends its inventory: `{"t":"INV","envs":["<id>",...],"rcpts":["<id>|<st>",...]}`.
2. On receiving an inventory, a phone sends what the other lacks:
   1. receipts first, as the receipt object in §4 (`"k":"RCPT"`)
   2. then envelopes, priority 1 → 3, as the envelope object in §2 (`"k":"SOS"`)

**On receiving an envelope:** add 1 to `h`. Drop it if `h` ≥ 8, if `exp` has passed, if it is already held, or if a receipt for it is held.

**Storage cap:** when full, expired relayed envelopes go first, then the oldest lowest-priority relayed ones. The phone's own SOS is never evicted.

---

## 6. REST API

Base URL: `http://<laptop-ip>:8000` (demo). JSON everywhere.

**Auth header:** `Authorization: Bearer <jwt>`.

**JWT:** HS256, valid 12 h, claims `sub` (user id), `role`, `association_id`, `exp`.

**Errors:** FastAPI's default `{"detail": ...}`.

| Code | Meaning |
| --- | --- |
| 400 | Invalid input |
| 401 | Not signed in or bad token |
| 403 | Role or association not allowed |
| 404 | Not found |
| 409 | Duplicate aid |
| 422 | Validation error |

### 6.1 Who can call what (enforced on the server)

| Route | Public | ADMIN | COORDINATOR | ASSOCIATION | VOLUNTEER |
| --- | :-: | :-: | :-: | :-: | :-: |
| `GET /health` | ✓ | | | | |
| `POST /auth/login` | ✓ | | | | |
| `GET /auth/me` | | ✓ | ✓ | ✓ | ✓ |
| `POST /mesh/sync` | ✓ (gateway phones, no account) | | | | |
| `GET /receipts` | ✓ | | | | |
| `GET /requests`, `GET /requests/{id}` | | | ✓ | ✓ | |
| `PATCH /requests/{id}/assign` | | | ✓ | | |
| `GET /me/tasks` | | | | | ✓ |
| `GET /households/qr/{hh_token}` | | | ✓ (full) | ✓ (served or not) | ✓ (served or not) |
| `POST /aid/deliver` | | | | ✓ | ✓ |
| `GET /inventory` | | | ✓ (all) | ✓ (own) | ✓ (own association, read-only, for the delivery form) |
| `POST/PATCH/DELETE /inventory` | | | | ✓ (own only) | |
| `GET /inventory/surplus` | | | ✓ | ✓ | |
| `/users`, `/associations` (CRUD) | | ✓ | | | |
| `GET /stats` | | ✓ | ✓ | | |

### 6.2 Routes

**`GET /health`** → `{"status":"ok"}`. Phones use it as the "do I have internet" test: success within 3 s means online.

**`POST /auth/login`** `{"email","password"}` → `{"access_token","token_type":"bearer","user":{"id","email","role","display_name","association_id"}}`. Wrong credentials → 401 with the same message for an unknown email and a wrong password.

**`GET /auth/me`** → the `user` object above.

**`POST /mesh/sync`**: batch upload from a gateway phone. No login needed: the sealed body is the proof.

- **Request:** `{"envelopes":[Envelope,...], "since": <unix seconds, 0 for all>}`.
- **Response:** `{"accepted_ids":[id], "rejected":[{"id","reason"}], "receipts":[Receipt]}`
- **Rejected:** an envelope that can't be opened, was altered (`id`, `p` or `exp` differ from the sealed copy), or misses a body field.
- **Duplicates:** an envelope already stored (same `id`) changes nothing and is still listed in `accepted_ids`.
- **Returned receipts:** receipts with `ts >= since`, at most 200.
- **After upload:** the phone deletes envelopes that came back as rejected, and deletes the others through their receipts.

**`GET /receipts?since=<unix>`** → `[Receipt]` with `signed_at >= since`, oldest first, at most 500.

**`GET /requests?status=OPEN,ASSIGNED`** (default; `DELIVERED` allowed) → a list sorted by `priority` ascending, then `received_at` ascending. Each item has these fields:

```json
{
  "message_id": "…", "category": "MEDICAL", "priority": 1, "severity": 3,
  "lat": 36.71312, "lon": 3.17934, "accuracy": 12.5, "fix_age_s": 4,
  "people_count": 4, "condition": "TRAPPED", "note": "…", "hops": 3,
  "status": "OPEN", "created_at": "…", "received_at": "…",
  "assigned_user": null, "assigned_association": null,
  "suggestion": {
    "volunteer": {"id": 5, "display_name": "…", "skill": "MEDICAL", "distance_km": 2.4, "skill_match": true},
    "stock": {"association_id": 1, "association_name": "…", "item_id": 12, "item_name": "…", "quantity": 40, "distance_km": 5.1}
  }
}
```

`suggestion` appears only for COORDINATOR (W3) and only while the request is `OPEN`. Either part may be `null`. `GET /requests/{message_id}` returns one item.

**`PATCH /requests/{message_id}/assign`** `{"assigned_user_id": int, "assigned_association_id": int | null}`

- The user must be a **verified VOLUNTEER**; otherwise 400.
- If `assigned_association_id` is null, the volunteer's association is used.
- Works on `OPEN` or `ASSIGNED` requests (reassignment).
- On the first assignment the server signs the `ASSIGNED` receipt.
- Response: `{"request": RequestItem, "receipt": Receipt}`.

**`GET /me/tasks`** → the caller's requests with `status = ASSIGNED`, plus their own `DELIVERED` ones from the last 24 h. Same item shape, no suggestion.

**`GET /households/qr/{hh_token}`**

- Unknown token → 200 `{"known": false}`.
- **COORDINATOR:** `{"known": true, "household_id", "members_count", "commune", "deliveries": [{"category","quantity","association_name","delivered_at"}]}` (full history).
- **ASSOCIATION / VOLUNTEER:** `{"known": true, "members_count", "last_7_days": [{"category","days_ago"}]}`. No association names, notes or quantities from other associations.

**`POST /aid/deliver`**

Request:

```json
{"hh_token": "…", "category": "WATER", "inventory_item_id": 12, "quantity": 6,
 "request_id": "550e8400-…", "confirm_duplicate": false}
```

- `inventory_item_id` is optional (rescue or first aid without stock). If present, the lot must:
  - belong to the caller's association
  - have the same category
  - not be expired
  - hold at least `quantity`

  Otherwise 400.
- The household is created if the token is unknown.
- **Duplicate rule:** suppose the same household got the same stock category from **any** association in the last 7 days, and `confirm_duplicate` is false. Then the server returns **409** `{"detail":{"code":"DUPLICATE_AID","category","last_delivered_at","days_ago"}}` and records nothing (it only counts the warning).
- If `request_id` is given:
  - the request must be `ASSIGNED` to the caller, or to the caller's association
  - its household must match `hh_token`

  The request becomes `DELIVERED` and the server signs the `DELIVERED` receipt.
- **201** → `{"delivery_id", "remaining_quantity": int | null, "receipt": Receipt | null}`.

**`GET /inventory?category=&association_id=`**

- Lots sorted by category, then `expiry_date` ascending (no expiry last).
- Each lot: `{"id","association_id","category","item_name","quantity","expiry_date","is_low","is_expiring","is_expired"}`.
- Empty lots (quantity 0) are hidden unless `include_empty=true`.

**`POST /inventory`** `{"category","item_name","quantity","expiry_date": "YYYY-MM-DD" | null}` → lot. **`PATCH /inventory/{id}`** takes the same fields, all optional. **`DELETE /inventory/{id}`** → 204. Another association's lot → **403**.

**`GET /inventory/surplus`** → lots from **all** associations with `is_expiring = true` and quantity > 0, each with `association_name` and `wilaya`.

**`/users`**: `GET`, `POST {"email","password","role","display_name","skill","association_id","lat","lon","verified"}`, `PATCH /users/{id}` (any field except email), `DELETE /users/{id}`. Passwords are at least 8 characters. `password_hash` is never returned.

**`/associations`**: `GET`, `POST {"name","wilaya","lat","lon","verified"}`, `PATCH /associations/{id}`, `DELETE /associations/{id}`.

**`GET /stats`** → `{"open_sos","assigned_sos","delivered_sos","avg_hops","families_served","duplicates_blocked","expiring_items"}`.
