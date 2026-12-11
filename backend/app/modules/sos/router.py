from typing import Annotated

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.core.auth import require_roles
from app.db.session import get_db
from app.modules.sos import service
from app.modules.sos.schema import AssignIn, MeshSyncIn
from app.modules.users.model import User

router = APIRouter(tags=["sos"])


@router.post("/mesh/sync")
def mesh_sync(
    payload: MeshSyncIn,
    db: Annotated[Session, Depends(get_db)],
):
    return service.mesh_sync(db, payload)


@router.get("/requests")
def list_requests(
    user: Annotated[
        User, Depends(require_roles("ADMIN", "COORDINATOR", "ASSOCIATION"))
    ],
    db: Annotated[Session, Depends(get_db)],
):
    return service.list_requests(db, user)


@router.get("/requests/mine")
def my_tasks(
    user: Annotated[User, Depends(require_roles("VOLUNTEER"))],
    db: Annotated[Session, Depends(get_db)],
):
    return service.list_my_tasks(db, user)


@router.get("/requests/{message_id}")
def get_request(
    message_id: str,
    user: Annotated[
        User, Depends(require_roles("ADMIN", "COORDINATOR", "ASSOCIATION"))
    ],
    db: Annotated[Session, Depends(get_db)],
):
    return service.get_request(db, message_id, user)


@router.patch("/requests/{message_id}/assign")
def assign_request(
    message_id: str,
    payload: AssignIn,
    user: Annotated[User, Depends(require_roles("ADMIN", "COORDINATOR"))],
    db: Annotated[Session, Depends(get_db)],
):
    return service.assign_request(db, message_id, payload)
