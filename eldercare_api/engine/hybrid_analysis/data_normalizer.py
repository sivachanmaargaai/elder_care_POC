"""Convert supported AWS values to a small canonical reading representation."""

import hashlib
import math
import re
from datetime import date, time
from decimal import Decimal, InvalidOperation
from typing import Any

from .data_loader import json_key
from .schemas import NormalizedReading, ParameterReading, ReferenceRange

NUMERIC = re.compile(r"[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?")
DATE = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}")
TIME = re.compile(
    r"[0-9]{2}:[0-9]{2}(?::[0-9]{2}(?:\.[0-9]+)?)?(?:Z|[+-][0-9]{2}:[0-9]{2})?"
)


def label(value: Any) -> str:
    return " ".join(value.casefold().split()) if isinstance(value, str) else ""


def numeric(value: Any) -> float | None:
    if isinstance(value, bool) or not isinstance(value, (float, int, str)):
        return None
    try:
        text = str(value).strip()
        if not NUMERIC.fullmatch(text):
            return None
        result = float(Decimal(text))
    except (ValueError, InvalidOperation, OverflowError):
        return None
    return result if math.isfinite(result) and result >= 0 else None


def unit_for(value: Any, expected: str) -> str | None:
    raw = label(value)
    if raw and raw == label(expected):
        return expected
    if expected == "Ratio" and (
        raw in {"dimensionless", "unitless", "1"} or type(value) is int and value == 1
    ):
        return expected
    return None


def normalize_date(value: Any, minimum: date, latest: date) -> str | None:
    if isinstance(value, str) and DATE.fullmatch(value):
        try:
            parsed = date.fromisoformat(value)
            if minimum <= parsed <= latest:
                return parsed.isoformat()
        except ValueError:
            pass
    return None


def normalize_time(value: Any) -> str | None:
    if isinstance(value, str) and TIME.fullmatch(value):
        try:
            return time.fromisoformat(value).isoformat()
        except ValueError:
            pass
    return None


def safe_source(value: Any) -> Any:
    """Represent non-JSON numbers from direct Python callers without losing the flag."""
    if isinstance(value, float) and not math.isfinite(value):
        return str(value)
    if isinstance(value, dict):
        return {key: safe_source(item) for key, item in value.items()}
    if isinstance(value, list):
        return [safe_source(item) for item in value]
    return value


def _date_fields(
    source: dict, fields: tuple, minimum: date, latest: date
) -> tuple[dict, list[str]]:
    dates = {key: normalize_date(source.get(key), minimum, latest) for key in fields}
    warnings = [
        f"Invalid, implausible or future {key}."
        for key in fields
        if source.get(key) not in (None, "") and dates[key] is None
    ]
    return dates, warnings


