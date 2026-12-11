from typing import Annotated

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.core.auth import require_roles
from app.db.session import get_db
from app.modules.families import service
from app.modules.families.schema import HouseholdQrOut
from app.modules.users.model import User

router = APIRouter(prefix="/households", tags=["households"])


@router.get("/qr/{hh_token}", response_model=HouseholdQrOut)
def lookup_household_qr(
    hh_token: str,
    user: Annotated[
        User,
        Depends(require_roles("ADMIN", "COORDINATOR", "ASSOCIATION", "VOLUNTEER")),
    ],
    db: Annotated[Session, Depends(get_db)],
):
    return service.lookup_household_qr(db, hh_token)


@router.get("/{household_id}/history")
def household_history(
    household_id: int,
    user: Annotated[
        User, Depends(require_roles("ADMIN", "COORDINATOR", "ASSOCIATION"))
    ],
    db: Annotated[Session, Depends(get_db)],
):
    return service.get_household_history(db, household_id, user.role)
