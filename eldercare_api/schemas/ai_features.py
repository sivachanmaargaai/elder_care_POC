from datetime import date, time, datetime
from decimal import Decimal
from typing import Literal
from uuid import UUID
import re
from pydantic import BaseModel, ConfigDict, Field,model_validator,field_validator

LabReportType = Literal[
    "blood", "urine", "stool", "culture", "serology",
    "hormone", "coagulation", "other", "unknown",
]
LabResultStatus = Literal[
    "normal", "high", "low", "critical_high", "critical_low",
    "positive", "negative", "reactive", "non_reactive",
    "abnormal", "unknown",
]
ReviewStatus = Literal["reviewed", "needs_review", "unreadable"]
FastingStatus = Literal["FASTING", "NON_FASTING", "UNKNOWN"]


class LabReferenceRange(BaseModel):
    model_config = ConfigDict(extra="forbid")

    text: str | None = None
    low: Decimal | None = None
    high: Decimal | None = None
    unit: str | None = None
    applies_to: str | None = None
    comparator: Literal["<", "<=", ">", ">=", "=", "between"] | None = None

    @model_validator(mode="before")
    @classmethod
    def separate_reference_footnotes(cls, value):
        if not isinstance(value, dict):
            return value

        result = dict(value)

        for bound in ("low", "high"):
            raw = result.get(bound)

            if not isinstance(raw, str):
                continue

            match = re.fullmatch(
                r"\s*([+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?)\s*[*†‡]+\s*",
                raw,
            )

            if match is None:
                continue

            result[bound] = match.group(1)

            original = result.get("text")

            if not original:
                result["text"] = f"{bound}: {raw}"
            elif raw.strip() not in original:
                result["text"] = f"{original} ({bound}: {raw})"

        return result


class LabResultComponent(BaseModel):
    model_config = ConfigDict(extra="forbid")
    name: str = Field(min_length=1, max_length=200)
    value_numeric: Decimal | None = None
    value_text: str | None = None
    unit: str | None = None
    reference_ranges: list[LabReferenceRange] = Field(default_factory=list)
    status: LabResultStatus = "unknown"
    abnormal_flag: str | None = None
    original_text: str | None = None
    extraction_confidence: float | None = Field(default=None, ge=0, le=1)
    review_status: ReviewStatus = "needs_review"


class LabResult(BaseModel):
    model_config = ConfigDict(extra="forbid")

    result_origin: Literal[
        "reported_value",
        "reported_calculation",
        "unknown",
    ] = "unknown"

    test_name: str = Field(min_length=1, max_length=200)
    standard_test_name: str | None = Field(default=None, max_length=150)
    standardization_status: Literal["matched", "needs_review"] = "needs_review"
    test_date: date | None = None
    value_numeric: Decimal | None = None
    value_text: str | None = None
    unit: str | None = None
    reference_ranges: list[LabReferenceRange] = Field(default_factory=list)
    status: LabResultStatus = "unknown"
    abnormal_flag: str | None = None
    components: list[LabResultComponent] = Field(default_factory=list)
    specimen: str | None = None
    method: str | None = None
    source_page: int | None = Field(default=None, ge=1)
    original_text: str | None = None
    extraction_confidence: float | None = Field(default=None, ge=0, le=1)
    review_status: ReviewStatus = "needs_review"

class ExtractedPatientContext(BaseModel):
    model_config = ConfigDict(extra="forbid")

    patient_name: str | None = None
    date_of_birth: date | None = None
    age_years: int | None = Field(
        default=None,
        ge=0,
        le=130,
    )
    sex: str | None = None
class LabReportData(BaseModel):
    """Single shared extraction, Flutter-editing and confirmation contract."""

    model_config = ConfigDict(extra="forbid")

    is_synthetic: bool | None = None


    report_name: str = Field(
        default="Unknown",
        min_length=1,
        max_length=200
    )

    report_type: LabReportType = "unknown"
    laboratory_name: str | None = Field(default=None, max_length=200)
    report_date: date | None = None
    specimen: str | None = None
    specimen_collection_date: date | None = None
    specimen_collection_time: time | None = None
    fasting_status: FastingStatus = "UNKNOWN"
    patient_context: ExtractedPatientContext = Field(
        default_factory=ExtractedPatientContext
    )
    fasting_duration_hours: Decimal | None = Field(
        default=None,
        ge=0,
        le=48
    )

    parameters: list[LabResult] = Field(default_factory=list)

    @field_validator(
        "report_date",
        "specimen_collection_date",
        mode="after",
    )
    @classmethod
    def validate_report_dates(cls, value):
        if value is None:
            return None

        if value.year < 1900:
            return None

        if value > date.today():
            return None

        return value

class LabReportExtractionResponse(BaseModel):
    can_confirm_without_file: bool = False
    extraction_id: UUID
    patient_profile_id: UUID
    file_name: str
    file_type: str
    extraction_status: Literal["completed"]
    requested_report_type: str
    detected_report_type: LabReportType
    message: str
    report: LabReportData


class LabReportConfirmationResponse(BaseModel):
    lab_report_id: UUID
    patient_profile_id: UUID
    report_type: LabReportType
    report_name: str
    results_saved: int
    file_name: str
    message: str
    created_at: datetime
