from fastapi import HTTPException, status
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.auth import create_access_token, hash_password, verify_password
from app.modules.associations.model import Association
from app.modules.users import repository
from app.modules.users.model import User
from app.modules.users.schema import LoginIn, UserCreateIn


def login(db: Session, payload: LoginIn) -> dict:
    email = payload.email.strip().lower()
    user = repository.get_by_email(db, email)
    if not user or not verify_password(payload.password, user.password_hash):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid email or password",
        )
    return {
        "access_token": create_access_token(user),
        "token_type": "bearer",
        "user": user,
    }


def create_user(db: Session, payload: UserCreateIn) -> User:
    if payload.association_id is not None and not db.get(
        Association, payload.association_id
    ):
        raise HTTPException(status_code=404, detail="Association not found")

    email = payload.email.strip().lower()
    try:
        return repository.create_user(
            db,
            email=email,
            full_name=payload.full_name.strip(),
            password_hash=hash_password(payload.password),
            role=payload.role,
            skill=payload.skill,
            association_id=payload.association_id,
            lat=payload.lat,
            lon=payload.lon,
            verified=payload.verified,
        )
    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="User with this email already exists",
        ) from exc


def list_users(db: Session, role: str | None = None) -> list[User]:
    return repository.list_users(db, role=role)
