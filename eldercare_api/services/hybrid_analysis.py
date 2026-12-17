"""Service layer integrating the hybrid medical analysis engine with patient report history."""

from datetime import date
from typing import Any
from uuid import UUID

from fastapi import HTTPException
from sqlalchemy.orm import Session

from core.config import settings as app_settings
from engine.hybrid_analysis import data_loader
from engine.hybrid_analysis.analytical_context_builder import build_context
from engine.hybrid_analysis.data_loader import InputError, load_yaml
from engine.hybrid_analysis.data_normalizer import safe_source
from engine.hybrid_analysis.engine import LIMITATIONS, analyze_reports
from engine.hybrid_analysis.schemas import FinalAnalyticalReport
from services.hybrid_input import build_hybrid_input
from services.patient_report_history import get_patient_report_history


def _empty_analysis_response(
    hybrid_input: dict[str, Any],
    analysis_type: str | None,
) -> dict[str, Any]:
    """Return a schema-valid blocked response when no reports match the query."""
    settings = load_yaml(data_loader.SETTINGS_PATH)
    selected = (
        analysis_type
        if analysis_type is not None
        else hybrid_input.get("analysis_type") or settings["analysis"]["default_type"]
    )
    if selected not in data_loader.RULES:
        return {
            "schema_version": "1.0",
            "analysis_status": "not_configured",
            "analysis_type": selected,
        }

    config = load_yaml(data_loader.RULES[selected])
    reference_catalog = load_yaml(data_loader.REFERENCES_PATH)["sources"]
    catalog = config["parameters"]
    references = [
        {"source_id": source_id, **reference}
        for source_id, reference in reference_catalog.items()
        if any(spec["reference_source"] == source_id for spec in catalog.values())
    ]
    quality = hybrid_input.get("data_quality") or {}
    patient_context = hybrid_input.get("patient_context") or {}
    warnings = list(quality.get("warnings") or [])
    if "No eligible laboratory reports found for analysis." not in warnings:
        warnings.append("No eligible laboratory reports found for analysis.")

    output: dict[str, Any] = {
        "schema_version": "1.0",
        "analysis_status": "blocked",
        "analysis_mode": "standard",
        "is_synthetic": hybrid_input.get("is_synthetic") is True,
        "patient_context": {
            "patient_profile_id": hybrid_input["patient_profile_id"],
            "age_years": patient_context.get("age_years"),
            "sex": patient_context.get("sex"),
            "demographic_resolution": {},
        },
        "analysis_context": {
            "analysis_type": selected,
            "as_of_date": date.today().isoformat(),
            "start_date": None,
            "end_date": None,
            "latest_report_date": None,
            "latest_report_id": None,
            "duration_days": None,
            "total_reports": 0,
            "unique_reports": 0,
            "eligible_reports": 0,
            "reports_analyzed": 0,
            "reports_analyzed_for_poc": 0,
            "total_observations": 0,
            "eligible_observations": 0,
            "observations_analyzed_for_poc": 0,
            "rule_version": config["rule_version"],
        },
        "parameter_analysis": [],
        "combined_abnormalities": {
            "latest_report": [],
            "historical_matched": [],
        },
        "overall_summary": {
            "total_parameters": len(catalog),
            "available_parameters": 0,
            "classified_parameters": 0,
            "within_desired_reference_count": 0,
            "outside_desired_reference_count": 0,
            "missing_parameter_count": len(catalog),
            "not_evaluable_parameter_count": 0,
            "parameters_requiring_attention": [],
        },
        "reference_sources": references,
        "data_quality": {
            "upstream_analysis_status": quality.get("status") or "no_data",
            "upstream_approved_parameters": quality.get("approved_parameters", 0),
            "upstream_quality": safe_source(quality),
            "clinical_verification_status": "not_performed",
            "clinical_analysis_allowed": False,
            "missing_parameters": list(catalog.keys()),
            "warnings": sorted(set(warnings)),
            "input_errors": [],
            "missing_reference_range_units": 0,
            "unsupported_parameters": [],
            "limitations": list(LIMITATIONS),
            "calculation_validation_status": "unavailable",
            "analytical_validation_status": "blocked",
            "verification_errors": [],
        },
        "llm_context": {},
    }
    output["llm_context"] = build_context(output)
    return FinalAnalyticalReport.model_validate(output).model_dump(mode="json")


def _allow_dynamic_synthetic_poc(poc: bool) -> bool:
    """Allow non-fixture synthetic POC inputs only in explicit local development mode."""
    return (
        poc
        and app_settings.app_env.strip().lower() == "development"
        and app_settings.allow_dynamic_synthetic_poc
    )


def analyze_consolidated_payload(
    payload: dict[str, Any],
    *,
    analysis_type: str | None = None,
    poc: bool = False,
) -> dict[str, Any]:
    """Run the hybrid analysis engine on a consolidated AWS-format payload."""
    try:
        return analyze_reports(
            payload,
            analysis_type=analysis_type,
            poc=poc,
            allow_dynamic_synthetic=_allow_dynamic_synthetic_poc(poc),
        )
    except InputError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc


def run_patient_hybrid_analysis(
    db: Session,
    current_user_id: int,
    patient_profile_id: UUID,
    start_date: date | None = None,
    end_date: date | None = None,
    analysis_type: str | None = None,
    poc: bool = False,
) -> dict[str, Any]:
    """Build owner-authorized hybrid input from DB history and run the engine."""
    history = get_patient_report_history(
        db=db,
        current_user_id=current_user_id,
        patient_profile_id=patient_profile_id,
        start_date=start_date,
        end_date=end_date,
        include_hybrid_fields=True,
    )
    excluded = 0
    if _allow_dynamic_synthetic_poc(poc):
        reports = history["reports"]
        synthetic_reports = [
            entry for entry in reports
            if entry["report"]["verification_context"].get("is_synthetic") is True
        ]
        excluded = len(reports) - len(synthetic_reports)
        history = {**history, "reports": synthetic_reports}

    hybrid_input = build_hybrid_input(history)
    if not hybrid_input["reports"]:
        result = _empty_analysis_response(hybrid_input, analysis_type)
    else:
        result = analyze_consolidated_payload(
            hybrid_input,
            analysis_type=analysis_type,
            poc=poc,
        )
    if excluded and "data_quality" in result:
        warning = (
            f"POC Mode excluded {excluded} report(s) because only reports "
            "marked as synthetic are included."
        )
        result["data_quality"]["warnings"].insert(0, warning)
        result["llm_context"]["warnings"].insert(0, warning)
    return result
