"""Validate declarative rules and evaluate eligible observations."""

from itertools import combinations
from math import inf, isfinite

from .data_loader import InputError
from .data_normalizer import label, unit_for


def bands_for(spec: dict) -> list:
    bands = spec["classifications"]
    return list(bands.values()) if isinstance(bands, dict) else [bands]


def matches(value: float, band: dict) -> bool:
    lower, upper = band.get("lower", -inf), band.get("upper", inf)
    return (value > lower or value == lower and band.get("lower_inclusive", True)) and (
        value < upper or value == upper and band.get("upper_inclusive", False)
    )


def _validate_bands(bands: list) -> set:
    if not isinstance(bands, list) or not bands:
        raise ValueError("Classification bands must be a nonempty list.")
    names = set()
    for band in bands:
        name = band["name"]
        if not isinstance(name, str) or not name or name in names:
            raise ValueError("Invalid or repeated classification name.")
        names.add(name)
        for field in ("lower", "upper"):
            if field in band and (
                type(band[field]) not in {int, float} or not isfinite(band[field])
            ):
                raise ValueError("Classification bounds must be finite numbers.")
            if (
                f"{field}_inclusive" in band
                and type(band[f"{field}_inclusive"]) is not bool
            ):
                raise ValueError("Inclusivity flags must be boolean.")
        lo, hi = band.get("lower", -inf), band.get("upper", inf)
        if lo > hi or lo == hi and not matches(lo, band):
            raise ValueError("Classification range is empty.")
    for left, right in combinations(bands, 2):
        start = max(left.get("lower", -inf), right.get("lower", -inf))
        end = min(left.get("upper", inf), right.get("upper", inf))
        if (
            start < end
            or start == end
            and matches(start, left)
            and matches(start, right)
        ):
            raise ValueError("Classification ranges overlap.")
    return names


def validate_rules(config: dict, references: dict, analysis_type: str) -> None:
    try:
        if config["analysis_type"] != analysis_type or not isinstance(
            config["rule_version"], str
        ):
            raise ValueError("Wrong analysis type or invalid rule version.")
        catalog = config["parameters"]
        if not isinstance(catalog, dict) or not catalog:
            raise ValueError("A nonempty parameter catalog is required.")
        aliases, categories = {}, {}
        for parameter, spec in catalog.items():
            for key in ("display_name", "description", "unit"):
                if not isinstance(spec[key], str) or not spec[key]:
                    raise ValueError(f"Missing or invalid {key}.")
            if not isinstance(spec.get("aliases", []), list):
                raise TypeError("Expected a list of aliases.")
            if type(spec["minimum_age"]) is not int or spec["minimum_age"] < 0:
                raise ValueError("Expected a nonnegative minimum age.")
            if spec["direction_toward_preferred_range"] not in (
                "Increasing",
                "Decreasing",
            ):
                raise ValueError("Invalid direction toward the preferred range.")
            if parameter not in references[spec["reference_source"]]["parameters"]:
                raise ValueError("Reference source does not cover the parameter.")
            for token in [parameter, *spec.get("aliases", [])]:
                name = label(token)
                if not name or aliases.setdefault(name, parameter) != parameter:
                    raise ValueError("Empty or ambiguous parameter alias.")
            categories[parameter] = set()
            for bands in bands_for(spec):
                names = _validate_bands(bands)
                preferred = spec["preferred_categories"]
                if (
                    not isinstance(preferred, list)
                    or not preferred
                    or not set(preferred) <= names
                ):
                    raise ValueError(
                        "Preferred categories must exist in every context."
                    )
                categories[parameter].update(names)
            if not categories[parameter]:
                raise ValueError("Missing classification categories.")
            formula = spec.get("consistency")
            if formula and (
                formula["operation"] not in {"difference", "ratio"}
                or len(formula["operands"]) != 2
                or not all(
                    key in catalog and key != parameter for key in formula["operands"]
                )
            ):
                raise ValueError("Invalid mathematical consistency rule.")
        ids = set()
        for rule in config["combined_rules"]:
            if rule["id"] in ids or len(rule["conditions"]) < 2 or not rule["finding"]:
                raise ValueError("Invalid or repeated combined rule.")
            ids.add(rule["id"])
            for parameter, allowed in rule["conditions"].items():
                if not allowed or not set(allowed) <= categories[parameter]:
                    raise ValueError("Combined rule references an unknown category.")
    except (KeyError, TypeError, ValueError, AttributeError) as exc:
        raise InputError(f"Invalid rule configuration: {exc}") from exc


def _display_band(band: dict, unit: str) -> str:
    lower = band.get("lower")
    upper = band.get("upper")
    lo = (
        ""
        if lower is None
        else f"{'>=' if band.get('lower_inclusive', True) else '>'}{lower:g}"
    )
    hi = (
        ""
        if upper is None
        else f"{'<=' if band.get('upper_inclusive', False) else '<'}{upper:g}"
    )
    return f"{' and '.join(filter(None, [lo, hi]))} {unit}".strip()


