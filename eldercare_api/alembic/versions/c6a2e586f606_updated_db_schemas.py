
"""updated DB schemas

Revision ID: c6a2e586f606
Revises: 76ef2074ac0b
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql


revision: str = "c6a2e586f606"
down_revision: Union[str, Sequence[str], None] = "76ef2074ac0b"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    # Add JSONB columns
    op.add_column(
        "patient_profiles",
        sa.Column(
            "allergies",
            postgresql.JSONB(),
            server_default=sa.text("'[]'::jsonb"),
            nullable=False,
        ),
    )

    op.add_column(
        "patient_profiles",
        sa.Column(
            "medical_conditions",
            postgresql.JSONB(),
            server_default=sa.text("'[]'::jsonb"),
            nullable=False,
        ),
    )

    # Migrate existing allergy names into patient_profiles
    op.execute("""
        UPDATE patient_profiles AS pp
        SET allergies = COALESCE(
            (
                SELECT jsonb_agg(a.name ORDER BY a.name)
                FROM profile_allergies AS pa
                JOIN allergies AS a ON a.id = pa.allergy_id
                WHERE pa.patient_profile_id = pp.id
            ),
            '[]'::jsonb
        )
    """)

    # Migrate existing medical condition names
    op.execute("""
        UPDATE patient_profiles AS pp
        SET medical_conditions = COALESCE(
            (
                SELECT jsonb_agg(mc.name ORDER BY mc.name)
                FROM profile_conditions AS pc
                JOIN medical_conditions AS mc
                    ON mc.id = pc.medical_condition_id
                WHERE pc.patient_profile_id = pp.id
            ),
            '[]'::jsonb
        )
    """)

    # Create GIN indexes
    op.create_index(
        "ix_patient_profiles_allergies_gin",
        "patient_profiles",
        ["allergies"],
        unique=False,
        postgresql_using="gin",
    )

    op.create_index(
        "ix_patient_profiles_medical_conditions_gin",
        "patient_profiles",
        ["medical_conditions"],
        unique=False,
        postgresql_using="gin",
    )

    # Drop association tables first
    op.drop_table("profile_allergies")
    op.drop_table("profile_conditions")

    # Drop master tables afterward
    op.drop_table("allergies")
    op.drop_table("medical_conditions")


def downgrade() -> None:
    raise NotImplementedError(
        "This migration is irreversible because the old allergy "
        "and condition tables have been removed."
    )
