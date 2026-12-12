"""Fake test accounts, plus optional sample stock, households and SOS.

    python -m app.seed            # 2 associations + 7 accounts only (skips if already seeded)
    python -m app.seed --demo     # also sample stock, households and SOS
    python -m app.seed --reset    # empty every table first, then seed
    python -m app.seed --create   # also create the tables (local SQLite only;
                                  # with Postgres run `alembic upgrade head`)

Everything here is invented (agent/backend.md, "Seed data"). All accounts use
the password Nidaa-Demo-2026.
"""

import sys
from datetime import UTC, date, datetime, timedelta

from app.core.auth import hash_password
from app.crypto import hash_household_token
from app.db.base import Base
from app.db.session import SessionLocal, engine
from app.modules.aid.model import AidDelivery
from app.modules.associations.model import Association
from app.modules.families.model import Household
from app.modules.inventory.model import InventoryItem
from app.modules.sos.model import Request
from app.modules.users.model import User

PASSWORD = "Nidaa-Demo-2026"

# Fake household tokens (32 hex, like the phone makes). The first one already
# received WATER from Nour 2 days ago: a WATER delivery shows the warning.
HOUSEHOLDS = [
    ("9b1deb4d3b7d4bad9bdd2b0d7b3dcb6d", "Boumerdès", 5),
    ("1c6f0a2e8d4b4f7a9e3c5b7d1f2a4c6e", "Bab Ezzouar", 3),
    ("2d7a1b3f9e5c4a8b0f4d6c8e2a3b5d7f", "Zemmouri", 6),
    ("3e8b2c4a0f6d4b9c1a5e7d9f3b4c6e8a", "Dellys", 2),
    ("4f9c3d5b1a7e4c0d2b6f8e0a4c5d7f9b", "Bordj Menaïel", 4),
]


def _wipe(db) -> None:
    for model in (AidDelivery, Request, InventoryItem, Household, User, Association):
        db.query(model).delete()
    try:
        from app.modules.receipts.model import Receipt

        db.query(Receipt).delete()
    except Exception:  # noqa: BLE001 - receipts table may not exist yet
        pass
    db.commit()


