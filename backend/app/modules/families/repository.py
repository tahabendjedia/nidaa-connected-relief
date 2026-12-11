from datetime import datetime

from sqlalchemy import func
from sqlalchemy.orm import Session

from app.db.utils import insert_ignore
from app.modules.aid.model import AidDelivery
from app.modules.families.model import Household


def get_or_create_household(
    db: Session, token_hash: str, members_count: int = 1
) -> Household:
    insert_ignore(
        db,
        Household,
        {"token_hash": token_hash, "members_count": members_count},
        index_elements=["token_hash"],
    )
    return db.query(Household).filter(Household.token_hash == token_hash).one()


def get_by_token_hash(db: Session, token_hash: str) -> Household | None:
    return db.query(Household).filter(Household.token_hash == token_hash).first()


def get_by_id(db: Session, household_id: int) -> Household | None:
    return db.get(Household, household_id)


def list_deliveries(
    db: Session, household_id: int, since: datetime | None = None
) -> list[AidDelivery]:
    query = db.query(AidDelivery).filter(AidDelivery.household_id == household_id)
    if since is not None:
        query = query.filter(AidDelivery.delivered_at >= since)
    return query.order_by(AidDelivery.delivered_at.desc()).all()


def sum_duplicate_blocks(db: Session) -> int:
    total = db.query(func.coalesce(func.sum(Household.duplicate_blocks), 0)).scalar()
    return int(total or 0)
