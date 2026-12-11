# Mobile App Plan (Flutter, Android only) — folder `mobile/`

Contracts: [docs/contracts.md](../docs/contracts.md), sections 1–5 (envelope, sealed body, receipt, phone-to-phone exchange)

## Stack

| Need | Choice |
| --- | --- |
| Phone-to-phone | `flutter_p2p_connection` (Wi-Fi Direct). **Gate G1, Fri 10:00:** if it is flaky or shows popups on the 3 test phones, switch to BLE GATT (same messages, sent in chunks). |
| Crypto | `sodium_libs`: sealed box (`crypto_box_seal`) to the platform X25519 public key; Ed25519 detached verify for receipts. Must open/verify `docs/test-vectors.json`. |
| Local storage | `sqflite` |
| Location | `geolocator`. GPS works in Airplane Mode. Use the last known fix and its age when indoors. |
| QR | a Flutter QR-display package for the household QR |
| Keys | `lib/config/keys.dart` with the **public** keys only, printed by `backend/gen_keys.py`. Safe to commit. |

State management is the mobile developer's choice; keep it simple.

## Local tables (sqflite)

| Table | Columns | Purpose |
| --- | --- | --- |
| `envelopes` | message_id PK, json, priority, expiry, hops, stored_at | Relay queue (includes the phone's own SOS) |
| `receipts` | message_id, status, signed_at, sig — PK (message_id, status) | Verified receipts to carry back |
| `my_sos` | message_id PK, cat, sev, people, created_at, status | The sender's own view (M2). Never shared. |
| `settings` | key, value | `hh_token`, API base URL, Ferry Mode on/off, last `since` |

**Queue rules (contracts §5):**

- hop cap 8, expiry check, no duplicates
- refuse any envelope that already has a receipt
- caps: 200 envelopes and 500 receipts; evict the lowest priority, then the oldest
- the queue survives an app kill

## Steps

| Step | Build | Needs | Req | Done when |
| --- | --- | --- | --- | --- |
| X1 | Spike: send bytes between 3 phones with `flutter_p2p_connection` | — | M5 | G1 decision taken at 10:00 |
| X2 | Crypto check against `docs/test-vectors.json` + live with the backend | B4 | M1, M7 | The backend opens a phone-sealed SOS; the phone verifies a backend receipt |
| X3 | SOS screens (see below); offline GPS with fix age; `hh_token` = UUID v4 made once and stored | D3 | M1 | An SOS is sealed and stored in Airplane Mode |
| X4 | sqflite queue: priority order, hop cap, expiry, no duplicates, storage cap | X3 | M5 | Killing the app does not lose a queued SOS |
| X5 | Relay + upload (below) | X1, X4, B5, B7 | M5, M6 | An SOS crosses A → B → C and reaches the board |
| X6 | Receipts: verify the signature, delete the matching envelope, update `my_sos` status | X5, B7 | M2, M7 | Phone A shows "team assigned"; phone B no longer holds the SOS |
| X7 | Ferry Mode: foreground service; balanced scanning when charging, low-power on battery | X5 | M8 | Relaying keeps working with the screen off |
| X8 | Household QR screen (shows the raw `hh_token`) + permission and Location Services check at start-up | X3, D4 | M3 | The volunteer page reads the QR |
| X9 | *Should:* SMS exit (pre-filled SMS app; the person presses send). The envelope is ~530+ bytes, so a compact SMS encoding is needed; see decisions D-02. | B14 | M4 | An SMS-sent SOS appears on the board |

## SOS flow (X3), three taps, icons first, Arabic RTL

1. **Big SOS button.**
2. **Need:** MEDICAL · WATER · FOOD · SHELTER · TRAPPED (icons + one word).
3. **People** (1–50 stepper) and **severity** (1–3). Condition and a short note (≤ 60 characters) are optional.
4. **Build and seal:** fill in the sealed body (contracts §3) and compute the priority (TRAPPED → 1, else `4 - sev`). Set `expiry = now + 172800` and `hops = 0`, seal it, store it in `envelopes` and `my_sos`, and show the confirmation.

The app **never** sends an SOS by itself: only the person presses SOS.

## Exit choice and relay (X5)

**Exit choice:** if `GET {api}/health` answers within 3 s, the phone is a **gateway**. Otherwise it relays hand to hand.

**When two phones meet:** run the exchange in contracts §5:

1. HELLO
2. receipts first
3. then envelopes by priority
4. DONE

Each received envelope gets `hops + 1`.

**As a gateway:**

1. Leave any Wi-Fi Direct group first, so the internet route works.
2. Send `POST /mesh/sync` with all envelopes and `since` = the last saved `server_time`.
3. Store and verify the receipts that come back. Delete the matching envelopes, and also delete envelopes listed as `rejected`.
4. Save `server_time` as the next `since`.

## Android pre-flight (X8)

- **Permissions:** location, nearby Wi-Fi devices, Bluetooth scan/connect, notifications (for the Ferry Mode service).
- **Location Services** must be on.
- **Cleartext HTTP** must be allowed (network security config) for the laptop demo server.

## Privacy

- **Nothing identifying:** no device IDs, no phone numbers, no names in envelopes or in the exchange.
- **Sealed for the platform only:** relays can't read what they carry; only the platform private key opens `sealed_body`.
- **`my_sos` stays on the phone:** it is shown only to the sender.
