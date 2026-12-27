"""add share prices and price fetch log

Revision ID: b7d2e4f1a9c3
Revises: a3c9e1f2b7d4
Create Date: 2026-12-27 12:00:00

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = 'b7d2e4f1a9c3'
down_revision: Union[str, Sequence[str], None] = 'a3c9e1f2b7d4'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        'share_prices',
        sa.Column('exchange', sa.String(length=8), nullable=False),
        sa.Column('symbol', sa.String(length=16), nullable=False),
        sa.Column('board_date', sa.Date(), nullable=False),
        sa.Column('name', sa.String(length=200), nullable=False),
        sa.Column('close_cents', sa.Integer(), nullable=False),
        sa.Column('change_cents', sa.Integer(), nullable=False, server_default='0'),
        sa.Column('change_bp', sa.Integer(), nullable=False, server_default='0'),
        sa.PrimaryKeyConstraint('exchange', 'symbol', 'board_date'),
    )
    op.create_table(
        'price_fetches',
        sa.Column('id', sa.Integer(), autoincrement=True, nullable=False),
        sa.Column('at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('ok', sa.Boolean(), nullable=False),
        sa.Column('rows', sa.Integer(), nullable=False, server_default='0'),
        sa.Column('error', sa.Text(), nullable=True),
        sa.PrimaryKeyConstraint('id'),
    )
    op.create_index(op.f('ix_price_fetches_at'), 'price_fetches', ['at'], unique=False)


def downgrade() -> None:
    op.drop_index(op.f('ix_price_fetches_at'), table_name='price_fetches')
    op.drop_table('price_fetches')
    op.drop_table('share_prices')
