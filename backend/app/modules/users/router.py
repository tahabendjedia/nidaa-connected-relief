from typing import Annotated

from fastapi import APIRouter, Depends, status
from sqlalchemy.orm import Session

from app.core.auth import CurrentUser, require_roles
from app.db.session import get_db
from app.modules.users import service
from app.modules.users.model import User
from app.modules.users.schema import LoginIn, TokenOut, UserCreateIn, UserOut, UserRole

router = APIRouter(tags=["auth & users"])


@router.post("/auth/login", response_model=TokenOut)
def login(
    payload: LoginIn,
    db: Annotated[Session, Depends(get_db)],
):
    return service.login(db, payload)


@router.get("/auth/me", response_model=UserOut)
def get_me(user: CurrentUser):
    return user


@router.get("/users", response_model=list[UserOut])
def list_users(
    user: Annotated[User, Depends(require_roles("ADMIN", "COORDINATOR"))],
    db: Annotated[Session, Depends(get_db)],
    role: UserRole | None = None,
):
    return service.list_users(db, role=role)


@router.post("/users", status_code=status.HTTP_201_CREATED, response_model=UserOut)
def create_user(
    payload: UserCreateIn,
    user: Annotated[User, Depends(require_roles("ADMIN"))],
    db: Annotated[Session, Depends(get_db)],
):
    return service.create_user(db, payload)
