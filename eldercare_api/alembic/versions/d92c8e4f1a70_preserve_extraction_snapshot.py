"""Preserve confirmed extraction and separately identified historical evidence."""
from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects.postgresql import JSONB

revision = 'd92c8e4f1a70'
down_revision = 'b9d42f81c603'
branch_labels = None
depends_on = None


def upgrade():
    op.add_column('lab_reports', sa.Column('extraction_id', sa.Uuid(), nullable=True))
    op.add_column('lab_reports', sa.Column('confirmed_extraction_snapshot', JSONB(), nullable=True))
    op.add_column('lab_reports', sa.Column('historical_extraction_evidence', JSONB(), nullable=True))


def downgrade():
    op.drop_column('lab_reports', 'historical_extraction_evidence')
    op.drop_column('lab_reports', 'confirmed_extraction_snapshot')
    op.drop_column('lab_reports', 'extraction_id')
