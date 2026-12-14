"""Read the consolidated AWS contract and local YAML files."""

import hashlib
import json
from copy import deepcopy
from functools import lru_cache
from pathlib import Path
from typing import Any

import yaml
from pydantic import ValidationError

from .schemas import ConsolidatedInput

ROOT = Path(__file__).resolve().parents[1]
SETTINGS_PATH = ROOT / "config/settings.yaml"
RULES = {"lipid_profile": ROOT / "hybrid_analysis/rules/cholesterol.yaml"}
REFERENCES_PATH = ROOT / "hybrid_analysis/rules/reference_sources.yaml"


class InputError(ValueError):
    """A structural input error with a safe public message."""


def json_key(value: Any) -> str:
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=True)


def fixture_digest(data: dict) -> str:
    """Fingerprint all fields, allowing AWS report and reading reordering."""
    reports = [
        {**report, "parameters": sorted(report["parameters"], key=json_key)}
        for report in data["reports"]
    ]
    canonical = {**data, "reports": sorted(reports, key=json_key)}
    return hashlib.sha256(json_key(canonical).encode("ascii")).hexdigest()


def _unique_keys(entries: list[tuple[str, Any]]) -> dict:
    result = {}
    for key, value in entries:
        if key in result:
            raise InputError("Malformed JSON: duplicate object key.")
        result[key] = value
    return result


def _invalid_constant(value: str) -> None:
    raise InputError(f"Malformed JSON: nonstandard numeric constant {value}.")


def load_input(source: Path | str | dict) -> dict:
    if isinstance(source, dict):
        data = source
    else:
        try:
            data = json.loads(
                Path(source).read_text(encoding="utf-8-sig"),
                object_pairs_hook=_unique_keys,
                parse_constant=_invalid_constant,
            )
        except (OSError, UnicodeError, json.JSONDecodeError) as exc:
            raise InputError("Unable to read input as UTF-8 AWS JSON.") from exc
    try:
        parsed = ConsolidatedInput.model_validate(data, strict=True)
    except ValidationError as exc:
        paths = ["/".join(map(str, issue["loc"])) or "root" for issue in exc.errors()]
        raise InputError(
            "Unsupported AWS JSON structure at " + ", ".join(paths)
        ) from exc
    patient = parsed.patient_profile_id
    if not patient.strip():
        raise InputError("The patient profile identifier is blank.")
    for report in parsed.reports:
        identifiers = (
            report.patient_profile_id,
            getattr(report.patient_context, "patient_profile_id", None),
        )
        if any(value is not None and value != patient for value in identifiers):
            raise InputError("Mixed-patient reports are not supported.")
    return data


def load_inputs(sources: list[Path | str | dict]) -> tuple[dict, list[str]]:
    if not sources:
        raise InputError("At least one consolidated input is required.")
    payloads = [load_input(source) for source in sources]
    if len(payloads) == 1:
        return payloads[0], count_warnings(payloads[0])
    if len({item["patient_profile_id"] for item in payloads}) != 1:
        raise InputError("Mixed-patient input files are not supported.")
    if len({item.get("analysis_type") for item in payloads} - {None}) > 1:
        raise InputError("Input files disagree on analysis type.")
    payloads.sort(key=json_key)
    warnings = sorted(
        {warning for item in payloads for warning in count_warnings(item)}
    )
    profile = {}
    for field in ("date_of_birth", "age_years", "sex"):
        values = {
            json_key(item["patient_context"][field]): item["patient_context"][field]
            for item in payloads
            if (item.get("patient_context") or {}).get(field) is not None
        }
        if len(values) > 1:
            raise InputError(f"Input files disagree on profile field {field}.")
        if values:
            profile[field] = next(iter(values.values()))
    qualities = [(item.get("data_quality") or {}) for item in payloads]
    quality = {
        "clinical_analysis_allowed": all(
            q.get("clinical_analysis_allowed") is True for q in qualities
        ),
        "trend_analysis_allowed": all(
            q.get("trend_analysis_allowed") is not False for q in qualities
        ),
        "status": "blocked"
        if any(q.get("status") == "blocked" for q in qualities)
        else "combined",
        "upstream_file_quality": qualities,
    }
    combined = {
        **payloads[0],
        "patient_context": profile,
        "analysis_type": next(
            (x["analysis_type"] for x in payloads if x.get("analysis_type")), None
        ),
        "is_synthetic": all(x.get("is_synthetic") is True for x in payloads),
        "data_quality": quality,
        "reports": [report for item in payloads for report in item["reports"]],
    }
    combined["total_reports"] = len(combined["reports"])
    return combined, warnings


def count_warnings(data: dict) -> list[str]:
    readings = [
        reading for report in data["reports"] for reading in report["parameters"]
    ]
    counts = {
        "total_reports": len(data["reports"]),
        "total_parameters": len(readings),
        "technically_valid_parameters": sum(
            isinstance(row, dict) and row.get("technical_validation_passed") is True
            for row in readings
        ),
    }
    declarations = {
        **(data.get("data_quality") or {}),
        "total_reports": data.get("total_reports"),
    }
    return [
        f"Declared {field} differs from the observed count ({actual})."
        for field, actual in counts.items()
        if declarations.get(field) is not None and declarations[field] != actual
    ]


@lru_cache(maxsize=16)
def _parse_yaml(content: str):
    return yaml.safe_load(content)


def load_yaml(path: Path) -> dict:
    try:
        result = deepcopy(_parse_yaml(path.read_text(encoding="utf-8")))
    except (OSError, UnicodeError, yaml.YAMLError) as exc:
        raise InputError(f"Unable to read YAML configuration {path.name}.") from exc
    if not isinstance(result, dict):
        raise InputError(f"Expected a YAML mapping in {path.name}.")
    return result
