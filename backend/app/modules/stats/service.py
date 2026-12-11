from datetime import date, timedelta

from sqlalchemy.orm import Session

from app.modules.aid import repository as aid_repository
from app.modules.families import repository as family_repository
from app.modules.inventory import repository as inventory_repository
from app.modules.sos import repository as sos_repository


def get_stats(db: Session) -> dict:
    open_sos = sos_repository.count_open(db)
    offline_relayed, avg_hops = sos_repository.count_relayed_and_avg_hops(db)
    families_served = aid_repository.count_distinct_households_served(db)
    duplicates_blocked = family_repository.sum_duplicate_blocks(db)
    expiring_stock = inventory_repository.count_expiring(
        db, date.today() + timedelta(days=30)
    )
    return {
        "open_sos": open_sos,
        "offline_relayed": offline_relayed,
        "avg_hops": avg_hops,
        "families_served": families_served,
        "duplicates_blocked": duplicates_blocked,
        "expiring_stock": expiring_stock,
    }
