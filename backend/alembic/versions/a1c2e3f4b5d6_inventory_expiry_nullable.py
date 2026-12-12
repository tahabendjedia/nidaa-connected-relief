"""inventory expiry_date nullable (lots with no expiry: tents, blankets)

Revision ID: a1c2e3f4b5d6
Revises: 7fbcd331773e
Create Date: 2026-12-11
"""

import sqlalchemy as sa
from alembic import op

revision = "a1c2e3f4b5d6"
down_revision = "7fbcd331773e"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.alter_column("inventory_items", "expiry_date", existing_type=sa.Date(), nullable=True)


def downgrade() -> None:
    op.execute("DELETE FROM inventory_items WHERE expiry_date IS NULL")
    op.alter_column("inventory_items", "expiry_date", existing_type=sa.Date(), nullable=False)
