from typing import Annotated

from fastapi import APIRouter, Depends
from sqlalchemy import text
from sqlalchemy.orm import Session

from app.db.session import get_db
from app.modules.aid.router import router as aid_router
from app.modules.associations.router import router as associations_router
from app.modules.families.router import router as families_router
from app.modules.inventory.router import router as inventory_router
from app.modules.sos.router import router as sos_router
from app.modules.stats.router import router as stats_router
from app.modules.users.router import router as users_router
from app.modules.location_trust.router import router as location_trust_router

router = APIRouter()

DbSession = Annotated[Session, Depends(get_db)]


@router.get("/health")
def health_check(db: DbSession):
    db.execute(text("SELECT 1"))

    return {
        "status": "healthy",
        "database": "connected",
    }


router.include_router(users_router)
router.include_router(sos_router)
router.include_router(families_router)
router.include_router(aid_router)
router.include_router(inventory_router)
router.include_router(associations_router)
router.include_router(stats_router)
app.include_router(location_trust_router)  