"""users.token_version: bumped on password change/reset to end other sessions

Revision ID: d5f1b2c3e4a7
Revises: c4e8a1d2f6b9
Create Date: 2026-12-27 20:00:00

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = 'd5f1b2c3e4a7'
down_revision: Union[str, Sequence[str], None] = 'c4e8a1d2f6b9'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column('users', sa.Column('token_version', sa.Integer(), nullable=False, server_default='0'))
    # Store emails in lower case so sign-in ignores letter case.
    # (Skipped for an email whose lower-case form already exists as another account.)
    op.execute("UPDATE users AS u SET email = lower(u.email) WHERE u.email <> lower(u.email) "
               "AND NOT EXISTS (SELECT 1 FROM users v WHERE v.email = lower(u.email))")


def downgrade() -> None:
    op.drop_column('users', 'token_version')
