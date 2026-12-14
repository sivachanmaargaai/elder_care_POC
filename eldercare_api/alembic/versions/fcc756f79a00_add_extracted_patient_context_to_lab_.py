"""add extracted patient context to lab reports

Revision ID: fcc756f79a00
Revises: c6a2e586f606
Create Date: 2026-12-07 09:55:56.467600

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

# revision identifiers, used by Alembic.
revision: str = 'fcc756f79a00'
down_revision: Union[str, Sequence[str], None] = 'c6a2e586f606'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Add extracted patient demographics."""
    op.add_column(
        "lab_reports",
        sa.Column(
            "extracted_patient_context",
            postgresql.JSONB(astext_type=sa.Text()),
            nullable=True,
        ),
    )


def downgrade() -> None:
    """Remove extracted patient demographics."""
    op.drop_column(
        "lab_reports",
        "extracted_patient_context",
    )
