from datetime import date
from typing import Literal

from pydantic import BaseModel, Field


class InventoryCreateIn(BaseModel):
    category: Literal["MED", "WAT", "FOD", "SHL"]
    item_name: str = Field(..., min_length=2, max_length=120)
    quantity: int = Field(..., ge=0)
    expiry_date: date | None = None  # None = no expiry


class InventoryUpdateIn(BaseModel):
    category: Literal["MED", "WAT", "FOD", "SHL"] | None = None
    item_name: str | None = Field(None, min_length=2, max_length=120)
    quantity: int | None = Field(None, ge=0)
    expiry_date: date | None = None
