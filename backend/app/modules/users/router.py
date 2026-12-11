from typing import Annotated

from fastapi import APIRouter, Depends, status
from sqlalchemy.orm import Session

from app.core.auth import CurrentUser, require_roles
from app.db.session import get_db
from app.modules.users import service
from app.modules.users.model import User
from app.modules.users.schema import (
    LoginIn,
    TokenOut,
    UserCreateIn,
    UserOut,
    UserRole,
    UserUpdateIn,
)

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


@router.patch("/users/{user_id}", response_model=UserOut)
def update_user(
    user_id: int,
    payload: UserUpdateIn,
    user: Annotated[User, Depends(require_roles("ADMIN"))],
    db: Annotated[Session, Depends(get_db)],
):
    return service.update_user(db, user_id, payload)


@router.delete("/users/{user_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_user(
    user_id: int,
    user: Annotated[User, Depends(require_roles("ADMIN"))],
    db: Annotated[Session, Depends(get_db)],
):
    service.delete_user(db, user_id, user)
