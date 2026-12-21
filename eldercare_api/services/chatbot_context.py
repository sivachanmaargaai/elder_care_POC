"""Build the chatbot's knowledge from the live, owner-scoped analytical report."""

import json
from typing import Any

from fastapi import HTTPException

from services.hybrid_analysis import run_patient_hybrid_analysis


MAX_CONTEXT_BYTES = 600_000
MAX_HISTORY_BYTES = 40_000
MAX_HISTORY_MESSAGES = 20
REPORT_ID_FIELDS = {"report_id", "source_report_id", "current_report_id", "latest_report_id"}
PRIVATE_FIELDS = {
    "patient_profile_id", "patient_id", "user_id", "extraction_id", "file_name",
    "filename", "laboratory_name", "date_of_birth", "compatible_birth_interval",
    "full_name", "patient_name", "email", "phone_number", "abha_number",
    "source_hash", "file_sha256", "storage_key", "method",
}


def json_text(value: Any) -> str:
    return json.dumps(value, ensure_ascii=False, allow_nan=False, separators=(",", ":"))


def _report_labels(report: dict) -> dict[str, str]:
    dates: dict[str, str] = {}
    for parameter in report.get("parameter_analysis", []):
        for reading in parameter.get("historical_readings", []):
            report_id = reading.get("source_report_id")
            if report_id:
                day = reading.get("date") or "9999-12-31"
                dates[report_id] = min(dates.get(report_id, day), day)
    return {
        report_id: f"Report {index}"
        for index, report_id in enumerate(sorted(dates, key=lambda key: (dates[key], key)), 1)
    }


def _sanitize(value: Any, labels: dict[str, str]) -> Any:
    if isinstance(value, list):
        return [_sanitize(item, labels) for item in value]
    if isinstance(value, dict):
        cleaned = {}
        for key, item in value.items():
            if key in PRIVATE_FIELDS:
                continue
            if key in REPORT_ID_FIELDS:
                cleaned[key.replace("_id", "_label")] = labels.get(item) if isinstance(item, str) else None
            else:
                cleaned[key] = _sanitize(item, labels)
        return cleaned
    return value


def build_chatbot_context(report: dict, *, poc: bool) -> dict:
    """Preserve analytical facts, enforce readiness and remove identifying metadata."""
    quality = report.get("data_quality") or {}
    readiness = report.get("llm_context") or {}
    if report.get("analysis_status") not in {"completed", "partial"}:
        raise HTTPException(409, "No eligible, validated laboratory analysis is available for this chat.")

    if poc:
        ready = (
            report.get("is_synthetic") is True
            and report.get("analysis_mode") == "synthetic_poc"
            and quality.get("analytical_validation_status") == "validated_for_poc"
            and readiness.get("ready_for_synthetic_llm_test") is True
        )
    else:
        ready = (
            report.get("is_synthetic") is False
            and report.get("analysis_mode") == "standard"
            and quality.get("analytical_validation_status") == "validated"
            and quality.get("clinical_analysis_allowed") is True
            and readiness.get("ready_for_patient_facing_llm") is True
        )
    if not ready or quality.get("calculation_validation_status") != "validated":
        raise HTTPException(409, "The analytical report is not authorized for chatbot use in this mode.")

    labels = _report_labels(report)
    # All factual summary inputs already exist in the full report. Keep its readiness
    # metadata without transmitting a duplicate copy of the parameter history.
    knowledge = {
        **report,
        "llm_context": {
            key: readiness[key]
            for key in ("purpose", "is_synthetic", "ready_for_synthetic_llm_test",
                        "ready_for_patient_facing_llm", "warnings", "limitations")
            if key in readiness
        },
    }
    context = _sanitize(knowledge, labels)

    # The possible birth date itself and its observed values are identifying.
    resolution = context.get("patient_context", {}).get("demographic_resolution", {})
    original_dob = report.get("patient_context", {}).get("demographic_resolution", {}).get("fields", {}).get("date_of_birth")
    if isinstance(original_dob, dict):
        resolution.setdefault("fields", {})["birth_date_consistency"] = {
            key: original_dob[key]
            for key in ("status", "supporting_reports", "valid_observations", "agreement_percentage")
            if key in original_dob
        }

    if len(json_text(context).encode("utf-8")) > MAX_CONTEXT_BYTES:
        raise HTTPException(413, "The analytical report is too large for a single chatbot request.")
    return context


def load_chatbot_context(db, *, user_id, patient_profile_id, poc: bool) -> dict:
    report = run_patient_hybrid_analysis(
        db=db, current_user_id=user_id, patient_profile_id=patient_profile_id, poc=poc,
    )
    return build_chatbot_context(report, poc=poc)


def bounded_history(messages) -> list[dict[str, str]]:
    """Retain complete recent user/assistant turns within a fixed UTF-8 budget."""
    history = []
    size = 0
    recent = list(messages)[-MAX_HISTORY_MESSAGES:]
    for index in range(len(recent) - 2, -1, -2):
        user, assistant = recent[index:index + 2]
        if (user.role, assistant.role) != ("user", "assistant"):
            break
        pair = [{"role": item.role, "content": item.content} for item in (user, assistant)]
        size += len(json_text(pair).encode("utf-8"))
        if size > MAX_HISTORY_BYTES:
            break
        history[0:0] = pair
    return history
