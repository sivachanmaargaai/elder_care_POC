"""Add laboratory report verification fields."""

from alembic import op
import sqlalchemy as sa


revision = "e7a91c52d804"
down_revision = "8cd1467e1a92"
branch_labels = None
depends_on = None


def upgrade():

    for name in (
        "source_verified",
        "date_verified",
        "patient_identity_verified",
    ):
        op.add_column(
            "lab_reports",
            sa.Column(
                name,
                sa.Boolean(),
                nullable=False,
                server_default=sa.text("false"),
            )
        )

    op.add_column(
        "lab_reports",
        sa.Column(
            "is_synthetic",
            sa.Boolean(),
            nullable=True,
        )
    )

    op.add_column(
        "lab_reports",
        sa.Column(
            "verified_at",
            sa.DateTime(timezone=True),
            nullable=True,
        )
    )

    op.add_column(
        "lab_reports",
        sa.Column(
            "verified_by",
            sa.Integer(),
            nullable=True,
        )
    )

    op.create_foreign_key(
        "fk_lab_reports_verified_by",
        "lab_reports",
        "users",
        ["verified_by"],
        ["id"],
        ondelete="SET NULL",
    )

    op.add_column(
        "lab_reports",
        sa.Column(
            "verification_notes",
            sa.Text(),
            nullable=True,
        )
    )

    op.add_column(
        "lab_reports",
        sa.Column(
            "verification_fingerprint",
            sa.String(64),
            nullable=True,
        )
    )

    op.add_column(
        "lab_results",
        sa.Column(
            "standardization_method",
            sa.String(50),
            nullable=True,
        )
    )

    op.add_column(
        "lab_results",
        sa.Column(
            "standardization_review_status",
            sa.String(20),
            nullable=False,
            server_default="pending",
        )
    )

    op.add_column(
        "lab_results",
        sa.Column(
            "result_origin",
            sa.String(40),
            nullable=True,
        )
    )

    op.add_column(
        "lab_results",
        sa.Column(
            "reference_range_verified",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("false"),
        )
    )

    op.add_column(
        "lab_results",
        sa.Column(
            "standardization_reviewed_at",
            sa.DateTime(timezone=True),
            nullable=True,
        )
    )

    op.add_column(
        "lab_results",
        sa.Column(
            "standardization_reviewed_by",
            sa.Integer(),
            nullable=True,
        )
    )

    op.create_foreign_key(
        "fk_lab_results_standardization_reviewed_by",
        "lab_results",
        "users",
        ["standardization_reviewed_by"],
        ["id"],
        ondelete="SET NULL",
    )


def downgrade():

    op.drop_constraint(
        "fk_lab_results_standardization_reviewed_by",
        "lab_results",
        type_="foreignkey",
    )

    for name in (
        "standardization_reviewed_by",
        "standardization_reviewed_at",
        "reference_range_verified",
        "result_origin",
        "standardization_review_status",
        "standardization_method",
    ):
        op.drop_column("lab_results", name)

    op.drop_constraint(
        "fk_lab_reports_verified_by",
        "lab_reports",
        type_="foreignkey",
    )

    for name in (
        "verification_fingerprint",
        "verification_notes",
        "verified_by",
        "verified_at",
        "is_synthetic",
        "patient_identity_verified",
        "date_verified",
        "source_verified",
    ):
        op.drop_column("lab_reports", name)
