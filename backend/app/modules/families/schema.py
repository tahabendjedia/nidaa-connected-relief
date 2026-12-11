from pydantic import BaseModel


class RecentAidOut(BaseModel):
    category: str
    delivered_at: str


class HouseholdQrOut(BaseModel):
    household_id: int
    members_count: int
    recent_7d_aid: list[RecentAidOut]
