from sqlalchemy.orm import Session

from app.modules.associations.model import Association
from app.modules.associations.schema import AssociationCreateIn


def list_all(db: Session) -> list[Association]:
    return db.query(Association).order_by(Association.id.asc()).all()


def create(db: Session, payload: AssociationCreateIn) -> Association:
    assoc = Association(**payload.model_dump(), verified=True)
    db.add(assoc)
    db.commit()
    db.refresh(assoc)
    return assoc
