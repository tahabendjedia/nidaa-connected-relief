from datetime import UTC, date, datetime

from fastapi import HTTPException
from pydantic import ValidationError
from sqlalchemy.orm import Session

from app.core.geo import haversine_km
from app.crypto import hash_household_token, open_envelope, platform_box_private_key_b64
from app.modules.associations.model import Association
from app.modules.families import repository as family_repository
from app.modules.inventory import repository as inventory_repository
from app.modules.receipts import service as receipt_service
from app.modules.sos import repository
from app.modules.sos.model import Request
from app.modules.sos.schema import AssignIn, MeshSyncIn, SealedEnvelopeIn
from app.modules.users.model import User


def serialize_request(
    req: Request, db: Session, include_matches: bool = False
) -> dict:
    data = {
        "message_id": req.message_id,
        "household_id": req.household_id,
        "kind": req.kind,
        "category": req.category,
        "priority": req.priority,
        "severity": req.severity,
        "lat": req.lat,
        "lon": req.lon,
        "accuracy": req.accuracy,
        "fix_age_s": req.fix_age_s,
        "people_count": req.people_count,
        "condition": req.condition,
        "note": req.note,
        "hops": req.hops,
        "status": req.status,
        "assigned_user_id": req.assigned_user_id,
        "assigned_association_id": req.assigned_association_id,
        "created_at": req.created_at.isoformat() if req.created_at else None,
        "received_at": req.received_at.isoformat(),
    }
    if not include_matches:
        return data

    needed_skill = (
        "MEDICAL"
        if req.category in ("MED", "MEDICAL", "TRAPPED", "TRP")
        else "LOGISTICS"
    )
    volunteers = repository.list_verified_volunteers(db)
    ranked_vols = sorted(
        [
            {
                "id": v.id,
                "full_name": v.full_name,
                "skill": v.skill,
                "association_id": v.association_id,
                "skill_match": v.skill == needed_skill,
                "distance_km": haversine_km(req.lat, req.lon, v.lat, v.lon),
            }
            for v in volunteers
        ],
        key=lambda x: (not x["skill_match"], x["distance_km"]),
    )[:3]

    stock_rows = inventory_repository.list_available_for_category(
        db, req.category, date.today()
    )
    ranked_stock = sorted(
        [
            {
                "association_id": a.id,
                "association_name": a.name,
                "item_name": item.item_name,
                "quantity": item.quantity,
                "distance_km": haversine_km(req.lat, req.lon, a.lat, a.lon),
            }
            for item, a in stock_rows
        ],
        key=lambda x: x["distance_km"],
    )[:3]

    data["suggested_volunteers"] = ranked_vols
    data["suggested_stock"] = ranked_stock
    return data


def mesh_sync(db: Session, payload: MeshSyncIn) -> dict:
    accepted_ids: list[str] = []
    rejected: list[dict] = []
    # Outside the per-envelope checks on purpose: a missing key is a server
    # fault (500, phones retry), never a reason to reject an envelope.
    box_key = platform_box_private_key_b64() if payload.envelopes else ""

    for raw in payload.envelopes:
        raw_id = raw.get("id")
        try:
            env = SealedEnvelopeIn.model_validate(raw)
        except ValidationError:
            rejected.append(
                {
                    "id": raw_id if isinstance(raw_id, str) else "",
                    "reason": "invalid envelope header",
                }
            )
            continue

        try:
            body = open_envelope(env.model_dump(), box_key)
        except ValueError as err:  # unreadable or altered (tampered)
            rejected.append({"id": env.id, "reason": str(err)})
            continue

        try:
            lat = float(body["lat"])
            lon = float(body["lon"])
            hh_raw = str(body.get("hh") or body.get("hh_token") or env.id)
            people_raw = (
                body.get("n") if body.get("n") is not None else body.get("people", 1)
            )
            age_raw = (
                body.get("age")
                if body.get("age") is not None
                else body.get("fix_age_s", 0)
            )
            people_count = int(people_raw)
            severity = int(body.get("sev", 3))
            accuracy = int(body.get("acc", 0))
            fix_age_s = int(age_raw)
            category = str(body.get("cat", "MED"))[:20]
            cond_raw = str(body.get("cnd") or body.get("cond") or "NEED_HELP")[:40]
            note_raw = str(
                body.get("nt") if body.get("nt") is not None else body.get("note", "")
            )[:200]
        except (KeyError, TypeError, ValueError) as err:
            rejected.append({"id": env.id, "reason": str(err)})
            continue

        t_hash = hash_household_token(hh_raw)
        household = family_repository.get_or_create_household(
            db, t_hash, members_count=people_count
        )

        repository.insert_request_ignore(
            db,
            {
                "message_id": env.id,
                "household_id": household.id,
                "kind": env.k,
                "category": category,
                "priority": env.p,
                "severity": severity,
                "lat": lat,
                "lon": lon,
                "accuracy": accuracy,
                "fix_age_s": fix_age_s,
                "people_count": people_count,
                "condition": cond_raw,
                "note": note_raw,
                "hops": env.h,
                # The envelope has no send time: it is always expiry - 48 h.
                "created_at": datetime.fromtimestamp(env.exp - 172800, UTC),
            },
        )

        receipt_service.ensure_receipt(db, env.id, "RECEIVED")
        accepted_ids.append(env.id)

    db.commit()

    return {
        "accepted_ids": accepted_ids,
        "rejected": rejected,
        "receipts": receipt_service.list_recent_serialized_receipts(
            db, since=payload.since, limit=200
        ),
    }


def list_requests(db: Session, user: User) -> list[dict]:
    rows = repository.list_all_ordered(db)
    include_matches = user.role in ("ADMIN", "COORDINATOR")
    return [serialize_request(r, db, include_matches=include_matches) for r in rows]


def get_request(db: Session, message_id: str, user: User) -> dict:
    req = repository.get_by_message_id(db, message_id)
    if not req:
        raise HTTPException(status_code=404, detail="Request not found")
    include_matches = user.role in ("ADMIN", "COORDINATOR")
    return serialize_request(req, db, include_matches=include_matches)


def list_my_tasks(db: Session, user: User) -> list[dict]:
    rows = repository.list_assigned_to_user(db, user.id)
    return [serialize_request(r, db, include_matches=False) for r in rows]


def assign_request(db: Session, message_id: str, payload: AssignIn) -> dict:
    if payload.assigned_user_id is None and payload.assigned_association_id is None:
        raise HTTPException(
            status_code=400,
            detail="assigned_user_id or assigned_association_id is required",
        )

    req = repository.get_by_message_id(db, message_id)
    if not req:
        raise HTTPException(status_code=404, detail="Request not found")

    target_assoc_id = payload.assigned_association_id
    if payload.assigned_user_id is not None:
        vol = db.get(User, payload.assigned_user_id)
        if not vol:
            raise HTTPException(status_code=404, detail="Volunteer not found")
        if vol.role != "VOLUNTEER" or not vol.verified:
            raise HTTPException(
                status_code=400, detail="User must be a verified volunteer"
            )
        req.assigned_user_id = vol.id
        if target_assoc_id is None:
            target_assoc_id = vol.association_id

    if target_assoc_id is not None:
        if not db.get(Association, target_assoc_id):
            raise HTTPException(status_code=404, detail="Association not found")
        req.assigned_association_id = target_assoc_id

    req.status = "ASSIGNED"
    rcpt = receipt_service.ensure_receipt(db, req.message_id, "ASSIGNED")
    db.commit()
    return {
        "request": serialize_request(req, db),
        "receipt": receipt_service.serialize_receipt(rcpt),
    }
