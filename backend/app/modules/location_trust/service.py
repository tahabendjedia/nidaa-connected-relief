from fastapi import HTTPException
from sqlalchemy.orm import Session

from app.core.geo import haversine_km
from app.modules.sos import repository as sos_repository
from app.modules.sos.model import Request

ACTIVE_DISASTER_ZONES = [
    {
        "name": "Algiers Coastal Seismic Zone",
        "source": "USGS_SHAKEMAP",
        "lat": 36.7538,
        "lon": 3.0588,
        "radius_km": 15.0,
    },
]


def assess_backend_location_trust(
    req: Request,
    context_requests: list[Request],
    disaster_zones: list[dict] | None = None,
) -> dict:
    """Pure backend location check: disaster-zone overlap + spoof heuristics."""
    score = 70
    signals: list[str] = []
    zones = disaster_zones if disaster_zones is not None else ACTIVE_DISASTER_ZONES

    # 1. Cross-check against active disaster zones
    if zones:
        distances = [
            (haversine_km(req.lat, req.lon, z["lat"], z["lon"]), z["radius_km"])
            for z in zones
        ]
        if any(dist <= radius for dist, radius in distances):
            score += 15
            signals.append("inside_verified_disaster_zone")
        elif all(dist > max(radius * 3, 50.0) for dist, radius in distances):
            score -= 15
            signals.append("outside_active_disaster_zone")

    # 2. Cloned exact coordinates across distinct households
    exact_clones = sum(
        1
        for other in context_requests
        if other.household_id != req.household_id
        and round(other.lat, 5) == round(req.lat, 5)
        and round(other.lon, 5) == round(req.lon, 5)
    )
    if exact_clones >= 1:
        score -= 25
        signals.append("cloned_exact_coordinates_across_households")

    # 3. Synthetic mock-GPS pattern (overly rounded coords + 0-age + <=1m accuracy)
    is_rounded = round(req.lat, 2) == req.lat and round(req.lon, 2) == req.lon
    if is_rounded and req.accuracy <= 1 and req.fix_age_s == 0:
        score -= 15
        signals.append("synthetic_mock_telemetry_pattern")

    score = max(0, min(100, score))
    level = "HIGH" if score >= 75 else ("MEDIUM" if score >= 50 else "LOW")

    return {
        "score": score,
        "level": level,
        "signals": signals,
    }


def list_location_trust(db: Session) -> list[dict]:
    rows = sos_repository.list_all_ordered(db)
    return [
        {
            "message_id": r.message_id,
            "household_id": r.household_id,
            "status": r.status,
            "lat": r.lat,
            "lon": r.lon,
            "location_trust": assess_backend_location_trust(r, rows),
        }
        for r in rows
    ]


def get_location_trust(db: Session, message_id: str) -> dict:
    req = sos_repository.get_by_message_id(db, message_id)
    if not req:
        raise HTTPException(status_code=404, detail="Request not found")
    rows = sos_repository.list_all_ordered(db)
    return {
        "message_id": req.message_id,
        "household_id": req.household_id,
        "status": req.status,
        "lat": req.lat,
        "lon": req.lon,
        "location_trust": assess_backend_location_trust(req, rows),
    }