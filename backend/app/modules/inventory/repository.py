from datetime import date

from sqlalchemy import or_

from sqlalchemy.orm import Session

from app.modules.associations.model import Association
from app.modules.inventory.model import InventoryItem


def list_with_associations(db: Session) -> list[tuple[InventoryItem, Association]]:
    return (
        db.query(InventoryItem, Association)
        .join(Association, InventoryItem.association_id == Association.id)
        .order_by(InventoryItem.expiry_date.asc().nulls_last(), InventoryItem.id.asc())
        .all()
    )


def list_available_for_category(
    db: Session, category: str, today: date
) -> list[tuple[InventoryItem, Association]]:
    return (
        db.query(InventoryItem, Association)
        .join(Association, InventoryItem.association_id == Association.id)
        .filter(
            InventoryItem.category == category,
            InventoryItem.quantity > 0,
            or_(InventoryItem.expiry_date.is_(None), InventoryItem.expiry_date >= today),
        )
        .all()
    )


def find_earliest_available(
    db: Session, association_id: int, category: str, today: date
) -> InventoryItem | None:
    return (
        db.query(InventoryItem)
        .filter(
            InventoryItem.association_id == association_id,
            InventoryItem.category == category,
            InventoryItem.quantity > 0,
            or_(InventoryItem.expiry_date.is_(None), InventoryItem.expiry_date >= today),
        )
        .order_by(InventoryItem.expiry_date.asc().nulls_last(), InventoryItem.id.asc())
        .first()
    )


def list_available_for_association(
    db: Session, association_id: int, category: str, today: date
) -> list[InventoryItem]:
    return (
        db.query(InventoryItem)
        .filter(
            InventoryItem.association_id == association_id,
            InventoryItem.category == category,
            InventoryItem.quantity > 0,
            or_(InventoryItem.expiry_date.is_(None), InventoryItem.expiry_date >= today),
        )
        .order_by(InventoryItem.expiry_date.asc().nulls_last(), InventoryItem.id.asc())
        .all()
    )


def get_by_id(db: Session, item_id: int) -> InventoryItem | None:
    return db.get(InventoryItem, item_id)


def create(
    db: Session,
    association_id: int,
    category: str,
    item_name: str,
    quantity: int,
    expiry_date: date | None,
) -> InventoryItem:
    item = InventoryItem(
        association_id=association_id,
        category=category,
        item_name=item_name,
        quantity=quantity,
        expiry_date=expiry_date,
    )
    db.add(item)
    db.commit()
    db.refresh(item)
    return item


def delete(db: Session, item: InventoryItem) -> None:
    db.delete(item)
    db.commit()


def count_expiring(db: Session, cutoff: date) -> int:
    return (
        db.query(InventoryItem)
        .filter(
            InventoryItem.quantity > 0,
            InventoryItem.expiry_date.is_not(None),
            InventoryItem.expiry_date <= cutoff,
        )
        .count()
    )
