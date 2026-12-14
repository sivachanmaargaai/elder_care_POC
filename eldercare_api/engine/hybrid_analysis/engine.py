"""Public backend entry point and analytical pipeline."""

from copy import deepcopy
from datetime import date

from pydantic import ValidationError

from . import data_loader
from .analytical_context_builder import build_context
from .data_loader import InputError, load_input, load_yaml
from .data_normalizer import normalize_reports, safe_source
from .data_validator import validate_reports
from .result_merger import merge_results, summarize_current
from .result_validator import verify_results
from .rule_engine import classify, evaluate_combined, validate_rules
from .schemas import FinalAnalyticalReport
from .time_series_builder import build_time_series, latest_report

LIMITATIONS = [
    "Configured reference categories are general laboratory references.",
    "LDL/HDL ratio categories describe this ratio only.",
    "Combined findings describe co-occurring laboratory observations.",
    "Trend tolerance describes engineering precision.",
    "Some chronological comparisons require a usable date and distinguishable observations.",
]


def analyze_reports(
    data: dict,
    analysis_type: str | None = None,
    *,
    poc: bool = False,
    allow_dynamic_synthetic: bool = False,
) -> dict:
    report, _ = analyze_reports_with_artifacts(
        data,
        analysis_type,
        poc=poc,
        allow_dynamic_synthetic=allow_dynamic_synthetic,
        include_artifacts=False,
    )
    return report


