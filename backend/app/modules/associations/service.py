from fastapi import HTTPException
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.modules.associations import repository
from app.modules.associations.schema import AssociationCreateIn


def list_associations(db: Session) -> list[dict]:
    rows = repository.list_all(db)
    return [
        {
            "id": a.id,
            "name": a.name,
            "wilaya": a.wilaya,
            "lat": a.lat,
            "lon": a.lon,
            "verified": a.verified,
        }
        for a in rows
    ]


def create_association(db: Session, payload: AssociationCreateIn) -> dict:
    try:
        assoc = repository.create(db, payload)
    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(
            status_code=409,
            detail="Association with this name and wilaya already exists",
        ) from exc
    return {"id": assoc.id, "name": assoc.name, "wilaya": assoc.wilaya}
