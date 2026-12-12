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

    # Linked SOS: must exist, not be delivered, belong to this family, and be
    # assigned to the caller (volunteer) or caller's association.
    req = None
    if payload.request_id is not None:
        req = sos_repository.get_by_message_id(db, payload.request_id)
        if not req:
            raise HTTPException(status_code=404, detail="Request not found")
        if req.status == "DELIVERED":
            raise HTTPException(status_code=400, detail="Request already delivered")
        if user.role == "VOLUNTEER" and req.assigned_user_id != user.id:
            raise HTTPException(
                status_code=403, detail="This SOS is assigned to another volunteer"
            )
        if (
            user.role == "ASSOCIATION"
            and req.assigned_association_id != user.association_id
        ):
            raise HTTPException(
                status_code=403, detail="This SOS is assigned to another association"
            )
        existing_hh = family_repository.get_by_token_hash(db, t_hash)
        if not existing_hh or req.household_id != existing_hh.id:
            raise HTTPException(
                status_code=422,
                detail={
                    "code": "HOUSEHOLD_MISMATCH",
                    "message": "This SOS belongs to another household.",
                },
            )
        hh = existing_hh
    else:
        hh = family_repository.get_or_create_household(db, t_hash, members_count=1)

    # Stock to take: one chosen lot, or the earliest-expiring lots (FEFO).
    today = date.today()
    lots = []
    available = 0
    if payload.use_stock:
        if payload.inventory_item_id is not None:
            lot = inventory_repository.get_by_id(db, payload.inventory_item_id)
            if not lot or lot.association_id != user.association_id:
                raise HTTPException(
                    status_code=404, detail="Lot not found in your association"
                )
            if lot.category != payload.category:
                raise HTTPException(
                    status_code=422, detail="Lot category does not match"
                )
            if lot.expiry_date is not None and lot.expiry_date < today:
                raise HTTPException(status_code=422, detail="Lot is expired")
            lots = [lot]
        else:
            lots = inventory_repository.list_available_for_association(
                db, user.association_id, payload.category, today
            )
        available = sum(lot_item.quantity for lot_item in lots)
        if available < payload.quantity:
            raise HTTPException(
                status_code=409,
                detail={
                    "code": "INSUFFICIENT_STOCK",
                    "message": f"Only {available} left in stock.",
                    "available": available,
                },
            )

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

    delivery = repository.create_delivery(
        db,
        household_id=hh.id,
        association_id=user.association_id,
        volunteer_id=user.id,
        request_id=payload.request_id,
        category=payload.category,
        quantity=payload.quantity,
    )
    remaining = payload.quantity if payload.use_stock else 0
    for stock in lots:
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
        "remaining_quantity": (available - payload.quantity) if payload.use_stock else None,
        "receipt": receipt_out,
    }
