"""Idempotent database seed for Nidaa demo accounts, stock, households, and SOS."""

import sys
from datetime import UTC, date, datetime, timedelta
from pathlib import Path

BACKEND_DIR = Path(__file__).resolve().parents[1]
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

from dotenv import load_dotenv

load_dotenv(BACKEND_DIR / ".env")

from app.core.auth import hash_password
from app.core.config import settings
from app.crypto import hash_household_token, sign_receipt
from app.db.session import SessionLocal
from app.modules.aid.model import AidDelivery
from app.modules.associations.model import Association
from app.modules.families.model import Household
from app.modules.inventory.model import InventoryItem
from app.modules.receipts.model import Receipt
from app.modules.sos.model import Request
from app.modules.users.model import User

DEMO_PASSWORD = "Nidaa-Demo-2026"


def _get_or_create_association(
    db, *, name: str, wilaya: str, lat: float, lon: float, verified: bool = True
) -> Association:
    assoc = (
        db.query(Association)
        .filter(Association.name == name, Association.wilaya == wilaya)
        .first()
    )
    if assoc:
        return assoc
    assoc = Association(
        name=name, wilaya=wilaya, lat=lat, lon=lon, verified=verified
    )
    db.add(assoc)
    db.flush()
    return assoc


def _get_or_create_user(
    db,
    *,
    email: str,
    full_name: str,
    role: str,
    skill: str = "GENERAL",
    association_id: int | None = None,
    lat: float | None = None,
    lon: float | None = None,
    verified: bool = True,
) -> User:
    user = db.query(User).filter(User.email == email).first()
    if user:
        return user
    user = User(
        email=email,
        full_name=full_name,
        password_hash=hash_password(DEMO_PASSWORD),
        role=role,
        skill=skill,
        association_id=association_id,
        lat=lat,
        lon=lon,
        verified=verified,
    )
    db.add(user)
    db.flush()
    return user


def _get_or_create_household(
    db, *, raw_token: str, commune: str, members_count: int
) -> Household:
    token_hash = hash_household_token(raw_token)
    hh = db.query(Household).filter(Household.token_hash == token_hash).first()
    if hh:
        return hh
    hh = Household(
        token_hash=token_hash,
        commune=commune,
        members_count=members_count,
    )
    db.add(hh)
    db.flush()
    return hh


def _ensure_receipt(db, message_id: str, receipt_status: str) -> None:
    existing = (
        db.query(Receipt)
        .filter(
            Receipt.message_id == message_id,
            Receipt.status == receipt_status,
        )
        .first()
    )
    if existing:
        return
    if not settings.platform_sign_private_key_b64:
        return
    rcpt = sign_receipt(message_id, receipt_status)
    signed_at = rcpt["signed_at"] if "signed_at" in rcpt else rcpt["ts"]
    db.add(
        Receipt(
            message_id=message_id,
            status=receipt_status,
            signed_at=signed_at,
            signature=rcpt["sig"],
        )
    )


