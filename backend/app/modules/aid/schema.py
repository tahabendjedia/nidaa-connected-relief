from typing import Literal

from pydantic import BaseModel, Field


class DeliverAidIn(BaseModel):
    hh_token: str = Field(..., min_length=8, max_length=128)
    category: Literal["MED", "WAT", "FOD", "SHL"]
    quantity: int = Field(1, ge=1, le=1000)
    request_id: str | None = None
    force_override: bool = False
