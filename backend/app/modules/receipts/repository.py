from sqlalchemy.orm import Session

from app.db.utils import insert_ignore
from app.modules.receipts.model import Receipt


def upsert_receipt(
    db: Session,
    message_id: str,
    receipt_status: str,
    signed_at: int,
    signature: str,
) -> Receipt:
    insert_ignore(
        db,
        Receipt,
        {
            "message_id": message_id,
            "status": receipt_status,
            "signed_at": signed_at,
            "signature": signature,
        },
        index_elements=["message_id", "status"],
    )
    db.flush()
    return (
        db.query(Receipt)
        .filter(Receipt.message_id == message_id, Receipt.status == receipt_status)
        .one()
    )


def list_recent_receipts(db: Session, since: int, limit: int = 200) -> list[Receipt]:
    return (
        db.query(Receipt)
        .filter(Receipt.signed_at >= since)
        .order_by(Receipt.signed_at.desc())
        .limit(limit)
        .all()
    )
