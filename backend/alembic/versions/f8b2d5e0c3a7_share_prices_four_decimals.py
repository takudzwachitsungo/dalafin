"""share_prices: keep prices to four decimals

Cents lose most of a 2-cent share. Older rows stay null and are read from cents.

Revision ID: f8b2d5e0c3a7
Revises: e7a1c4d9b2f6
Create Date: 2026-12-31 15:00:00

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = 'f8b2d5e0c3a7'
down_revision: Union[str, Sequence[str], None] = 'e7a1c4d9b2f6'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column("share_prices", sa.Column("close_e4", sa.Integer(), nullable=True))


def downgrade() -> None:
    op.drop_column("share_prices", "close_e4")
