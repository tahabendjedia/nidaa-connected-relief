from datetime import date, timedelta

from fastapi import HTTPException
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.modules.inventory import repository
from app.modules.inventory.model import InventoryItem
from app.modules.inventory.schema import InventoryCreateIn, InventoryUpdateIn
from app.modules.users.model import User


def _require_item_for_write(
    db: Session, item_id: int, user: User, action: str
) -> InventoryItem:
    item = repository.get_by_id(db, item_id)
    if not item:
        raise HTTPException(status_code=404, detail="Item not found")
    if user.role == "ASSOCIATION" and item.association_id != user.association_id:
        raise HTTPException(
            status_code=403, detail=f"Cannot {action} another association's stock"
        )
    return item


def list_inventory(db: Session, user: User) -> list[dict]:
    today = date.today()
    soon_cutoff = today + timedelta(days=30)
    rows = repository.list_with_associations(db)

    result = []
    for item, assoc in rows:
        is_expiring_soon = item.expiry_date is not None and item.expiry_date <= soon_cutoff
        is_own = user.association_id == item.association_id
        # Other associations only see items flagged as Transferable Surplus (<30d)
        if user.role == "ASSOCIATION" and not is_own and not is_expiring_soon:
            continue
        # A volunteer sees only their own association's lots (delivery form)
        if user.role == "VOLUNTEER" and not is_own:
            continue
        result.append(
            {
                "id": item.id,
                "association_id": item.association_id,
                "association_name": assoc.name,
                "category": item.category,
                "item_name": item.item_name,
                "quantity": item.quantity,
                "expiry_date": item.expiry_date.isoformat() if item.expiry_date else None,
                "is_low_stock": item.quantity < 10,
                "is_expiring_soon": is_expiring_soon,
                "is_own": is_own,
            }
        )
    return result


def create_inventory(
    db: Session, payload: InventoryCreateIn, user: User
) -> dict:
    if not user.association_id:
        raise HTTPException(status_code=400, detail="Association ID required")
    try:
        item = repository.create(
            db,
            association_id=user.association_id,
            category=payload.category,
            item_name=payload.item_name,
            quantity=payload.quantity,
            expiry_date=payload.expiry_date,
        )
    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(
            status_code=409,
            detail="Inventory batch with this item name and expiry date already exists",
        ) from exc
    return {"id": item.id, "item_name": item.item_name, "quantity": item.quantity}


def update_inventory(
    db: Session, item_id: int, payload: InventoryUpdateIn, user: User
) -> dict:
    item = _require_item_for_write(db, item_id, user, "edit")
    if payload.category is not None:
        item.category = payload.category
    if payload.item_name is not None:
        item.item_name = payload.item_name.strip()
    if payload.quantity is not None:
        item.quantity = payload.quantity
    if "expiry_date" in payload.model_fields_set:
        item.expiry_date = payload.expiry_date
    try:
        db.commit()
    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(
            status_code=409,
            detail="Inventory batch with this item name and expiry date already exists",
        ) from exc
    return {
        "id": item.id,
        "category": item.category,
        "item_name": item.item_name,
        "quantity": item.quantity,
        "expiry_date": item.expiry_date.isoformat() if item.expiry_date else None,
    }


def delete_inventory(db: Session, item_id: int, user: User) -> None:
    item = _require_item_for_write(db, item_id, user, "delete")
    repository.delete(db, item)
