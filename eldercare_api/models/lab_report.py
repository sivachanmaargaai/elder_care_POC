from datetime import date, time, datetime
from decimal import Decimal
from uuid import UUID, uuid4

from sqlalchemy import Date, DateTime, Time, ForeignKey, Integer, Numeric, String, Text, Uuid, func
from sqlalchemy import UniqueConstraint, Boolean, text
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column, relationship

from database import Base


class LabReport(Base):
    __tablename__ = "lab_reports"

    extraction_id: Mapped[UUID | None] = mapped_column(Uuid(as_uuid=True), nullable=True)
    confirmed_extraction_snapshot: Mapped[dict | None] = mapped_column(JSONB, nullable=True)
    historical_extraction_evidence: Mapped[dict | None] = mapped_column(JSONB, nullable=True)

    source_verified: Mapped[bool] = mapped_column(
        Boolean, nullable=False,
        default=False, server_default=text("false")
    )

    date_verified: Mapped[bool] = mapped_column(
        Boolean, nullable=False,
        default=False, server_default=text("false")
    )

    patient_identity_verified: Mapped[bool] = mapped_column(
        Boolean, nullable=False,
        default=False, server_default=text("false")
    )

    is_synthetic: Mapped[bool | None] = mapped_column(
        Boolean, nullable=True
    )

    verified_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )

    verified_by: Mapped[int | None] = mapped_column(
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True
    )

    verification_notes: Mapped[str | None] = mapped_column(
        Text, nullable=True
    )

    verification_fingerprint: Mapped[str | None] = mapped_column(
        String(64), nullable=True
    )


    __table_args__ = (
        UniqueConstraint(
            "patient_profile_id",
            "file_sha256",
            name="uq_lab_reports_patient_file_sha256",
        ),
    )

    file_sha256: Mapped[str | None] = mapped_column(
        String(64),
        nullable=True,
    )

    id: Mapped[UUID] = mapped_column(Uuid(as_uuid=True), primary_key=True, default=uuid4)
    patient_profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("patient_profiles.id", ondelete="CASCADE"), nullable=False, index=True
    )
    report_name: Mapped[str] = mapped_column(String(200), nullable=False)
    report_type: Mapped[str] = mapped_column(String(30), nullable=False, index=True)
    laboratory_name: Mapped[str | None] = mapped_column(String(200), nullable=True)
    extracted_patient_context: Mapped[dict | None] = mapped_column(
        JSONB,
        nullable=True,
    )
    report_date: Mapped[date | None] = mapped_column(Date, nullable=True, index=True)
    specimen: Mapped[str | None] = mapped_column(String(120), nullable=True)
    specimen_collection_date: Mapped[date | None] = mapped_column(Date, nullable=True, index=True)
    specimen_collection_time: Mapped[time | None] = mapped_column(Time, nullable=True)
    fasting_status: Mapped[str] = mapped_column(
        String(20), nullable=False, default="UNKNOWN", server_default="UNKNOWN"
    )
    fasting_duration_hours: Mapped[Decimal | None] = mapped_column(Numeric(5, 2), nullable=True)
    original_filename: Mapped[str] = mapped_column(String(255), nullable=False)
    storage_key: Mapped[str] = mapped_column(Text, nullable=False, unique=True)
    mime_type: Mapped[str] = mapped_column(String(100), nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now(), nullable=False
    )

    results: Mapped[list["LabResultRecord"]] = relationship(
        back_populates="lab_report", cascade="all, delete-orphan", passive_deletes=True
    )


class LabResultRecord(Base):
    __tablename__ = "lab_results"

    standardization_method: Mapped[str | None] = mapped_column(
        String(50), nullable=True
    )

    standardization_review_status: Mapped[str] = mapped_column(
        String(20), nullable=False,
        default="pending", server_default="pending"
    )

    result_origin: Mapped[str | None] = mapped_column(
        String(40), nullable=True
    )

    reference_range_verified: Mapped[bool] = mapped_column(
        Boolean, nullable=False,
        default=False, server_default=text("false")
    )

    standardization_reviewed_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )

    standardization_reviewed_by: Mapped[int | None] = mapped_column(
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True
    )


    id: Mapped[UUID] = mapped_column(Uuid(as_uuid=True), primary_key=True, default=uuid4)
    lab_report_id: Mapped[UUID] = mapped_column(
        ForeignKey("lab_reports.id", ondelete="CASCADE"), nullable=False, index=True
    )
    test_name: Mapped[str] = mapped_column(String(200), nullable=False)
    standard_test_name: Mapped[str | None] = mapped_column(String(150), nullable=True, index=True)
    standardization_status: Mapped[str] = mapped_column(String(20), nullable=False, default="needs_review", server_default="needs_review")
    lab_test_catalog_id: Mapped[UUID | None] = mapped_column(
        ForeignKey("lab_test_catalog.id", ondelete="SET NULL"), nullable=True, index=True
    )
    test_date: Mapped[date | None] = mapped_column(Date, nullable=True, index=True)
    value_numeric: Mapped[Decimal | None] = mapped_column(Numeric(20, 8), nullable=True)
    value_text: Mapped[str | None] = mapped_column(Text, nullable=True)
    unit: Mapped[str | None] = mapped_column(String(80), nullable=True)
    reference_ranges: Mapped[list] = mapped_column(JSONB, nullable=False, default=list)
    status: Mapped[str] = mapped_column(String(30), nullable=False, default="unknown")
    abnormal_flag: Mapped[str | None] = mapped_column(String(80), nullable=True)
    components: Mapped[list] = mapped_column(JSONB, nullable=False, default=list)
    specimen: Mapped[str | None] = mapped_column(String(120), nullable=True)
    method: Mapped[str | None] = mapped_column(String(200), nullable=True)
    source_page: Mapped[int | None] = mapped_column(Integer, nullable=True)
    original_text: Mapped[str | None] = mapped_column(Text, nullable=True)
    extraction_confidence: Mapped[float | None] = mapped_column(Numeric(4, 3), nullable=True)
    review_status: Mapped[str] = mapped_column(String(20), nullable=False, default="needs_review")

    lab_report: Mapped[LabReport] = relationship(back_populates="results")
