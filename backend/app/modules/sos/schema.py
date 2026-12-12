from typing import Any, Literal

from pydantic import BaseModel, Field


class SealedEnvelopeIn(BaseModel):
    v: int = 1
    id: str = Field(..., min_length=8, max_length=64)
    k: Literal["SOS", "AID"] = "SOS"
    p: int = Field(..., ge=1, le=3)
    exp: int
    h: int = Field(0, ge=0, le=8)
    b: str = Field(..., min_length=16)


class MeshSyncIn(BaseModel):
    # Each envelope is checked on its own in the service: one malformed
    # envelope is rejected alone instead of failing the whole upload with 422,
    # which used to block a phone's queue for good.
    envelopes: list[dict[str, Any]] = []
    since: int = 0


class AssignIn(BaseModel):
    assigned_user_id: int | None = None
    assigned_association_id: int | None = None
