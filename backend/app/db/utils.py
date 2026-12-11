from typing import Any

from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.dialects.sqlite import insert as sqlite_insert
from sqlalchemy.orm import Session


def insert_ignore(
    db: Session,
    model: type[Any],
    values: dict[str, Any],
    index_elements: list[str],
) -> None:
    """Execute an idempotent INSERT ... ON CONFLICT DO NOTHING for Postgres or SQLite."""
    dialect = db.get_bind().dialect.name
    insert_fn = sqlite_insert if dialect == "sqlite" else pg_insert
    stmt = (
        insert_fn(model)
        .values(**values)
        .on_conflict_do_nothing(index_elements=index_elements)
    )
    db.execute(stmt)
