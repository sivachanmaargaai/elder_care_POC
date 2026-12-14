"""Structural boundaries deliberately leave individual AWS fields permissive."""

from typing import Any, Literal

from pydantic import BaseModel, ConfigDict, Field, JsonValue


class SourceModel(BaseModel):
    model_config = ConfigDict(extra="allow")


class PatientContext(SourceModel):
    date_of_birth: Any = None
    age_years: Any = None
    sex: Any = None


class ReferenceRange(SourceModel):
    text: Any = None
    comparator: Any = None
    low: Any = None
    high: Any = None
    unit: Any = None


class ParameterReading(SourceModel):
    parameter: Any = None
    value: Any = None
    unit: Any = None
    test_date: Any = None
    reference_ranges: Any = None


class Report(SourceModel):
    report_id: str | None = None
    extraction_id: str | None = None
    file_name: str | None = None
    patient_profile_id: str | None = None
    patient_context: PatientContext | None = None
    quality: dict | None = None
    parameters: list[Any]


class ConsolidatedInput(SourceModel):
    schema_version: Literal["1.0"]
    analysis_type: str | None = None
    patient_profile_id: str = Field(min_length=1)
    is_synthetic: bool | None = None
    patient_context: PatientContext | None = None
    data_quality: dict | None = None
    total_reports: Any = None
    reports: list[Report] = Field(min_length=1)


class NormalizedReading(BaseModel):
    report_id: str
    parameter: str | None
    value: float | None
    unit: str | None
    test_date: str | None
    analysis_date: str | None
    date_basis: str | None
    reference_ranges: list[ReferenceRange]
    errors: list[str]
    warnings: list[str]
    source: dict


class ValidationResult(BaseModel):
    warnings: list[str]
    errors: list[str]
    demographic_resolution: dict
    unsupported_parameters: list[str]
    missing_reference_range_units: int


class ParameterAnalysis(BaseModel):
    model_config = ConfigDict(extra="allow")
    parameter: str
    display_name: str
    description: str
    unit: str
    availability_status: Literal[
        "available", "historical_only", "missing", "not_evaluable"
    ]
    total_readings: int = Field(ge=0)
    historical_readings: list[dict[str, JsonValue]]
    calculation_validation_status: Literal["validated", "invalid", "unavailable"]


class FinalAnalyticalReport(BaseModel):
    schema_version: Literal["1.0"]
    analysis_status: Literal["completed", "partial", "blocked", "invalid"]
    analysis_mode: Literal["standard", "synthetic_poc"]
    is_synthetic: bool
    patient_context: dict[str, JsonValue]
    analysis_context: dict[str, JsonValue]
    parameter_analysis: list[ParameterAnalysis]
    combined_abnormalities: dict[str, JsonValue]
    overall_summary: dict[str, JsonValue]
    reference_sources: list[dict[str, JsonValue]]
    data_quality: dict[str, JsonValue]
    llm_context: dict[str, JsonValue]