def seed() -> None:
    today = date.today()
    now = datetime.now(UTC)

    with SessionLocal() as db:
        nour = _get_or_create_association(
            db,
            name="جمعية نور الخيرية",
            wilaya="بومرداس",
            lat=36.7606,
            lon=3.4772,
            verified=True,
        )
        rahma = _get_or_create_association(
            db,
            name="جمعية الرحمة",
            wilaya="الجزائر",
            lat=36.7372,
            lon=3.0865,
            verified=True,
        )

        _get_or_create_user(
            db,
            email="admin@nidaa.test",
            full_name="مدير المنصة",
            role="ADMIN",
            verified=True,
        )
        _get_or_create_user(
            db,
            email="coord@nidaa.test",
            full_name="منسّق العمليات",
            role="COORDINATOR",
            verified=True,
        )
        _get_or_create_user(
            db,
            email="nour@nidaa.test",
            full_name="جمعية نور الخيرية",
            role="ASSOCIATION",
            association_id=nour.id,
            verified=True,
        )
        _get_or_create_user(
            db,
            email="rahma@nidaa.test",
            full_name="جمعية الرحمة",
            role="ASSOCIATION",
            association_id=rahma.id,
            verified=True,
        )
        vol_med = _get_or_create_user(
            db,
            email="vol.med@nidaa.test",
            full_name="د. أمينة ب.",
            role="VOLUNTEER",
            skill="MEDICAL",
            association_id=nour.id,
            lat=36.7581,
            lon=3.4705,
            verified=True,
        )
        vol_log = _get_or_create_user(
            db,
            email="vol.log@nidaa.test",
            full_name="كريم س.",
            role="VOLUNTEER",
            skill="LOGISTICS",
            association_id=rahma.id,
            lat=36.7441,
            lon=3.4402,
            verified=True,
        )
        _get_or_create_user(
            db,
            email="vol.new@nidaa.test",
            full_name="ليلى م.",
            role="VOLUNTEER",
            skill="GENERAL",
            association_id=nour.id,
            lat=36.7652,
            lon=3.4911,
            verified=False,
        )

        lots = [
            (nour.id, "MED", "باراسيتامول 500 ملغ", 40, today - timedelta(days=6)),
            (nour.id, "MED", "ضمادات معقّمة", 6, today + timedelta(days=95)),
            (nour.id, "FOD", "حليب أطفال مجفّف", 18, today + timedelta(days=18)),
            (nour.id, "WAT", "مياه معدنية 1.5 ل", 240, today + timedelta(days=200)),
            (nour.id, "SHL", "بطانيات صوفية", 85, today + timedelta(days=365)),
            (rahma.id, "WAT", "مياه معدنية 0.5 ل", 320, today + timedelta(days=12)),
            (rahma.id, "MED", "حقيبة إسعافات أولية", 9, today + timedelta(days=140)),
            (rahma.id, "FOD", "معلّبات عدس", 75, today + timedelta(days=27)),
            (rahma.id, "SHL", "خيمة عائلية", 12, today + timedelta(days=365)),
        ]
        for assoc_id, cat, item_name, qty, exp_date in lots:
            exists = (
                db.query(InventoryItem)
                .filter(
                    InventoryItem.association_id == assoc_id,
                    InventoryItem.item_name == item_name,
                )
                .first()
            )
            if not exists:
                db.add(
                    InventoryItem(
                        association_id=assoc_id,
                        category=cat,
                        item_name=item_name,
                        quantity=qty,
                        expiry_date=exp_date,
                    )
                )

        hh_dup = _get_or_create_household(
            db,
            raw_token="9b1deb4d-3b7d-4bad-9bdd-2b0d7b3dcb6d",
            commune="الثنية",
            members_count=4,
        )
        hh_1 = _get_or_create_household(
            db,
            raw_token="7f3a9c1d-2b4e-4f6a-8c1d-3e5f7a9b0c11",
            commune="بومرداس",
            members_count=4,
        )
        hh_2 = _get_or_create_household(
            db,
            raw_token="21c9e5a7-6b3d-4c8e-9f1a-2b4c6d8e0f22",
            commune="قورصو",
            members_count=5,
        )
        hh_3 = _get_or_create_household(
            db,
            raw_token="4a8e2c10-1b2c-4d3e-8f5a-6b7c8d9e0f33",
            commune="زموري",
            members_count=6,
        )
        hh_4 = _get_or_create_household(
            db,
            raw_token="8c1d2e3f-4a5b-4c6d-9e7f-0a1b2c3d4e44",
            commune="بومرداس",
            members_count=2,
        )

        sos_rows = [
            {
                "message_id": "3f6a1c2e-8b4d-4e21-9a77-0c5d2e1f9a01",
                "household_id": hh_1.id,
                "category": "MED",
                "priority": 1,
                "severity": 3,
                "lat": 36.7642,
                "lon": 3.4688,
                "accuracy": 12,
                "fix_age_s": 120,
                "people_count": 4,
                "condition": "INJURED",
                "note": "قرب المسجد، مسنّ مصاب بالسكري",
                "hops": 3,
                "status": "OPEN",
                "assigned_user_id": None,
                "assigned_association_id": None,
                "mins_ago": 4,
            },
            {
                "message_id": "9d2b7e4f-1a3c-4b5d-8e6f-7a8b9c0d1e02",
                "household_id": hh_4.id,
                "category": "TRAPPED",
                "priority": 1,
                "severity": 3,
                "lat": 36.7466,
                "lon": 3.4321,
                "accuracy": 18,
                "fix_age_s": 40,
                "people_count": 2,
                "condition": "TRAPPED",
                "note": "الطابق الثاني، الدرج منهار",
                "hops": 1,
                "status": "OPEN",
                "assigned_user_id": None,
                "assigned_association_id": None,
                "mins_ago": 9,
            },
            {
                "message_id": "a1b2c3d4-e5f6-4a7b-8c9d-0e1f2a3b4c03",
                "household_id": hh_3.id,
                "category": "WAT",
                "priority": 2,
                "severity": 2,
                "lat": 36.7795,
                "lon": 3.5604,
                "accuracy": 25,
                "fix_age_s": 180,
                "people_count": 6,
                "condition": "NEED_HELP",
                "note": "نقص مياه الشرب",
                "hops": 4,
                "status": "OPEN",
                "assigned_user_id": None,
                "assigned_association_id": None,
                "mins_ago": 15,
            },
            {
                "message_id": "b2c3d4e5-f6a7-4b8c-9d0e-1f2a3b4c5d04",
                "household_id": hh_2.id,
                "category": "FOD",
                "priority": 2,
                "severity": 2,
                "lat": 36.7349,
                "lon": 3.5157,
                "accuracy": 10,
                "fix_age_s": 10,
                "people_count": 5,
                "condition": "NEED_HELP",
                "note": "أطفال صغار",
                "hops": 0,
                "status": "ASSIGNED",
                "assigned_user_id": vol_log.id,
                "assigned_association_id": rahma.id,
                "mins_ago": 22,
            },
            {
                "message_id": "c3d4e5f6-a7b8-4c9d-0e1f-2a3b4c5d6e05",
                "household_id": hh_1.id,
                "category": "SHL",
                "priority": 3,
                "severity": 1,
                "lat": 36.7581,
                "lon": 3.4842,
                "accuracy": 20,
                "fix_age_s": 90,
                "people_count": 3,
                "condition": "NEED_HELP",
                "note": "",
                "hops": 2,
                "status": "OPEN",
                "assigned_user_id": None,
                "assigned_association_id": None,
                "mins_ago": 38,
            },
            {
                "message_id": "d4e5f6a7-b8c9-4d0e-1f2a-3b4c5d6e7f06",
                "household_id": hh_dup.id,
                "category": "MED",
                "priority": 2,
                "severity": 2,
                "lat": 36.7492,
                "lon": 3.4436,
                "accuracy": 14,
                "fix_age_s": 35,
                "people_count": 4,
                "condition": "ILL",
                "note": "حمّى عند طفل",
                "hops": 1,
                "status": "ASSIGNED",
                "assigned_user_id": vol_med.id,
                "assigned_association_id": nour.id,
                "mins_ago": 62,
            },
        ]

        for row in sos_rows:
            mins = row.pop("mins_ago")
            if not db.get(Request, row["message_id"]):
                ts = now - timedelta(minutes=mins)
                db.add(
                    Request(
                        **row,
                        kind="SOS",
                        created_at=ts - timedelta(minutes=6),
                        received_at=ts,
                    )
                )
        db.flush()

        for row in sos_rows:
            _ensure_receipt(db, row["message_id"], "RECEIVED")
            if row["status"] == "ASSIGNED":
                _ensure_receipt(db, row["message_id"], "ASSIGNED")

        # Existing WAT delivery 2 days ago from Rahma -> triggers 7-day duplicate warning for Nour/vol.med
        existing_delivery = (
            db.query(AidDelivery)
            .filter(
                AidDelivery.household_id == hh_dup.id,
                AidDelivery.category == "WAT",
            )
            .first()
        )
        if not existing_delivery:
            db.add(
                AidDelivery(
                    household_id=hh_dup.id,
                    association_id=rahma.id,
                    volunteer_id=vol_log.id,
                    request_id=None,
                    category="WAT",
                    quantity=4,
                    delivered_at=now - timedelta(days=2),
                )
            )

        db.commit()
    print("Seed completed successfully (password for all accounts: Nidaa-Demo-2026).")


if __name__ == "__main__":
    seed()
