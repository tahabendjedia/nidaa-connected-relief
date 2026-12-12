from typing import Literal

from pydantic import BaseModel, Field


class DeliverAidIn(BaseModel):
    hh_token: str = Field(..., min_length=8, max_length=128)
    category: Literal["MED", "WAT", "FOD", "SHL"]
    quantity: int = Field(1, ge=1, le=1000)
    request_id: str | None = None
    # Lot to take stock from (must be the deliverer's association, same category).
    # None = take from the earliest-expiring lots (FEFO).
    inventory_item_id: int | None = None
    # False = record the delivery without taking stock (for example a rescue).
    use_stock: bool = True
    force_override: bool = False
