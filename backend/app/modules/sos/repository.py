from typing import Any

from sqlalchemy import func
from sqlalchemy.orm import Session

from app.db.utils import insert_ignore
from app.modules.sos.model import Request
from app.modules.users.model import User


def insert_request_ignore(db: Session, values: dict[str, Any]) -> None:
    insert_ignore(db, Request, values, index_elements=["message_id"])


def list_all_ordered(db: Session) -> list[Request]:
    return (
        db.query(Request)
        .order_by(Request.priority.asc(), Request.received_at.desc())
        .all()
    )


def list_assigned_to_user(db: Session, user_id: int) -> list[Request]:
    return (
        db.query(Request)
        .filter(Request.assigned_user_id == user_id)
        .order_by(Request.priority.asc(), Request.received_at.desc())
        .all()
    )


def get_by_message_id(db: Session, message_id: str) -> Request | None:
    return db.get(Request, message_id)


def list_verified_volunteers(db: Session) -> list[User]:
    return (
        db.query(User)
        .filter(
            User.role == "VOLUNTEER",
            User.verified.is_(True),
            User.lat.is_not(None),
            User.lon.is_not(None),
        )
        .all()
    )


def count_open(db: Session) -> int:
    return db.query(Request).filter(Request.status != "DELIVERED").count()


def count_relayed_and_avg_hops(db: Session) -> tuple[int, float]:
    offline_relayed = db.query(Request).filter(Request.hops > 0).count()
    avg_hops = (
        db.query(func.avg(Request.hops)).filter(Request.hops > 0).scalar() or 0.0
    )
    return offline_relayed, round(float(avg_hops), 1)
