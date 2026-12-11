from typing import Annotated

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.core.auth import require_roles
from app.db.session import get_db
from app.modules.aid import service
from app.modules.aid.schema import DeliverAidIn
from app.modules.users.model import User

router = APIRouter(prefix="/aid", tags=["aid"])


@router.post("/deliver")
def deliver_aid(
    payload: DeliverAidIn,
    user: Annotated[User, Depends(require_roles("VOLUNTEER", "ASSOCIATION"))],
    db: Annotated[Session, Depends(get_db)],
):
    return service.deliver_aid(db, payload, user)
