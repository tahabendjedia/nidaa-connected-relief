from datetime import UTC, datetime, timedelta

from fastapi import HTTPException
from sqlalchemy.orm import Session

from app.crypto import hash_household_token
from app.db.base import ensure_utc
from app.modules.families import repository


def lookup_household_qr(db: Session, hh_token: str) -> dict:
    t_hash = hash_household_token(hh_token)
    hh = repository.get_by_token_hash(db, t_hash)
    if not hh:
        raise HTTPException(status_code=404, detail="Household QR not registered yet")

    cutoff = datetime.now(UTC) - timedelta(days=7)
    recent = repository.list_deliveries(db, hh.id, since=cutoff)
    # Need-to-know only: category + timestamp, never private notes of other NGOs
    return {
        "household_id": hh.id,
        "members_count": hh.members_count,
        "recent_7d_aid": [
            {"category": d.category, "delivered_at": d.delivered_at.isoformat()}
            for d in recent
        ],
    }


def get_household_history(db: Session, household_id: int, role: str) -> dict:
    hh = repository.get_by_id(db, household_id)
    if not hh:
        raise HTTPException(status_code=404, detail="Household not found")

    deliveries = repository.list_deliveries(db, hh.id)
    if role in ("ADMIN", "COORDINATOR"):
        return {
            "household_id": hh.id,
            "members_count": hh.members_count,
            "deliveries": [
                {
                    "id": d.id,
                    "category": d.category,
                    "quantity": d.quantity,
                    "association_id": d.association_id,
                    "volunteer_id": d.volunteer_id,
                    "delivered_at": d.delivered_at.isoformat(),
                }
                for d in deliveries
            ],
        }

    # Associations only see served-or-not within 7 days (privacy boundary)
    cutoff = datetime.now(UTC) - timedelta(days=7)
    served_cats = sorted(
        {d.category for d in deliveries if ensure_utc(d.delivered_at) >= cutoff}
    )
    return {"household_id": hh.id, "served_categories_7d": served_cats}
