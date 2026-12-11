from typing import Annotated

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.core.auth import CurrentUser, require_roles
from app.db.session import get_db
from app.modules.associations import service
from app.modules.associations.schema import AssociationCreateIn, AssociationUpdateIn
from app.modules.users.model import User

router = APIRouter(prefix="/associations", tags=["associations"])


@router.get("")
def list_associations(
    user: CurrentUser,
    db: Annotated[Session, Depends(get_db)],
):
    return service.list_associations(db)


@router.post("", status_code=201)
def create_association(
    payload: AssociationCreateIn,
    user: Annotated[User, Depends(require_roles("ADMIN"))],
    db: Annotated[Session, Depends(get_db)],
):
    return service.create_association(db, payload)


@router.patch("/{association_id}")
def update_association(
    association_id: int,
    payload: AssociationUpdateIn,
    user: Annotated[User, Depends(require_roles("ADMIN"))],
    db: Annotated[Session, Depends(get_db)],
):
    return service.update_association(db, association_id, payload)


@router.delete("/{association_id}", status_code=204)
def delete_association(
    association_id: int,
    user: Annotated[User, Depends(require_roles("ADMIN"))],
    db: Annotated[Session, Depends(get_db)],
):
    service.delete_association(db, association_id)
