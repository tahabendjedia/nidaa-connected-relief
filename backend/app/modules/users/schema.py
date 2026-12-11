from typing import Literal

from pydantic import BaseModel, ConfigDict, Field

UserRole = Literal["ADMIN", "COORDINATOR", "ASSOCIATION", "VOLUNTEER"]
UserSkill = Literal["MEDICAL", "LOGISTICS", "GENERAL"]


class LoginIn(BaseModel):
    email: str = Field(..., min_length=3, max_length=160)
    password: str = Field(..., min_length=1, max_length=128)


class UserCreateIn(BaseModel):
    email: str = Field(..., min_length=3, max_length=160)
    full_name: str = Field(..., min_length=2, max_length=120)
    password: str = Field(..., min_length=6, max_length=128)
    role: UserRole
    skill: UserSkill = "GENERAL"
    association_id: int | None = None
    lat: float | None = None
    lon: float | None = None
    verified: bool = True


class UserUpdateIn(BaseModel):
    email: str | None = Field(None, min_length=3, max_length=160)
    full_name: str | None = Field(None, min_length=2, max_length=120)
    password: str | None = Field(None, min_length=6, max_length=128)
    role: UserRole | None = None
    skill: UserSkill | None = None
    association_id: int | None = None
    lat: float | None = None
    lon: float | None = None
    verified: bool | None = None


class UserOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    email: str
    full_name: str
    role: str
    skill: str
    association_id: int | None
    lat: float | None
    lon: float | None
    verified: bool


class TokenOut(BaseModel):
    access_token: str
    token_type: str = "bearer"
    user: UserOut
