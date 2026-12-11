from datetime import datetime

from sqlalchemy import DateTime, ForeignKey, Integer, String
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base, utcnow


class AidDelivery(Base):
    __tablename__ = "aid_deliveries"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    household_id: Mapped[int] = mapped_column(
        ForeignKey("households.id"), nullable=False, index=True
    )
    association_id: Mapped[int] = mapped_column(
        ForeignKey("associations.id"), nullable=False
    )
    volunteer_id: Mapped[int] = mapped_column(
        ForeignKey("users.id"), nullable=False
    )
    request_id: Mapped[str | None] = mapped_column(
        ForeignKey("requests.message_id"), nullable=True
    )
    category: Mapped[str] = mapped_column(
        String(20), nullable=False
    )  # MED | WAT | FOD | SHL
    quantity: Mapped[int] = mapped_column(Integer, default=1)
    delivered_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