def laboratory_context(row: dict, spec: dict) -> dict:
    ranges = row["reference_ranges"]
    if not ranges:
        status = "unavailable"
    elif any(band["unit"] in (None, "") for band in ranges):
        status = "unit_unknown"
    elif not all(unit_for(band["unit"], spec["unit"]) for band in ranges):
        status = "unit_incompatible"
    else:
        status = "reported_range_available"
    return {
        "laboratory_reference_ranges": ranges,
        "laboratory_reference_range": ranges[0]["text"] if ranges else None,
        "laboratory_reference_status": status,
        "reported_status": row["source"].get("reported_status"),
    }


def classify(row: dict, spec: dict, version: str, poc: bool) -> dict:
    parameter = row["parameter"]
    classifications = spec["classifications"]
    sex_specific = isinstance(classifications, dict)
    bands = classifications.get(row["sex"], []) if sex_specific else classifications
    result = {
        "parameter": parameter,
        "classification": None,
        "classification_status": "not_evaluable",
        "configured_desirable_range": " or ".join(
            _display_band(band, spec["unit"])
            for band in bands
            if band["name"] in spec["preferred_categories"]
        )
        or None,
        "configured_reference_range": None,
        "reference_source_id": spec["reference_source"],
        "rule_id": None,
        "rule_version": version,
        "requires_attention": None,
        "attention_reason": None,
        "applicability_reason": None,
        "rule_context": {
            key: row[key]
            for key, required in (
                ("sex", sex_specific),
                ("specimen", spec.get("specimen")),
                ("fasting_status", spec.get("fasting")),
            )
            if required
        },
        **laboratory_context(row, spec),
        "reported_value": row["value"],
        "analysis_use": "synthetic_poc" if poc else "standard",
    }
    if row["unit"] != spec["unit"] or row["errors"]:
        result.update(
            classification_status="invalid", applicability_reason="Invalid measurement."
        )
    elif not row["eligible"]:
        result["applicability_reason"] = (
            "Observation is excluded by validation or upstream restrictions."
        )
    elif (
        row["age_at_collection"] is None
        or not bands
        or any(
            required and row[field] is None
            for field, required in (
                ("specimen", spec.get("specimen")),
                ("fasting_status", spec.get("fasting")),
            )
        )
    ):
        result.update(
            classification_status="context_required",
            applicability_reason="Applicable age, sex, specimen or fasting context is missing.",
        )
    elif row["age_at_collection"] < spec["minimum_age"] or any(
        required and row[field] != required
        for field, required in (
            ("specimen", spec.get("specimen")),
            ("fasting_status", spec.get("fasting")),
        )
    ):
        result["applicability_reason"] = (
            "Age, specimen or fasting context is outside the configured applicability."
        )
    else:
        selected = next((band for band in bands if matches(row["value"], band)), None)
        if selected is None:
            result.update(
                classification_status="classification_requires_review",
                applicability_reason="Value falls outside the published categories.",
            )
        else:
            category = selected["name"]
            attention = category not in spec["preferred_categories"]
            result.update(
                classification=category,
                classification_status="classified_for_poc" if poc else "classified",
                configured_reference_range=_display_band(selected, spec["unit"]),
                rule_id=f"{parameter}:{category}",
                requires_attention=attention,
                attention_reason="Outside the configured preferred category."
                if attention
                else None,
            )
    return result


def evaluate_combined(
    reports: list[dict], rules: list[dict], latest_id: str | None
) -> dict:
    evaluations = []
    for report in reports:
        for rule in rules:
            conditions = rule["conditions"]
            events = {}
            for row in report["readings"]:
                day = row["analysis_date"]
                if (
                    row["parameter"] in conditions
                    and row["eligible"]
                    and day
                    and row["date_basis"] != "report_date"
                ):
                    events.setdefault(day, {})[row["parameter"]] = row
            for day, available in sorted(events.items()) or [
                (report["event_date"], {})
            ]:
                categories = {
                    key: available.get(key, {}).get("classification")
                    for key in conditions
                }
                status = "not_evaluable"
                if all(categories.values()):
                    status = (
                        "matched"
                        if all(
                            categories[key] in allowed
                            for key, allowed in conditions.items()
                        )
                        else "not_matched"
                    )
                evaluations.append(
                    {
                        "rule_id": rule["id"],
                        "report_id": report["report_id"],
                        "date": day,
                        "participating_parameters": list(conditions),
                        "participating_values": {
                            key: available.get(key, {}).get("value")
                            for key in conditions
                        },
                        "participating_classifications": categories,
                        "evaluation_status": status,
                        "finding": rule["finding"] if status == "matched" else None,
                    }
                )
    return {
        "latest_report": [
            item for item in evaluations if item["report_id"] == latest_id
        ],
        "historical_matched": [
            item
            for item in evaluations
            if item["report_id"] != latest_id and item["evaluation_status"] == "matched"
        ],
        "evaluations": evaluations,
    }
