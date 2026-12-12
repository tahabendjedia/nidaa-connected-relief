from datetime import date

from sqlalchemy import Date, ForeignKey, Integer, String, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base


class InventoryItem(Base):
    __tablename__ = "inventory_items"
    __table_args__ = (
        UniqueConstraint(
            "association_id",
            "item_name",
            "expiry_date",
            name="uq_inv_batch",
        ),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    association_id: Mapped[int] = mapped_column(
        ForeignKey("associations.id"), nullable=False
    )
    category: Mapped[str] = mapped_column(
        String(20), nullable=False
    )  # MED | WAT | FOD | SHL
    item_name: Mapped[str] = mapped_column(String(120), nullable=False)
    quantity: Mapped[int] = mapped_column(Integer, default=0)
    # NULL = no expiry (tents, blankets)
    expiry_date: Mapped[date | None] = mapped_column(Date, nullable=True)
