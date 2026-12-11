from sqlalchemy.orm import Session

from app.modules.users.model import User


def get_by_email(db: Session, email: str) -> User | None:
    return db.query(User).filter(User.email == email).first()


def get_by_id(db: Session, user_id: int) -> User | None:
    return db.get(User, user_id)


def list_users(db: Session, role: str | None = None) -> list[User]:
    query = db.query(User)
    if role is not None:
        query = query.filter(User.role == role)
    return query.order_by(User.id.asc()).all()


def create_user(
    db: Session,
    *,
    email: str,
    full_name: str,
    password_hash: str,
    role: str,
    skill: str,
    association_id: int | None,
    lat: float | None,
    lon: float | None,
    verified: bool,
) -> User:
    user = User(
        email=email,
        full_name=full_name,
        password_hash=password_hash,
        role=role,
        skill=skill,
        association_id=association_id,
        lat=lat,
        lon=lon,
        verified=verified,
    )
    db.add(user)
    db.commit()
    db.refresh(user)
    return user


def delete_user(db: Session, user: User) -> None:
    db.delete(user)
    db.commit()
