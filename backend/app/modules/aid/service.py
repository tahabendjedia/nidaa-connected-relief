from datetime import UTC, date, datetime, timedelta

from fastapi import HTTPException, status
from sqlalchemy.orm import Session

from app.crypto import hash_household_token
from app.db.base import ensure_utc
from app.modules.aid import repository
from app.modules.aid.schema import DeliverAidIn
from app.modules.families import repository as family_repository
from app.modules.inventory import repository as inventory_repository
from app.modules.receipts import service as receipt_service
from app.modules.sos import repository as sos_repository
from app.modules.users.model import User


def deliver_aid(db: Session, payload: DeliverAidIn, user: User) -> dict:
    if not user.association_id:
        raise HTTPException(
            status_code=400, detail="User must belong to an association"
        )

    t_hash = hash_household_token(payload.hh_token)
    hh = family_repository.get_or_create_household(db, t_hash, members_count=1)

    now = datetime.now(UTC)
    cutoff = now - timedelta(days=7)
    existing = repository.get_recent_delivery(db, hh.id, payload.category, cutoff)

    if existing and not payload.force_override:
        hh.duplicate_blocks += 1
        db.commit()
        hours_ago = max(
            1,
            int((now - ensure_utc(existing.delivered_at)).total_seconds() // 3600),
        )
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail={
                "code": "DUPLICATE_AID_7D",
                "message": f"Household already received {payload.category} {hours_ago}h ago.",
                "category": payload.category,
                "hours_ago": hours_ago,
            },
        )

    req = None
    if payload.request_id is not None:
        req = sos_repository.get_by_message_id(db, payload.request_id)
        if not req:
            raise HTTPException(status_code=404, detail="Request not found")

    delivery = repository.create_delivery(
        db,
        household_id=hh.id,
        association_id=user.association_id,
        volunteer_id=user.id,
        request_id=payload.request_id,
        category=payload.category,
        quantity=payload.quantity,
    )

    remaining = payload.quantity
    for stock in inventory_repository.list_available_for_association(
        db, user.association_id, payload.category, date.today()
    ):
        if remaining <= 0:
            break
        take = min(stock.quantity, remaining)
        stock.quantity -= take
        remaining -= take

    receipt_out = None
    if req:
        req.status = "DELIVERED"
        receipt_out = receipt_service.serialize_receipt(
            receipt_service.ensure_receipt(db, req.message_id, "DELIVERED")
        )

    db.commit()
    db.refresh(delivery)
    return {
        "delivery_id": delivery.id,
        "household_id": hh.id,
        "category": delivery.category,
        "receipt": receipt_out,
    }
