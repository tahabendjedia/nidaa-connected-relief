from datetime import datetime

from sqlalchemy import DateTime, Float, ForeignKey, Integer, String, Text
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base, utcnow


class Request(Base):
    __tablename__ = "requests"

    message_id: Mapped[str] = mapped_column(String(64), primary_key=True)
    household_id: Mapped[int] = mapped_column(
        ForeignKey("households.id"), nullable=False
    )
    kind: Mapped[str] = mapped_column(String(10), default="SOS")  # SOS | AID
    category: Mapped[str] = mapped_column(
        String(20), nullable=False
    )  # MED | WAT | FOD | SHL
    priority: Mapped[int] = mapped_column(
        Integer, default=1
    )  # 1=Critical, 2=Urgent, 3=Standard
    severity: Mapped[int] = mapped_column(Integer, default=3)  # 1..3
    lat: Mapped[float] = mapped_column(Float, nullable=False)
    lon: Mapped[float] = mapped_column(Float, nullable=False)
    accuracy: Mapped[int] = mapped_column(Integer, default=0)
    fix_age_s: Mapped[int] = mapped_column(Integer, default=0)
    people_count: Mapped[int] = mapped_column(Integer, default=1)
    condition: Mapped[str] = mapped_column(String(40), default="NEED_HELP")
    note: Mapped[str] = mapped_column(Text, default="")
    hops: Mapped[int] = mapped_column(Integer, default=0)
    status: Mapped[str] = mapped_column(
        String(20), default="OPEN"
    )  # OPEN | ASSIGNED | DELIVERED
    assigned_user_id: Mapped[int | None] = mapped_column(
        ForeignKey("users.id"), nullable=True
    )
    assigned_association_id: Mapped[int | None] = mapped_column(
        ForeignKey("associations.id"), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
    received_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
