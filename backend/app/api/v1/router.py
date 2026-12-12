import os
from pathlib import Path
from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import FileResponse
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

router = APIRouter()

DbSession = Annotated[Session, Depends(get_db)]


@router.get("/health")
def health_check(db: DbSession):
    db.execute(text("SELECT 1"))

    return {
        "status": "healthy",
        "database": "connected",
    }


# Release APK of the family app, so a volunteer's QR code can hand it out on
# the local network (decision D-19). Drop the file at backend/static/nidaa.apk
# or set NIDAA_APK_PATH. Public: it is the app, not data.
APK_PATH = Path(os.environ.get("NIDAA_APK_PATH", Path(__file__).resolve().parents[3] / "static" / "nidaa.apk"))


@router.get("/app/nidaa.apk", include_in_schema=False)
def download_apk():
    if not APK_PATH.is_file():
        raise HTTPException(status_code=404, detail="APK not published on this server")
    return FileResponse(APK_PATH, media_type="application/vnd.android.package-archive", filename="nidaa.apk")


router.include_router(users_router)
router.include_router(sos_router)
router.include_router(families_router)
router.include_router(aid_router)
router.include_router(inventory_router)
router.include_router(associations_router)
router.include_router(stats_router)
