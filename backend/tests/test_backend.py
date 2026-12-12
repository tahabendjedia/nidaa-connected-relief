import asyncio
import base64
import json
import os
import unittest
from datetime import date, timedelta
from unittest.mock import patch

from nacl.public import PrivateKey, SealedBox
from nacl.signing import SigningKey
from sqlalchemy import create_engine, event
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

import app.db.models
from app.core.auth import hash_password
from app.core.config import settings
from app.crypto import open_envelope
from app.db.base import Base
from app.db.session import get_db
from app.main import app
from app.modules.associations.model import Association
from app.modules.inventory.model import InventoryItem
from app.modules.users.model import User


async def _asgi_request(
    method: str,
    path: str,
    *,
    body: dict | None = None,
    token: str | None = None,
    query: str = "",
) -> tuple[int, dict | list | None]:
    raw_body = json.dumps(body).encode("utf-8") if body is not None else b""
    headers = [(b"host", b"testserver")]
    if body is not None:
        headers.append((b"content-type", b"application/json"))
        headers.append((b"content-length", str(len(raw_body)).encode("ascii")))
    if token:
        headers.append((b"authorization", f"Bearer {token}".encode("ascii")))

    scope = {
        "type": "http",
        "asgi": {"version": "3.0"},
        "http_version": "1.1",
        "method": method.upper(),
        "scheme": "http",
        "path": path,
        "raw_path": path.encode("ascii"),
        "query_string": query.encode("ascii"),
        "headers": headers,
        "client": ("127.0.0.1", 12345),
        "server": ("testserver", 80),
    }

    sent = False
    status_code = 500
    chunks: list[bytes] = []

    async def receive():
        nonlocal sent
        if not sent:
            sent = True
            return {"type": "http.request", "body": raw_body, "more_body": False}
        return {"type": "http.disconnect"}

    async def send(message):
        nonlocal status_code
        if message["type"] == "http.response.start":
            status_code = message["status"]
        elif message["type"] == "http.response.body":
            chunks.append(message.get("body", b""))

    await app(scope, receive, send)
    payload = b"".join(chunks)
    if not payload:
        return status_code, None
    return status_code, json.loads(payload.decode("utf-8"))


def request(
    method: str,
    path: str,
    *,
    body: dict | None = None,
    token: str | None = None,
    query: str = "",
) -> tuple[int, dict | list | None]:
    return asyncio.run(
        _asgi_request(method, path, body=body, token=token, query=query)
    )


