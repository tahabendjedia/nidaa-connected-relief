from fastapi import HTTPException
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.modules.associations import repository
from app.modules.associations.model import Association
from app.modules.associations.schema import AssociationCreateIn, AssociationUpdateIn


def _serialize_association(assoc: Association) -> dict:
    return {
        "id": assoc.id,
        "name": assoc.name,
        "wilaya": assoc.wilaya,
        "lat": assoc.lat,
        "lon": assoc.lon,
        "verified": assoc.verified,
    }


def list_associations(db: Session) -> list[dict]:
    return [_serialize_association(a) for a in repository.list_all(db)]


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


def update_association(
    db: Session, association_id: int, payload: AssociationUpdateIn
) -> dict:
    assoc = repository.get_by_id(db, association_id)
    if not assoc:
        raise HTTPException(status_code=404, detail="Association not found")

    if payload.name is not None:
        assoc.name = payload.name.strip()
    if payload.wilaya is not None:
        assoc.wilaya = payload.wilaya.strip()
    if payload.lat is not None:
        assoc.lat = payload.lat
    if payload.lon is not None:
        assoc.lon = payload.lon
    if payload.verified is not None:
        assoc.verified = payload.verified

    try:
        db.commit()
    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(
            status_code=409,
            detail="Association with this name and wilaya already exists",
        ) from exc
    db.refresh(assoc)
    return _serialize_association(assoc)


def delete_association(db: Session, association_id: int) -> None:
    assoc = repository.get_by_id(db, association_id)
    if not assoc:
        raise HTTPException(status_code=404, detail="Association not found")
    try:
        repository.delete(db, assoc)
    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(
            status_code=409,
            detail="Cannot delete association with linked records",
        ) from exc
