from typing import Annotated

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.core.auth import require_roles
from app.db.session import get_db
from app.modules.inventory import service
from app.modules.inventory.schema import InventoryCreateIn, InventoryUpdateIn
from app.modules.users.model import User

router = APIRouter(prefix="/inventory", tags=["inventory"])


@router.get("")
def list_inventory(
    user: Annotated[
        User,
        Depends(require_roles("ADMIN", "COORDINATOR", "ASSOCIATION", "VOLUNTEER")),
    ],
    db: Annotated[Session, Depends(get_db)],
):
    return service.list_inventory(db, user)


@router.post("", status_code=201)
def create_inventory(
    payload: InventoryCreateIn,
    user: Annotated[User, Depends(require_roles("ASSOCIATION", "ADMIN"))],
    db: Annotated[Session, Depends(get_db)],
):
    return service.create_inventory(db, payload, user)


@router.patch("/{item_id}")
def update_inventory(
    item_id: int,
    payload: InventoryUpdateIn,
    user: Annotated[User, Depends(require_roles("ASSOCIATION", "ADMIN"))],
    db: Annotated[Session, Depends(get_db)],
):
    return service.update_inventory(db, item_id, payload, user)


@router.delete("/{item_id}", status_code=204)
def delete_inventory(
    item_id: int,
    user: Annotated[User, Depends(require_roles("ASSOCIATION", "ADMIN"))],
    db: Annotated[Session, Depends(get_db)],
):
    service.delete_inventory(db, item_id, user)
