from sqlalchemy.orm import Session

from app.crypto import sign_receipt
from app.modules.receipts import repository
from app.modules.receipts.model import Receipt


def ensure_receipt(db: Session, message_id: str, receipt_status: str) -> Receipt:
    rcpt = sign_receipt(message_id, receipt_status)
    signed_at = rcpt["signed_at"] if "signed_at" in rcpt else rcpt["ts"]
    return repository.upsert_receipt(
        db,
        message_id=message_id,
        receipt_status=receipt_status,
        signed_at=signed_at,
        signature=rcpt["sig"],
    )


def serialize_receipt(receipt: Receipt) -> dict:
    return {
        "k": "RCPT",
        "id": receipt.message_id,
        "st": receipt.status,
        "ts": receipt.signed_at,
        "sig": receipt.signature,
    }


def list_recent_serialized_receipts(
    db: Session, since: int, limit: int = 200
) -> list[dict]:
    return [
        serialize_receipt(r)
        for r in repository.list_recent_receipts(db, since=since, limit=limit)
    ]
