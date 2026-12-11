from sqlalchemy.orm import Session

from app.modules.associations.model import Association
from app.modules.associations.schema import AssociationCreateIn


def list_all(db: Session) -> list[Association]:
    return db.query(Association).order_by(Association.id.asc()).all()


def get_by_id(db: Session, association_id: int) -> Association | None:
    return db.get(Association, association_id)


def create(db: Session, payload: AssociationCreateIn) -> Association:
    assoc = Association(**payload.model_dump(), verified=True)
    db.add(assoc)
    db.commit()
    db.refresh(assoc)
    return assoc


def delete(db: Session, assoc: Association) -> None:
    db.delete(assoc)
    db.commit()
