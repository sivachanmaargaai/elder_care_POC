from datetime import date, time, datetime
from decimal import Decimal
from uuid import UUID

from pydantic import BaseModel, ConfigDict


class LabReportListItem(BaseModel):
    id: UUID
    patient_profile_id: UUID
    report_name: str
    report_type: str
    laboratory_name: str | None
    report_date: date | None
    specimen: str | None
    specimen_collection_date: date | None
    specimen_collection_time: time | None
    fasting_status: str
    fasting_duration_hours: Decimal | None
    original_filename: str
    mime_type: str
    created_at: datetime
    updated_at: datetime
    model_config = ConfigDict(from_attributes=True)


class LabReportDetail(LabReportListItem):
    pass


class LabTestResultResponse(BaseModel):
    id: UUID
    lab_report_id: UUID
    test_name: str
    standard_test_name: str | None
    standardization_status: str
    lab_test_catalog_id: UUID | None
    test_date: date | None
    value_numeric: Decimal | None
    value_text: str | None
    unit: str | None
    reference_ranges: list
    status: str
    abnormal_flag: str | None
    components: list
    specimen: str | None
    method: str | None
    source_page: int | None
    original_text: str | None
    extraction_confidence: Decimal | None
    review_status: str
    model_config = ConfigDict(from_attributes=True)
