from pydantic import BaseModel, Field


class AssociationCreateIn(BaseModel):
    name: str = Field(..., min_length=2, max_length=120)
    wilaya: str = Field(..., min_length=2, max_length=80)
    lat: float
    lon: float
    verified: bool = True


class AssociationUpdateIn(BaseModel):
    name: str | None = Field(None, min_length=2, max_length=120)
    wilaya: str | None = Field(None, min_length=2, max_length=80)
    lat: float | None = None
    lon: float | None = None
    verified: bool | None = None
