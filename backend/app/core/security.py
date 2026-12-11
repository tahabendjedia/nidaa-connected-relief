import os
from datetime import datetime, timedelta, timezone

import jwt
from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from app.core.config import settings
from app.db.session import get_db
from app.modules.users.model import User

ph = PasswordHasher()
bearer = HTTPBearer()
JWT_ALGO = "HS256"


def _get_jwt_secret() -> str:
    secret = os.environ.get("JWT_SECRET") or settings.jwt_secret
    if not secret:
        raise RuntimeError("JWT_SECRET is not configured")
    return secret


def hash_password(plain: str) -> str:
    """Hash a plaintext password using Argon2."""
    return ph.hash(plain)


def verify_password(plain: str, hashed: str) -> bool:
    """Verify a plaintext password against an Argon2 hash."""
    try:
        return ph.verify(hashed, plain)
    except VerifyMismatchError:
        return False


def create_access_token(user: User) -> str:
    """Create a signed HS256 JWT access token for an authenticated user."""
    payload = {
        "sub": str(user.id),
        "role": user.role,
        "assoc_id": user.association_id,
        "exp": datetime.now(timezone.utc) + timedelta(hours=8),
    }
    return jwt.encode(payload, _get_jwt_secret(), algorithm=JWT_ALGO)


def get_current_user(
    creds: HTTPAuthorizationCredentials = Depends(bearer),
    db: Session = Depends(get_db),
) -> User:
    """Resolve and return the authenticated User from a Bearer JWT."""
    try:
        data = jwt.decode(
            creds.credentials,
            _get_jwt_secret(),
            algorithms=[JWT_ALGO],
        )
        user = db.get(User, int(data["sub"]))
    except (jwt.PyJWTError, ValueError, KeyError):
        user = None

    if not user:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid token",
        )
    return user


def require_roles(*allowed_roles: str):
    """FastAPI dependency factory enforcing user role membership."""

    def _checker(user: User = Depends(get_current_user)) -> User:
        if user.role not in allowed_roles:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=f"Role '{user.role}' cannot perform this action",
            )
        return user

    return _checker
