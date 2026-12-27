"""widen share_prices.symbol to 40 (VFEX lists ARIANA-RESOURCES-PLC)

Revision ID: c4e8a1d2f6b9
Revises: b7d2e4f1a9c3
Create Date: 2026-12-27 18:00:00

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = 'c4e8a1d2f6b9'
down_revision: Union[str, Sequence[str], None] = 'b7d2e4f1a9c3'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.alter_column('share_prices', 'symbol', type_=sa.String(length=40), existing_nullable=False)


def downgrade() -> None:
    op.alter_column('share_prices', 'symbol', type_=sa.String(length=16), existing_nullable=False)