def _reading(
    raw: Any,
    report: dict,
    aliases: dict,
    catalog: dict,
    dates: dict,
    minimum: date,
    latest: date,
) -> dict:
    errors, warnings = [], []
    if not isinstance(raw, dict):
        errors.append("Malformed parameter entry.")
        raw = {"source_entry": raw}
    source = safe_source(raw)
    reading = ParameterReading.model_validate(raw)
    parameter = aliases.get(label(reading.parameter))
    if not parameter:
        errors.append("Unknown or missing parameter identifier.")
    value = numeric(reading.value)
    if value is None:
        errors.append("Invalid numerical value.")
    unit = unit_for(reading.unit, catalog[parameter]["unit"]) if parameter else None
    if not unit:
        errors.append("Missing or unsupported measurement unit.")
    if raw.get("technical_validation_passed") is False:
        errors.append("Upstream technical validation failed.")
    origin = raw.get("result_origin")
    if origin is not None and label(origin) not in {
        "reported_value",
        "reported_calculation",
        "unknown",
    }:
        warnings.append("Unrecognized result origin; observation excluded.")
        errors.append("Unsupported result origin.")
    test = normalize_date(reading.test_date, minimum, latest)
    collection = report["sample_collection_date"]
    basis = None
    if reading.test_date not in (None, "") and test is None:
        warnings.append(
            "Invalid, implausible or future test_date; chronological analysis unavailable."
        )
    elif collection and (test is None or test == collection):
        basis = "sample_collection_date"
    elif collection and test:
        basis = "test_date"
        warnings.append("Test date identifies a distinct measurement event.")
    elif report["collection_date_invalid"]:
        warnings.append("Invalid collection date; chronological analysis unavailable.")
    elif test and dates["allow_test_date_fallback"]:
        basis = "test_date"
    elif test is None and report["report_date"] and dates["allow_report_date_fallback"]:
        basis = "report_date"
    if not basis:
        warnings.append("No usable chronological date.")
    ranges = []
    if isinstance(reading.reference_ranges, list):
        ranges = [
            ReferenceRange.model_validate(safe_source(item))
            for item in reading.reference_ranges
            if isinstance(item, dict)
        ]
        if len(ranges) != len(reading.reference_ranges):
            warnings.append("Malformed laboratory reference range omitted.")
    elif reading.reference_ranges is not None:
        warnings.append("Malformed laboratory reference ranges omitted.")
    analysis_date = {
        "sample_collection_date": collection,
        "test_date": test,
        "report_date": report["report_date"],
    }.get(basis)
    return NormalizedReading(
        report_id=report["report_id"],
        parameter=parameter,
        value=value,
        unit=unit,
        analysis_date=analysis_date,
        date_basis=basis,
        test_date=test,
        reference_ranges=ranges,
        errors=errors,
        warnings=warnings,
        source=source,
    ).model_dump()


def normalize_reports(
    data: dict, catalog: dict, dates: dict, as_of: date
) -> list[dict]:
    minimum = date.fromisoformat(dates["minimum_date"])
    latest = date.max if dates["allow_future_dates"] else as_of
    aliases = {
        label(name): parameter
        for parameter, spec in catalog.items()
        for name in [parameter, *spec.get("aliases", [])]
    }
    reports = []
    for source in data["reports"]:
        identity = {**source, "parameters": sorted(source["parameters"], key=json_key)}
        signature = hashlib.sha256(json_key(identity).encode("ascii")).hexdigest()
        report_id = source.get("report_id") or f"local-{signature[:20]}"
        normalized, warnings = _date_fields(
            source,
            ("sample_collection_date", "report_date"),
            minimum,
            latest,
        )
        collection_time = normalize_time(source.get("sample_collection_time"))
        if source.get("sample_collection_time") and not collection_time:
            warnings.append("Invalid sample_collection_time.")
        specimen = label(source.get("specimen"))
        fasting = label(source.get("fasting_status")).replace("_", "-")
        fasting = {
            "fasting": "fasting",
            "nonfasting": "non-fasting",
            "non-fasting": "non-fasting",
        }.get(fasting)
        collection_invalid = (
            source.get("sample_collection_date") not in (None, "")
            and not normalized["sample_collection_date"]
        )
        report = {
            **normalized,
            "report_id": report_id,
            "signature": signature,
            "collection_date_invalid": collection_invalid,
            "source_report_id": source.get("report_id"),
            "extraction_id": source.get("extraction_id"),
            "file_name": source.get("file_name"),
            "source_hash": source.get("source_hash") or source.get("file_sha256"),
            "laboratory_name": source.get("laboratory_name"),
            "sample_collection_time": collection_time,
            "specimen": specimen or None,
            "fasting_status": fasting,
            "patient_context": safe_source(source.get("patient_context") or {}),
            "quality": safe_source(source.get("quality") or {}),
            "warnings": warnings,
        }
        report["readings"] = [
            _reading(item, report, aliases, catalog, dates, minimum, latest)
            for item in identity["parameters"]
        ]
        reports.append(report)
    return sorted(
        reports, key=lambda report: (report["report_id"], report["signature"])
    )