def analyze_reports_with_artifacts(
    data: dict,
    analysis_type: str | None = None,
    *,
    poc: bool = False,
    as_of: date | None = None,
    input_warnings: list[str] | None = None,
    include_artifacts: bool = True,
    allow_dynamic_synthetic: bool = False,
) -> tuple[dict, dict]:
    data = load_input(data)
    settings = load_yaml(data_loader.SETTINGS_PATH)
    selected = (
        analysis_type
        if analysis_type is not None
        else data.get("analysis_type") or settings["analysis"]["default_type"]
    )
    if selected not in data_loader.RULES:
        return {
            "schema_version": "1.0",
            "analysis_status": "not_configured",
            "analysis_type": selected,
        }, {}
    config = load_yaml(data_loader.RULES[selected])
    reference_catalog = load_yaml(data_loader.REFERENCES_PATH)["sources"]
    validate_rules(config, reference_catalog, selected)
    as_of = as_of or date.today()
    patient = data["patient_profile_id"]
    catalog = config["parameters"]
    reports = normalize_reports(data, catalog, settings["dates"], as_of)
    validation, authorized = validate_reports(
        data,
        reports,
        config,
        settings,
        as_of,
        poc,
        allow_dynamic_synthetic=allow_dynamic_synthetic,
    )
    validation["warnings"] = sorted(
        set(
            validation["warnings"]
            + data_loader.count_warnings(data)
            + (input_warnings or [])
        )
    )
    latest = latest_report(reports)
    latest_id = latest["report_id"] if latest else None
    for report in reports:
        for row in report["readings"]:
            if row["parameter"] is not None:
                row.update(
                    classify(
                        row,
                        catalog[row["parameter"]],
                        config["rule_version"],
                        authorized,
                    )
                )
    frame, observations = build_time_series(patient, reports)
    combined = evaluate_combined(reports, config["combined_rules"], latest_id)
    params = merge_results(
        catalog, reports, observations, frame, latest, settings["statistics"]
    )
    days = sorted(
        {row["analysis_date"] for row in observations if row["analysis_date"]}
    )
    report_count = sum(report["eligible"] for report in reports)
    quality = data.get("data_quality") or {}
    demographics = validation["demographic_resolution"]
    references = [
        {"source_id": source_id, **reference}
        for source_id, reference in reference_catalog.items()
        if any(spec["reference_source"] == source_id for spec in catalog.values())
    ]
    status = (
        "blocked"
        if not observations
        else "partial"
        if any(
            p["classification_status"]
            in {
                "missing",
                "invalid",
                "not_evaluable",
                "context_required",
                "classification_requires_review",
            }
            for p in params
        )
        else "completed"
    )
    output = {
        "schema_version": "1.0",
        "analysis_status": status,
        "analysis_mode": "synthetic_poc" if authorized else "standard",
        "is_synthetic": data.get("is_synthetic") is True,
        "patient_context": {
            "patient_profile_id": patient,
            "age_years": demographics["age_years"],
            "sex": demographics["sex"],
            "demographic_resolution": demographics,
        },
        "analysis_context": {
            "analysis_type": selected,
            "as_of_date": as_of.isoformat(),
            "start_date": days[0] if days else None,
            "end_date": days[-1] if days else None,
            "latest_report_date": latest["event_date"] if latest else None,
            "latest_report_id": latest_id,
            "duration_days": (
                date.fromisoformat(days[-1]) - date.fromisoformat(days[0])
            ).days
            if days
            else None,
            "total_reports": len(reports),
            "unique_reports": sum(
                item["duplicate_status"] == "unique" for item in reports
            ),
            "eligible_reports": report_count,
            "reports_analyzed": len({row["report_id"] for row in observations}),
            "reports_analyzed_for_poc": len({row["report_id"] for row in observations})
            if authorized
            else 0,
            "total_observations": sum(len(item["readings"]) for item in reports),
            "eligible_observations": len(observations),
            "observations_analyzed_for_poc": len(observations) if authorized else 0,
            "rule_version": config["rule_version"],
        },
        "parameter_analysis": params,
        "combined_abnormalities": combined,
        "overall_summary": summarize_current(params),
        "reference_sources": references,
        "data_quality": {
            "upstream_analysis_status": quality.get("status"),
            "upstream_approved_parameters": quality.get("approved_parameters"),
            "upstream_quality": safe_source(quality),
            "clinical_verification_status": "not_performed",
            "clinical_analysis_allowed": not poc
            and data.get("is_synthetic") is not True
            and quality.get("clinical_analysis_allowed") is True
            and quality.get("status") != "blocked",
            "missing_parameters": [
                p["parameter"]
                for p in params
                if p["classification_status"] == "missing"
            ],
            "warnings": validation["warnings"],
            "input_errors": validation["errors"],
            "missing_reference_range_units": validation[
                "missing_reference_range_units"
            ],
            "unsupported_parameters": validation["unsupported_parameters"],
            "limitations": (
                ["Synthetic data intended for software testing only."]
                if authorized
                else []
            )
            + LIMITATIONS,
        },
        "llm_context": {},
    }
    issues = verify_results(
        output, reports, observations, config, settings["statistics"]
    )
    analytical_status = (
        "failed"
        if issues
        else "blocked"
        if not observations
        else ("validated_for_poc" if authorized else "validated")
    )
    output["data_quality"].update(
        calculation_validation_status="invalid"
        if issues
        else "validated"
        if observations
        else "unavailable",
        analytical_validation_status=analytical_status,
        verification_errors=issues,
    )
    if issues:
        output["analysis_status"] = "invalid"
    output["llm_context"] = build_context(output)
    try:
        final = FinalAnalyticalReport.model_validate(output).model_dump(mode="json")
    except ValidationError as exc:
        raise InputError(
            "Generated analysis does not match the final JSON schema."
        ) from exc
    if not include_artifacts:
        return final, {}
    artifacts = {
        "normalized_readings.json": deepcopy(reports),
        "validation_report.json": {
            **validation,
            "analytical_validation_status": analytical_status,
            "verification_errors": issues,
            "reports": [
                {
                    "report_id": report["report_id"],
                    "duplicate_status": report["duplicate_status"],
                    "eligible": report["eligible"],
                    "upstream_quality": report["quality"],
                    "warnings": report["warnings"],
                    "observations": [
                        {
                            "parameter": row["parameter"],
                            "status": row["validation_status"],
                            "errors": row["errors"],
                            "warnings": row["warnings"],
                        }
                        for row in report["readings"]
                    ],
                }
                for report in reports
            ],
        },
        "time_series.csv": frame,
        "rule_based_results.json": [
            {
                key: row.get(key)
                for key in (
                    "report_id",
                    "parameter",
                    "value",
                    "analysis_date",
                    "classification",
                    "classification_status",
                    "configured_reference_range",
                    "reference_source_id",
                    "rule_id",
                    "rule_version",
                    "requires_attention",
                    "attention_reason",
                    "applicability_reason",
                    "analysis_use",
                    "laboratory_reference_status",
                )
            }
            for report in reports
            for row in report["readings"]
            if row["parameter"] is not None
        ],
        "statistical_results.json": [
            {
                key: value
                for key, value in param.items()
                if key
                in {
                    "parameter",
                    "total_readings",
                    "first_reading",
                    "previous_reading",
                    "latest_reading",
                    "latest_reading_date",
                    "absolute_change",
                    "recent_absolute_change",
                    "overall_change_percent",
                    "recent_change_percent",
                    "duration_days",
                    "rate_per_day",
                    "rate_per_30_days",
                    "overall_direction",
                    "trend_pattern",
                    "regression_slope_per_day",
                    "r_squared",
                    "descriptive_statistics",
                    "chronological_status",
                    "calculation_validation_status",
                }
            }
            for param in params
        ],
        "combined_abnormalities.json": combined,
        "merged_analysis.json": params,
    }
    return final, artifacts
