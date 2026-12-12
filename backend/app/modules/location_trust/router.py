from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

# Copy these exact dependency imports from app/modules/sos/router.py:
from app.core.db import get_db
from app.core.auth import get_current_user  # or your require_roles(...) helper
from app.modules.users.model import User
from app.modules.location_trust import service

router = APIRouter(prefix="/location-trust", tags=["location-trust"])


@router.get("/requests")
def get_all_requests_location_trust(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    return service.list_location_trust(db)


@router.get("/requests/{message_id}")
def get_single_request_location_trust(
    message_id: str,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    return service.get_location_trust(db, message_id)