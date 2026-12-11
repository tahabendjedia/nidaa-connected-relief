from pydantic import BaseModel


class StatsOut(BaseModel):
    open_sos: int
    offline_relayed: int
    avg_hops: float
    families_served: int
    duplicates_blocked: int
    expiring_stock: int
