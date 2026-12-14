"""Add laboratory report verification audit history."""

from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

revision = "b9d42f81c603"
down_revision = "e7a91c52d804"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "lab_verification_audit",
        sa.Column(
            "id",
            postgresql.UUID(as_uuid=True),
            primary_key=True,
        ),
        sa.Column(
            "lab_report_id",
            postgresql.UUID(as_uuid=True),
            nullable=False,
        ),
        sa.Column(
            "reviewer_user_id",
            sa.Integer(),
            nullable=False,
        ),
        sa.Column(
            "action",
            sa.String(50),
            nullable=False,
        ),
        sa.Column(
            "fingerprint",
            sa.String(64),
            nullable=False,
        ),
        sa.Column(
            "details",
            postgresql.JSONB(),
            nullable=False,
        ),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.func.now(),
            nullable=False,
        ),
    )

    op.create_index(
        "ix_lab_verification_audit_report",
        "lab_verification_audit",
        ["lab_report_id"],
    )


def downgrade():
    op.drop_index(
        "ix_lab_verification_audit_report",
        table_name="lab_verification_audit",
    )

    op.drop_table("lab_verification_audit")
