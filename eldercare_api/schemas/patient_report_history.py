from datetime import date, time, datetime
from decimal import Decimal
from typing import Any
from uuid import UUID

from pydantic import BaseModel, ConfigDict


class PatientContextResponse(BaseModel):
    date_of_birth: date | None
    age_years: int | None
    sex: str | None


class ReferenceRangeResponse(BaseModel):
    text: str | None = None
    low: str | None = None
    high: str | None = None
    unit: str | None = None
    applies_to: str | None = None
    comparator: str | None = None

    model_config = ConfigDict(extra="allow")


class ReferenceRangeContextResponse(BaseModel):
    laboratory_reference_available: bool
    laboratory_reference_source: str | None
    laboratory_reference_count: int
    laboratory_reference_verified: bool
    laboratory_reference_included: bool
    configured_reference_source: str | None
    configured_reference_applied: bool


class StandardizationValidationResponse(BaseModel):
    status: str
    catalog_match_valid: bool
    unit_validation_passed: bool
    numeric_value_valid: bool
    expected_units: list[str]
    actual_unit: str | None
    technical_validation_passed: bool
    standardization_approved: bool
    requires_manual_review: bool
    issues: list[str]


class LabParameterHistoryResponse(BaseModel):
    standardization_validation: StandardizationValidationResponse
    reference_range_context: ReferenceRangeContextResponse
    test_name: str
    standard_test_name: str | None
    standardization_status: str | None
    standardization_method: str | None = None
    standardization_review_status: str | None = None
    value_numeric: Decimal | None
    value_text: str | None
    unit: str | None
    result_origin: str | None = None
    status: str | None
    abnormal_flag: str | None
    components: list[dict[str, Any]]
    specimen: str | None
    method: str | None
    source_page: int | None
    original_text: str | None
    extraction_confidence: Decimal | None
    review_status: str | None


class DemographicValidationResponse(BaseModel):
    status: str
    conflicting_fields: list[str]
    missing_fields: list[str]
    warnings: list[str]
    requires_manual_review: bool
    reference_date: date | None
    expected_profile_age: int | None
    reported_age: int | None
    age_based_analysis_allowed: bool
    sex_based_analysis_allowed: bool


class DateValidationResponse(BaseModel):
    status: str
    effective_date: date | None
    date_source: str | None
    source_verified: bool
    issues: list[str]
    requires_manual_review: bool
    trend_analysis_allowed: bool


class DuplicateValidationResponse(BaseModel):
    status: str
    identical_file_detected: bool
    identical_readings_detected: bool
    metadata_conflict_detected: bool
    related_report_ids: list[str]
    issues: list[str]
    requires_manual_review: bool
    independent_analysis_allowed: bool


class AnalysisReadinessResponse(BaseModel):
    status: str
    clinical_analysis_allowed: bool
    age_based_analysis_allowed: bool
    sex_based_analysis_allowed: bool
    trend_analysis_allowed: bool
    independent_analysis_allowed: bool
    total_parameters: int
    technically_valid_parameters: int
    approved_parameters: int
    blocking_issues: list[str]
    warnings: list[str]
    requires_manual_review: bool


class DataQualitySummaryResponse(BaseModel):
    status: str
    total_reports: int
    analysis_ready_reports: int
    blocked_reports: int
    total_parameters: int
    technically_valid_parameters: int
    approved_parameters: int
    requires_manual_review: bool


class VerificationContextResponse(BaseModel):

    verification_status: str
    verification_current: bool
    source_verified: bool
    date_verified: bool
    patient_identity_verified: bool
    is_synthetic: bool | None
    data_classification: str
    verified_at: datetime | None
    verified_by: int | None
    requires_manual_review: bool


class ReportHistoryData(BaseModel):
    verification_context: VerificationContextResponse

    analysis_readiness: AnalysisReadinessResponse
    report_name: str
    report_type: str
    laboratory_name: str | None
    report_date: date | None
    sample_collection_date: date | None
    patient_context: PatientContextResponse | None = None
    demographic_validation: DemographicValidationResponse
    sample_collection_time: time | None
    date_review_status: str | None = None
    date_validation: DateValidationResponse
    duplicate_validation: DuplicateValidationResponse
    fasting_status: str
    fasting_duration_hours: Decimal | None
    specimen: str | None
    parameters: list[LabParameterHistoryResponse]


class PatientReportHistoryItem(BaseModel):
    patient_profile_id: UUID
    report_id: str
    file_name: str
    file_type: str
    extraction_status: str
    requested_report_type: str | None = None
    detected_report_type: str
    message: str
    patient_context: PatientContextResponse
    report: ReportHistoryData


class PatientReportHistoryQuery(BaseModel):
    patient_profile_id: UUID
    start_date: date | None = None
    end_date: date | None = None
class CombinedPatientReportItem(BaseModel):
    report_id: str
    file_name: str
    report: ReportHistoryData


class CombinedPatientReportHistoryResponse(BaseModel):
    data_quality_summary: DataQualitySummaryResponse
    patient_profile_id: UUID
    patient_context: PatientContextResponse
    total_reports: int
    reports: list[CombinedPatientReportItem]
