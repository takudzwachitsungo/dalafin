"""share_prices: ZSE prices were saved 100 times too high

The price sheet lists ZSE prices in ZiG cents, but they were read as whole ZiG.
VFEX prices are in dollars and were right.

Revision ID: e7a1c4d9b2f6
Revises: d5f1b2c3e4a7
Create Date: 2026-12-31 12:00:00

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = 'e7a1c4d9b2f6'
down_revision: Union[str, Sequence[str], None] = 'd5f1b2c3e4a7'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def scale_zse(conn) -> None:
    conn.execute(sa.text("UPDATE share_prices SET close_cents = ROUND(close_cents / 100.0), "
                         "change_cents = ROUND(change_cents / 100.0) WHERE exchange = 'ZSE'"))


def upgrade() -> None:
    scale_zse(op.get_bind())


def downgrade() -> None:
    op.execute("UPDATE share_prices SET close_cents = close_cents * 100, "
               "change_cents = change_cents * 100 WHERE exchange = 'ZSE'")
