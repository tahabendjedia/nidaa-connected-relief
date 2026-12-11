from datetime import datetime

from sqlalchemy import func
from sqlalchemy.orm import Session

from app.modules.aid.model import AidDelivery


def get_recent_delivery(
    db: Session, household_id: int, category: str, cutoff: datetime
) -> AidDelivery | None:
    return (
        db.query(AidDelivery)
        .filter(
            AidDelivery.household_id == household_id,
            AidDelivery.category == category,
            AidDelivery.delivered_at >= cutoff,
        )
        .order_by(AidDelivery.delivered_at.desc())
        .first()
    )


def create_delivery(
    db: Session,
    household_id: int,
    association_id: int,
    volunteer_id: int,
    request_id: str | None,
    category: str,
    quantity: int,
) -> AidDelivery:
    delivery = AidDelivery(
        household_id=household_id,
        association_id=association_id,
        volunteer_id=volunteer_id,
        request_id=request_id,
        category=category,
        quantity=quantity,
    )
    db.add(delivery)
    return delivery


def count_distinct_households_served(db: Session) -> int:
    count = db.query(func.count(func.distinct(AidDelivery.household_id))).scalar()
    return int(count or 0)
