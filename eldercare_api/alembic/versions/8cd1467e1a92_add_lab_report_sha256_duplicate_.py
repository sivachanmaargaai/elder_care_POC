"""add lab report sha256 duplicate prevention

Revision ID: 8cd1467e1a92
Revises: fcc756f79a00
Create Date: 2026-12-07 10:09:12.516301

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = '8cd1467e1a92'
down_revision: Union[str, Sequence[str], None] = 'fcc756f79a00'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column(
        "lab_reports",
        sa.Column(
            "file_sha256",
            sa.String(length=64),
            nullable=True,
        ),
    )

    op.create_unique_constraint(
        "uq_lab_reports_patient_file_sha256",
        "lab_reports",
        ["patient_profile_id", "file_sha256"],
    )


def downgrade() -> None:
    op.drop_constraint(
        "uq_lab_reports_patient_file_sha256",
        "lab_reports",
        type_="unique",
    )

    op.drop_column(
        "lab_reports",
        "file_sha256",
    )