class BackendIntegrationTests(unittest.TestCase):
    def setUp(self):
        self.engine = create_engine(
            "sqlite:///:memory:",
            connect_args={"check_same_thread": False},
            poolclass=StaticPool,
        )

        @event.listens_for(self.engine, "connect")
        def _fk_on(dbapi_conn, _):
            dbapi_conn.execute("PRAGMA foreign_keys=ON")

        Base.metadata.create_all(self.engine)
        self.Session = sessionmaker(bind=self.engine, autoflush=False, autocommit=False)

        def _override_db():
            db = self.Session()
            try:
                yield db
            finally:
                db.close()

        app.dependency_overrides[get_db] = _override_db

        self.box_sk = PrivateKey.generate()
        self.box_pk = self.box_sk.public_key
        self.sign_sk = SigningKey.generate()

        self.env_patch = patch.dict(
            os.environ,
            {
                "JWT_SECRET": "test-jwt-secret-key-at-least-32-bytes-long",
                "PLATFORM_BOX_PRIVATE_KEY_B64": base64.b64encode(
                    bytes(self.box_sk)
                ).decode("utf-8"),
                "PLATFORM_SIGN_PRIVATE_KEY_B64": base64.b64encode(
                    bytes(self.sign_sk)
                ).decode("utf-8"),
            },
        )
        self.env_patch.start()
        self.orig_jwt_secret = settings.jwt_secret
        settings.jwt_secret = "test-jwt-secret-key-at-least-32-bytes-long"

        with self.Session() as db:
            assoc1 = Association(
                name="Red Crescent Algiers",
                wilaya="Algiers",
                lat=36.75,
                lon=3.05,
                verified=True,
            )
            assoc2 = Association(
                name="Relief Blida",
                wilaya="Blida",
                lat=36.47,
                lon=2.83,
                verified=True,
            )
            db.add_all([assoc1, assoc2])
            db.flush()

            admin = User(
                email="admin@nidaa.dz",
                full_name="Admin User",
                password_hash=hash_password("adminpass123"),
                role="ADMIN",
                skill="GENERAL",
                verified=True,
            )
            coord = User(
                email="coord@nidaa.dz",
                full_name="Coordinator User",
                password_hash=hash_password("coordpass123"),
                role="COORDINATOR",
                skill="GENERAL",
                verified=True,
            )
            assoc_user = User(
                email="assoc@nidaa.dz",
                full_name="Assoc Manager",
                password_hash=hash_password("assocpass123"),
                role="ASSOCIATION",
                skill="LOGISTICS",
                association_id=assoc1.id,
                verified=True,
            )
            db.add_all([admin, coord, assoc_user])
            db.commit()
            self.assoc1_id = assoc1.id
            self.assoc2_id = assoc2.id

    def tearDown(self):
        app.dependency_overrides.clear()
        settings.jwt_secret = self.orig_jwt_secret
        self.env_patch.stop()
        self.engine.dispose()

    def _login(self, email: str, password: str) -> str:
        code, data = request(
            "POST",
            "/api/v1/auth/login",
            body={"email": email, "password": password},
        )
        self.assertEqual(code, 200, data)
        return data["access_token"]

    def _seal_envelope(self, msg_id: str, body: dict, hops: int = 1) -> dict:
        plaintext = json.dumps(body, separators=(",", ":")).encode("utf-8")
        sealed = base64.b64encode(SealedBox(self.box_pk).encrypt(plaintext)).decode(
            "utf-8"
        )
        return {
            "v": 1,
            "id": msg_id,
            "k": "SOS",
            "p": body["p"],
            "exp": body["exp"],
            "h": hops,
            "b": sealed,
        }

    def test_mesh_sync_rejects_bad_envelope_alone_and_never_on_server_fault(self):
        from app.modules.sos import service as sos_service
        from app.modules.sos.schema import MeshSyncIn

        good_id = "aa0e8400e29b41d4a716446655440000"
        good_env = self._seal_envelope(
            good_id,
            {
                "id": good_id, "p": 2, "exp": 1797113400, "cat": "WAT", "sev": 2,
                "lat": 36.7, "lon": 3.1, "acc": 10, "age": 3, "n": 2,
                "cnd": "NEED_HELP", "nt": "", "hh": "hh-test-token",
            },
        )
        # A header the schema refuses (h above the cap) used to fail the whole
        # upload with 422 and block the phone's queue for good.
        bad_header = dict(good_env, id="bb0e8400e29b41d4a716446655440000", h=99)

        code, res = request(
            "POST",
            "/api/v1/mesh/sync",
            body={"envelopes": [bad_header, good_env], "since": 0},
        )
        self.assertEqual(code, 200, res)
        self.assertEqual(res["accepted_ids"], [good_id])
        self.assertEqual(
            [r["id"] for r in res["rejected"]], ["bb0e8400e29b41d4a716446655440000"]
        )

        # No platform key on the server: an error, not a list of rejections
        # (phones delete rejected relays, so that would lose real SOS).
        with (
            patch.dict(os.environ, {"PLATFORM_BOX_PRIVATE_KEY_B64": ""}),
            patch.object(settings, "platform_box_private_key_b64", "", create=True),
            self.Session() as db,
            self.assertRaises((KeyError, RuntimeError)),
        ):
            sos_service.mesh_sync(db, MeshSyncIn(envelopes=[good_env], since=0))

    def test_auth_and_users_flow(self):
        # Missing token returns 401
        code, _ = request("GET", "/api/v1/auth/me")
        self.assertEqual(code, 401)

        # Bad credentials return 401
        code, _ = request(
            "POST",
            "/api/v1/auth/login",
            body={"email": "admin@nidaa.dz", "password": "wrong"},
        )
        self.assertEqual(code, 401)

        admin_tok = self._login("admin@nidaa.dz", "adminpass123")
        coord_tok = self._login("coord@nidaa.dz", "coordpass123")

        code, me = request("GET", "/api/v1/auth/me", token=admin_tok)
        self.assertEqual(code, 200)
        self.assertEqual(me["email"], "admin@nidaa.dz")
        self.assertNotIn("password_hash", me)

        # Coordinator cannot create users (403)
        code, _ = request(
            "POST",
            "/api/v1/users",
            token=coord_tok,
            body={
                "email": "vol@nidaa.dz",
                "full_name": "Vol One",
                "password": "volpassword",
                "role": "VOLUNTEER",
            },
        )
        self.assertEqual(code, 403)

        # Invalid association_id returns 404
        code, _ = request(
            "POST",
            "/api/v1/users",
            token=admin_tok,
            body={
                "email": "vol@nidaa.dz",
                "full_name": "Vol One",
                "password": "volpassword",
                "role": "VOLUNTEER",
                "association_id": 9999,
            },
        )
        self.assertEqual(code, 404)

        # Admin creates volunteer
        code, vol = request(
            "POST",
            "/api/v1/users",
            token=admin_tok,
            body={
                "email": "vol@nidaa.dz",
                "full_name": "Dr. Sara",
                "password": "volpassword",
                "role": "VOLUNTEER",
                "skill": "MEDICAL",
                "association_id": self.assoc1_id,
                "lat": 36.72,
                "lon": 3.17,
                "verified": True,
            },
        )
        self.assertEqual(code, 201, vol)
        self.assertEqual(vol["role"], "VOLUNTEER")

        # Duplicate email returns 409
        code, _ = request(
            "POST",
            "/api/v1/users",
            token=admin_tok,
            body={
                "email": "VOL@nidaa.dz",
                "full_name": "Dup",
                "password": "volpassword",
                "role": "VOLUNTEER",
            },
        )
        self.assertEqual(code, 409)

        # Coordinator lists volunteers
        code, vols = request(
            "GET", "/api/v1/users", token=coord_tok, query="role=VOLUNTEER"
        )
        self.assertEqual(code, 200)
        self.assertEqual(len(vols), 1)
        self.assertEqual(vols[0]["email"], "vol@nidaa.dz")

        # Admin edits user (verify, skill, association_id=None) and non-admin gets 403
        code, _ = request(
            "PATCH",
            f"/api/v1/users/{vol['id']}",
            token=coord_tok,
            body={"verified": False},
        )
        self.assertEqual(code, 403)

        code, updated_vol = request(
            "PATCH",
            f"/api/v1/users/{vol['id']}",
            token=admin_tok,
            body={"verified": False, "skill": "LOGISTICS", "association_id": None},
        )
        self.assertEqual(code, 200, updated_vol)
        self.assertFalse(updated_vol["verified"])
        self.assertEqual(updated_vol["skill"], "LOGISTICS")
        self.assertIsNone(updated_vol["association_id"])

        # Admin deletes user -> 204, missing -> 404
        code, _ = request("DELETE", f"/api/v1/users/{vol['id']}", token=admin_tok)
        self.assertEqual(code, 204)
        code, _ = request("DELETE", f"/api/v1/users/{vol['id']}", token=admin_tok)
        self.assertEqual(code, 404)

        # Admin creates, updates, and deletes an unlinked association; linked assoc -> 409
        code, temp_assoc = request(
            "POST",
            "/api/v1/associations",
            token=admin_tok,
            body={"name": "Temp NGO", "wilaya": "Oran", "lat": 35.7, "lon": -0.6},
        )
        self.assertEqual(code, 201, temp_assoc)
        code, patched_assoc = request(
            "PATCH",
            f"/api/v1/associations/{temp_assoc['id']}",
            token=admin_tok,
            body={"name": "Oran Aid", "verified": False},
        )
        self.assertEqual(code, 200, patched_assoc)
        self.assertEqual(patched_assoc["name"], "Oran Aid")
        self.assertFalse(patched_assoc["verified"])

        code, _ = request(
            "DELETE", f"/api/v1/associations/{self.assoc1_id}", token=admin_tok
        )
        self.assertEqual(code, 409)
        code, _ = request(
            "DELETE", f"/api/v1/associations/{temp_assoc['id']}", token=admin_tok
        )
        self.assertEqual(code, 204)

    def test_sos_sync_assign_aid_fefo_and_stats(self):
        admin_tok = self._login("admin@nidaa.dz", "adminpass123")
        coord_tok = self._login("coord@nidaa.dz", "coordpass123")
        assoc_tok = self._login("assoc@nidaa.dz", "assocpass123")

        # Create an unverified volunteer -> assign must return 400
        code, unverified_vol = request(
            "POST",
            "/api/v1/users",
            token=admin_tok,
            body={
                "email": "unverified@nidaa.dz",
                "full_name": "New Vol",
                "password": "volpassword",
                "role": "VOLUNTEER",
                "association_id": self.assoc1_id,
                "verified": False,
            },
        )
        self.assertEqual(code, 201, unverified_vol)

        # Create a verified volunteer for matching & assignment
        code, vol = request(
            "POST",
            "/api/v1/users",
            token=admin_tok,
            body={
                "email": "medvol@nidaa.dz",
                "full_name": "Medic Karim",
                "password": "volpassword",
                "role": "VOLUNTEER",
                "skill": "MEDICAL",
                "association_id": self.assoc1_id,
                "lat": 36.715,
                "lon": 3.18,
                "verified": True,
            },
        )
        self.assertEqual(code, 201)

        # Create two MED inventory batches for FEFO deduction (5 + 5 = 10)
        today = date.today()
        batch_ids = []
        for idx, (days, qty) in enumerate([(10, 5), (60, 5)], start=1):
            code, created_item = request(
                "POST",
                "/api/v1/inventory",
                token=assoc_tok,
                body={
                    "category": "MED",
                    "item_name": f"Insulin Batch {idx}",
                    "quantity": qty,
                    "expiry_date": (today + timedelta(days=days)).isoformat(),
                },
            )
            self.assertEqual(code, 201)
            batch_ids.append(created_item["id"])

        # PATCH /inventory/{id} supports editing category and item_name
        code, patched_inv = request(
            "PATCH",
            f"/api/v1/inventory/{batch_ids[0]}",
            token=assoc_tok,
            body={"category": "WAT", "item_name": "Temporary Rename"},
        )
        self.assertEqual(code, 200, patched_inv)
        self.assertEqual(patched_inv["category"], "WAT")
        self.assertEqual(patched_inv["item_name"], "Temporary Rename")
        code, restored_inv = request(
            "PATCH",
            f"/api/v1/inventory/{batch_ids[0]}",
            token=assoc_tok,
            body={"category": "MED", "item_name": "Insulin Batch 1"},
        )
        self.assertEqual(code, 200, restored_inv)

        # Sync 1 valid envelope + 1 malformed body envelope
        msg_id = "550e8400e29b41d4a716446655440000"
        bad_id = "660e8400e29b41d4a716446655440000"
        hh_token = "hh_secret_token_001"
        good_env = self._seal_envelope(
            msg_id,
            {
                "id": msg_id,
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
                "nt": "Diabetic, needs",
                "hh": hh_token,
            },
            hops=2,
        )
        bad_env = self._seal_envelope(
            bad_id,
            {
                "id": bad_id,
                "p": 1,
                "exp": 1797113400,
                "lat": 36.7,
                "lon": 3.1,
                "n": "not-an-int",
            },
        )
        code, sync_res = request(
            "POST",
            "/api/v1/mesh/sync",
            body={"envelopes": [good_env, bad_env], "since": 0},
        )
        self.assertEqual(code, 200, sync_res)
        self.assertEqual(sync_res["accepted_ids"], [msg_id])
        self.assertEqual(len(sync_res["rejected"]), 1)
        self.assertEqual(sync_res["rejected"][0]["id"], bad_id)
        self.assertEqual(sync_res["receipts"][0]["st"], "RECEIVED")

        # Coordinator lists requests with matches and fetches single request
        code, reqs = request("GET", "/api/v1/requests", token=coord_tok)
        self.assertEqual(code, 200)
        self.assertEqual(len(reqs), 1)
        self.assertEqual(reqs[0]["suggested_volunteers"][0]["id"], vol["id"])

        code, single_coord = request(
            "GET", f"/api/v1/requests/{msg_id}", token=coord_tok
        )
        self.assertEqual(code, 200, single_coord)
        self.assertEqual(single_coord["message_id"], msg_id)
        self.assertIn("suggested_volunteers", single_coord)

        code, single_assoc = request(
            "GET", f"/api/v1/requests/{msg_id}", token=assoc_tok
        )
        self.assertEqual(code, 200, single_assoc)
        self.assertNotIn("suggested_volunteers", single_assoc)

        code, _ = request("GET", "/api/v1/requests/missing-id", token=coord_tok)
        self.assertEqual(code, 404)

        # Empty assign -> 400; unverified volunteer -> 400; invalid association -> 404; valid -> 200
        code, _ = request(
            "PATCH", f"/api/v1/requests/{msg_id}/assign", token=coord_tok, body={}
        )
        self.assertEqual(code, 400)
        code, _ = request(
            "PATCH",
            f"/api/v1/requests/{msg_id}/assign",
            token=coord_tok,
            body={"assigned_user_id": unverified_vol["id"]},
        )
        self.assertEqual(code, 400)
        code, _ = request(
            "PATCH",
            f"/api/v1/requests/{msg_id}/assign",
            token=coord_tok,
            body={"assigned_association_id": 9999},
        )
        self.assertEqual(code, 404)
        code, assigned = request(
            "PATCH",
            f"/api/v1/requests/{msg_id}/assign",
            token=coord_tok,
            body={"assigned_user_id": vol["id"]},
        )
        self.assertEqual(code, 200)
        self.assertEqual(assigned["receipt"]["st"], "ASSIGNED")

        # Invalid request_id in deliver_aid returns 404 (not 500)
        code, _ = request(
            "POST",
            "/api/v1/aid/deliver",
            token=assoc_tok,
            body={
                "hh_token": hh_token,
                "category": "MED",
                "quantity": 1,
                "request_id": "nonexistent-request-id",
            },
        )
        self.assertEqual(code, 404)

        # Mismatched household for linked request returns 422 HOUSEHOLD_MISMATCH
        code, err = request(
            "POST",
            "/api/v1/aid/deliver",
            token=assoc_tok,
            body={
                "hh_token": "wrong_household_token_001",
                "category": "MED",
                "quantity": 1,
                "request_id": msg_id,
            },
        )
        self.assertEqual(code, 422, err)
        self.assertEqual(err["detail"]["code"], "HOUSEHOLD_MISMATCH")

        # Different association/unassigned volunteer cannot close linked request (403)
        code, other_assoc_user = request(
            "POST",
            "/api/v1/users",
            token=admin_tok,
            body={
                "email": "assoc2@nidaa.dz",
                "full_name": "Other Assoc",
                "password": "assoc2password",
                "role": "ASSOCIATION",
                "association_id": self.assoc2_id,
                "verified": True,
            },
        )
        self.assertEqual(code, 201, other_assoc_user)
        other_assoc_tok = self._login("assoc2@nidaa.dz", "assoc2password")
        code, _ = request(
            "POST",
            "/api/v1/aid/deliver",
            token=other_assoc_tok,
            body={
                "hh_token": hh_token,
                "category": "MED",
                "quantity": 1,
                "request_id": msg_id,
            },
        )
        self.assertEqual(code, 403)

        # Insufficient stock returns 409
        code, _ = request(
            "POST",
            "/api/v1/aid/deliver",
            token=assoc_tok,
            body={
                "hh_token": hh_token,
                "category": "MED",
                "quantity": 50,
                "request_id": msg_id,
            },
        )
        self.assertEqual(code, 409)

        # Deliver 7 units across the two 5-unit batches (FEFO)
        code, delivered = request(
            "POST",
            "/api/v1/aid/deliver",
            token=assoc_tok,
            body={
                "hh_token": hh_token,
                "category": "MED",
                "quantity": 7,
                "request_id": msg_id,
            },
        )
        self.assertEqual(code, 200, delivered)
        self.assertEqual(delivered["receipt"]["st"], "DELIVERED")
        self.assertEqual(delivered["remaining_quantity"], 3)

        # Delivering again for already-delivered request returns 400
        code, _ = request(
            "POST",
            "/api/v1/aid/deliver",
            token=assoc_tok,
            body={
                "hh_token": hh_token,
                "category": "MED",
                "quantity": 1,
                "request_id": msg_id,
                "force_override": True,
            },
        )
        self.assertEqual(code, 400)

        with self.Session() as db:
            batches = (
                db.query(InventoryItem)
                .order_by(InventoryItem.expiry_date.asc())
                .all()
            )
            self.assertEqual([b.quantity for b in batches], [0, 3])

        # Duplicate aid within 7d returns 409 and increments duplicate_blocks
        code, dup = request(
            "POST",
            "/api/v1/aid/deliver",
            token=assoc_tok,
            body={"hh_token": hh_token, "category": "MED", "quantity": 1},
        )
        self.assertEqual(code, 409)
        self.assertEqual(dup["detail"]["code"], "DUPLICATE_AID_7D")

        # QR lookup & StatsOut
        code, qr = request(
            "GET", f"/api/v1/households/qr/{hh_token}", token=assoc_tok
        )
        self.assertEqual(code, 200)
        self.assertEqual(qr["members_count"], 4)
        self.assertEqual(len(qr["recent_7d_aid"]), 1)

        code, stats = request("GET", "/api/v1/stats", token=coord_tok)
        self.assertEqual(code, 200)
        self.assertEqual(
            stats,
            {
                "open_sos": 0,
                "offline_relayed": 1,
                "avg_hops": 2.0,
                "families_served": 1,
                "duplicates_blocked": 1,
                "expiring_stock": 0,
            },
        )

    def test_open_envelope_supports_both_compact_and_contract_formats(self):
        contract_body = {
            "message_id": "550e8400-e29b-41d4-a716-446655440000",
            "priority": 1,
            "expiry": 1797113400,
            "cat": "MEDICAL",
            "lat": 36.71312,
            "lon": 3.17934,
        }
        pt = json.dumps(contract_body, separators=(",", ":")).encode("utf-8")
        sealed = base64.b64encode(SealedBox(self.box_pk).encrypt(pt)).decode("utf-8")
        contract_env = {
            "v": 1,
            "message_id": contract_body["message_id"],
            "kind": "SOS",
            "priority": 1,
            "expiry": 1797113400,
            "hops": 0,
            "sealed_body": sealed,
        }
        self.assertEqual(open_envelope(contract_env), contract_body)
        with self.assertRaises(ValueError):
            open_envelope({**contract_env, "priority": 2})

    def test_delivery_rules_lot_choice_no_stock_and_linked_sos(self):
        admin_tok = self._login("admin@nidaa.dz", "adminpass123")
        coord_tok = self._login("coord@nidaa.dz", "coordpass123")
        assoc_tok = self._login("assoc@nidaa.dz", "assocpass123")

        # Two volunteers of association 1; vol B is not the assigned one.
        for email in ("vola@nidaa.dz", "volb@nidaa.dz"):
            code, _ = request("POST", "/api/v1/users", token=admin_tok, body={
                "email": email, "full_name": "Vol " + email[:4], "password": "volpassword",
                "role": "VOLUNTEER", "skill": "MEDICAL", "association_id": self.assoc1_id,
                "lat": 36.7, "lon": 3.1, "verified": True,
            })
            self.assertEqual(code, 201)
        vola_tok = self._login("vola@nidaa.dz", "volpassword")
        volb_tok = self._login("volb@nidaa.dz", "volpassword")
        code, users = request("GET", "/api/v1/users", token=admin_tok)
        vola_id = next(u["id"] for u in users if u["email"] == "vola@nidaa.dz")

        # A lot with no expiry (blankets) and a short water lot
        code, blankets = request("POST", "/api/v1/inventory", token=assoc_tok, body={
            "category": "SHL", "item_name": "Blanket", "quantity": 20, "expiry_date": None})
        self.assertEqual(code, 201, blankets)
        code, water = request("POST", "/api/v1/inventory", token=assoc_tok, body={
            "category": "WAT", "item_name": "Water 1.5L", "quantity": 3,
            "expiry_date": (date.today() + timedelta(days=90)).isoformat()})
        self.assertEqual(code, 201)

        # A volunteer reads only their own association's lots
        code, lots = request("GET", "/api/v1/inventory", token=vola_tok)
        self.assertEqual(code, 200, lots)
        self.assertTrue(lots and all(l["is_own"] for l in lots))
        self.assertIn(None, [l["expiry_date"] for l in lots])

        # Not enough stock -> 409 INSUFFICIENT_STOCK, nothing recorded
        code, err = request("POST", "/api/v1/aid/deliver", token=vola_tok, body={
            "hh_token": "hh_rules_family_01", "category": "WAT", "quantity": 5})
        self.assertEqual(code, 409, err)
        self.assertEqual(err["detail"]["code"], "INSUFFICIENT_STOCK")

        # Chosen lot is used; remaining quantity comes back
        code, ok = request("POST", "/api/v1/aid/deliver", token=vola_tok, body={
            "hh_token": "hh_rules_family_01", "category": "SHL", "quantity": 2,
            "inventory_item_id": blankets["id"]})
        self.assertEqual(code, 200, ok)
        self.assertEqual(ok["remaining_quantity"], 18)

        # Delivery without stock (rescue) takes nothing
        code, ok = request("POST", "/api/v1/aid/deliver", token=vola_tok, body={
            "hh_token": "hh_rules_family_02", "category": "WAT", "quantity": 50, "use_stock": False})
        self.assertEqual(code, 200, ok)
        code, lots = request("GET", "/api/v1/inventory", token=assoc_tok)
        self.assertEqual(next(l for l in lots if l["id"] == water["id"])["quantity"], 3)

        # Linked SOS: wrong household -> 422, other volunteer -> 403, unassigned OPEN -> 403, assignee -> 200
        msg_id = "770e8400e29b41d4a716446655440000"
        env = self._seal_envelope(msg_id, {
            "id": msg_id, "p": 1, "exp": 1797113400, "cat": "MED", "sev": 3,
            "lat": 36.7, "lon": 3.1, "acc": 10, "age": 2, "n": 2, "cnd": "INJURED",
            "nt": "", "hh": "hh_rules_family_03"})
        code, _ = request("POST", "/api/v1/mesh/sync", body={"envelopes": [env], "since": 0})
        self.assertEqual(code, 200)
        code, one = request("GET", f"/api/v1/requests/{msg_id}", token=coord_tok)
        self.assertEqual(code, 200)
        self.assertTrue(one["created_at"].startswith("2026-12-10T22:10"))  # expiry - 48 h
        # Cannot close an OPEN (unassigned) SOS
        body = {"category": "SHL", "quantity": 1, "request_id": msg_id, "use_stock": False}
        code, err = request("POST", "/api/v1/aid/deliver", token=vola_tok,
                            body={**body, "hh_token": "hh_rules_family_03"})
        self.assertEqual(code, 403, err)
        code, _ = request("PATCH", f"/api/v1/requests/{msg_id}/assign", token=coord_tok,
                          body={"assigned_user_id": vola_id})
        self.assertEqual(code, 200)
        code, err = request("POST", "/api/v1/aid/deliver", token=vola_tok,
                            body={**body, "hh_token": "hh_rules_family_01"})
        self.assertEqual(code, 422, err)
        code, err = request("POST", "/api/v1/aid/deliver", token=volb_tok,
                            body={**body, "hh_token": "hh_rules_family_03"})
        self.assertEqual(code, 403, err)
        code, ok = request("POST", "/api/v1/aid/deliver", token=vola_tok,
                           body={**body, "hh_token": "hh_rules_family_03"})
        self.assertEqual(code, 200, ok)
        self.assertEqual(ok["receipt"]["st"], "DELIVERED")


if __name__ == "__main__":
    unittest.main()
