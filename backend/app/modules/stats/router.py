from typing import Annotated

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.core.auth import require_roles
from app.db.session import get_db
from app.modules.stats import service
from app.modules.stats.schema import StatsOut
from app.modules.users.model import User

router = APIRouter(prefix="/stats", tags=["stats"])


@router.get("", response_model=StatsOut)
def get_stats(
    user: Annotated[
        User, Depends(require_roles("ADMIN", "COORDINATOR", "ASSOCIATION"))
    ],
    db: Annotated[Session, Depends(get_db)],
):
    return service.get_stats(db)
