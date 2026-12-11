from datetime import date
from typing import Literal

from pydantic import BaseModel, Field


class InventoryCreateIn(BaseModel):
    category: Literal["MED", "WAT", "FOD", "SHL"]
    item_name: str = Field(..., min_length=2, max_length=120)
    quantity: int = Field(..., ge=0)
    expiry_date: date


class InventoryUpdateIn(BaseModel):
    quantity: int | None = Field(None, ge=0)
    expiry_date: date | None = None