def seed(db, demo: bool = False) -> None:
    if db.query(User).filter(User.email == "admin@nidaa.test").first():
        print("Already seeded (admin@nidaa.test exists). Use --reset to start over.")
        return

    nour = Association(name="Association Test Nour", wilaya="Alger", lat=36.75, lon=3.06, verified=True)
    rahma = Association(name="Association Test Rahma", wilaya="Boumerdès", lat=36.76, lon=3.47, verified=True)
    db.add_all([nour, rahma])
    db.flush()

    pw = hash_password(PASSWORD)

    def user(email, name, role, assoc=None, skill="GENERAL", lat=None, lon=None, verified=True):
        u = User(
            email=email, full_name=name, password_hash=pw, role=role, skill=skill,
            association_id=assoc.id if assoc else None, lat=lat, lon=lon, verified=verified,
        )
        db.add(u)
        return u

    user("admin@nidaa.test", "مدير المنصّة", "ADMIN")
    user("coord@nidaa.test", "منسّق العمليات", "COORDINATOR")
    user("nour@nidaa.test", "جمعية نور", "ASSOCIATION", nour)
    user("rahma@nidaa.test", "جمعية رحمة", "ASSOCIATION", rahma)
    vol_med = user("vol.med@nidaa.test", "أمين (طبّي)", "VOLUNTEER", nour, "MEDICAL", 36.74, 3.40)
    user("vol.log@nidaa.test", "سارة (لوجستيك)", "VOLUNTEER", rahma, "LOGISTICS", 36.77, 3.45)
    user("vol.new@nidaa.test", "ياسين (جديد)", "VOLUNTEER", nour, "GENERAL", 36.75, 3.10, verified=False)
    db.flush()

    if not demo:
        # Accounts only: real stock, families and SOS come from the associations and the phones.
        db.commit()
        print(f"Seeded: 2 associations, 7 accounts (password {PASSWORD}). "
              "No stock, families or SOS; add --demo for sample data.")
        return

    # --- Sample data below is set aside: loaded only with --demo. ---

    today = date.today()
    d = lambda days: today + timedelta(days=days)  # noqa: E731
    lots = [
        # Nour
        (nour, "MED", "علبة إسعافات أولية", 40, d(200)),
        (nour, "MED", "باراسيتامول 500 ملغ", 8, d(20)),       # low + expiring
        (nour, "WAT", "ماء 1.5 لتر", 120, d(25)),             # expiring
        (nour, "WAT", "ماء 5 لتر", 30, d(300)),
        (nour, "FOD", "طرد غذائي", 25, d(90)),
        (nour, "FOD", "حليب أطفال", 12, d(-3)),               # expired
        (nour, "SHL", "بطانية", 60, None),                    # no expiry
        # Rahma
        (rahma, "MED", "ضمادات", 50, d(400)),
        (rahma, "WAT", "ماء 1.5 لتر", 80, d(150)),
        (rahma, "FOD", "طرد غذائي", 9, d(12)),                # low + expiring
        (rahma, "FOD", "تمر", 20, d(-10)),                    # expired
        (rahma, "SHL", "خيمة عائلية", 6, None),               # low, no expiry
    ]
    for assoc, cat, name, qty, exp in lots:
        db.add(InventoryItem(association_id=assoc.id, category=cat, item_name=name, quantity=qty, expiry_date=exp))

    homes = []
    for token, commune, members in HOUSEHOLDS:
        h = Household(token_hash=hash_household_token(token), commune=commune, members_count=members)
        db.add(h)
        homes.append(h)
    db.flush()

    now = datetime.now(UTC)
    db.add(AidDelivery(
        household_id=homes[0].id, association_id=nour.id, volunteer_id=vol_med.id,
        category="WAT", quantity=6, delivered_at=now - timedelta(days=2),
    ))

    sos = [
        # (home, cat, priority, severity, lat, lon, people, condition, note, hops, minutes ago)
        (0, "MED", 1, 3, 36.7590, 3.4770, 5, "TRAPPED", "تحت أنقاض عمارة، طفل مصاب", 3, 12),
        (1, "MED", 1, 3, 36.7210, 3.1850, 3, "INJURED", "مسنّ مريض بالسكري", 1, 25),
        (2, "WAT", 2, 2, 36.7920, 3.5600, 6, "NEED_HELP", "", 4, 40),
        (3, "FOD", 2, 2, 36.9120, 3.9140, 2, "NEED_HELP", "لا طعام منذ يومين", 2, 65),
        (4, "SHL", 3, 1, 36.7310, 3.7230, 4, "NEED_HELP", "المنزل متصدّع", 0, 90),
        (2, "MED", 3, 1, 36.7935, 3.5620, 1, "INJURED", "جرح خفيف", 1, 120),
    ]
    for i, (hi, cat, p, sev, lat, lon, n, cnd, note, hops, ago) in enumerate(sos):
        t = now - timedelta(minutes=ago)
        db.add(Request(
            message_id=f"5eed{i:028x}", household_id=homes[hi].id, kind="SOS", category=cat,
            priority=p, severity=sev, lat=lat, lon=lon, accuracy=15, fix_age_s=20,
            people_count=n, condition=cnd, note=note, hops=hops, status="OPEN",
            created_at=t - timedelta(minutes=hops * 5), received_at=t,
        ))
    db.commit()
    print(f"Seeded: 2 associations, 7 accounts (password {PASSWORD}), {len(lots)} lots, "
          f"{len(homes)} households, {len(sos)} SOS.")
    print(f"Duplicate demo: household token {HOUSEHOLDS[0][0]} got WATER from Nour 2 days ago.")


def main() -> None:
    if "--create" in sys.argv:
        Base.metadata.create_all(engine)
    with SessionLocal() as db:
        if "--reset" in sys.argv:
            _wipe(db)
        seed(db, demo="--demo" in sys.argv)


if __name__ == "__main__":
    main()
