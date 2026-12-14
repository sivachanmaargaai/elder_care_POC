"""Join rule and statistical observations by configured identifier."""

from collections import defaultdict

from .statistical_engine import ordered_series, summarize


def public_reading(row: dict) -> dict:
    return {
        "source_report_id": row["report_id"],
        "extraction_id": row["extraction_id"],
        "file_name": row["file_name"],
        "date": row["analysis_date"],
        "date_basis": row["date_basis"],
        "test_date": row["test_date"],
        "sample_collection_time": row["collection_time"],
        "value": row["value"],
        "unit": row["unit"],
        "age_at_collection": row["age_at_collection"],
        "laboratory_name": row["laboratory_name"],
        "method": row["method"],
        "result_origin": row["result_origin"],
        "warnings": row["warnings"],
        **{
            key: row[key]
            for key in (
                "classification",
                "classification_status",
                "configured_reference_range",
                "configured_desirable_range",
                "reference_source_id",
                "rule_id",
                "rule_version",
                "requires_attention",
                "attention_reason",
                "applicability_reason",
                "rule_context",
                "laboratory_reference_range",
                "laboratory_reference_ranges",
                "laboratory_reference_status",
                "reported_status",
                "analysis_use",
            )
        },
    }


def at_latest_report(rows: list[dict], report: dict | None) -> dict:
    if report is None:
        return {}
    current = [
        row
        for row in rows
        if row["report_id"] == report["report_id"]
        and row["analysis_date"] == report["event_date"]
    ]
    return current[0] if len(current) == 1 else {}


def transition(left: dict, right: dict) -> str | None:
    if (
        left.get("classification")
        and right.get("classification")
        and left["rule_context"] == right["rule_context"]
        and left["rule_version"] == right["rule_version"]
    ):
        return f"{left['classification']} to {right['classification']}"
    return None


def _interpret(first: dict, current: dict, statistics: dict, spec: dict) -> str:
    if not transition(first, current):
        return "Interpretation unavailable"
    was_outside, is_outside = first["requires_attention"], current["requires_attention"]
    if was_outside and not is_outside:
        return "Moved into the configured preferred range"
    if not was_outside and is_outside:
        return "Moved outside the configured preferred range"
    direction = statistics["overall_direction"]
    if direction in {"Increasing", "Decreasing"}:
        if is_outside and direction == spec["direction_toward_preferred_range"]:
            return "Moved toward the configured preferred range and remains outside it"
        verb = "Increased" if direction == "Increasing" else "Decreased"
        comparison = "outside" if is_outside else "within"
        return f"{verb} and remains {comparison} the configured preferred range"
    return (
        "Observed fluctuation"
        if statistics["trend_pattern"] == "Fluctuating"
        else "Remains in the same configured reference grouping"
    )


def merge_results(
    catalog: dict,
    reports: list[dict],
    observations: list[dict],
    frame,
    latest: dict | None,
    settings: dict,
) -> list[dict]:
    valid, supplied = defaultdict(list), defaultdict(list)
    for row in observations:
        valid[row["parameter"]].append(row)
    for report in reports:
        for row in report["readings"]:
            supplied[row["parameter"]].append(row)
    frames = dict(tuple(frame.groupby("parameter")))
    result = []
    for key, spec in catalog.items():
        history = valid[key]
        ordered = ordered_series(history)
        stats = summarize(frames.get(key, frame.iloc[:0]), history, settings)
        first = ordered[0] if ordered else {}
        previous = ordered[-2] if len(ordered) > 1 else {}
        available = ordered[-1] if ordered else {}
        current = at_latest_report(history, latest)
        raw_current = at_latest_report(supplied[key], latest)
        in_latest_report = bool(
            latest
            and any(row["report_id"] == latest["report_id"] for row in supplied[key])
        )
        used_current = bool(
            available
            and current
            and available["report_id"] == current["report_id"]
            and available["analysis_date"] == current["analysis_date"]
        )
        comparable = current if len(ordered) > 1 and used_current else {}
        availability = (
            "available"
            if current
            else "historical_only"
            if history
            else "not_evaluable"
            if supplied[key]
            else "missing"
        )
        result.append(
            {
                "parameter": key,
                "display_name": spec["display_name"],
                "description": spec["description"],
                "unit": spec["unit"],
                "availability_status": availability,
                **stats,
                "supplied_observations": len(supplied[key]),
                "excluded_observations": len(supplied[key]) - len(history),
                "classified_observations": sum(
                    row["classification"] is not None for row in history
                ),
                "present_in_latest_report": in_latest_report,
                "current_reading": current.get("value"),
                "current_report_id": current.get("report_id"),
                "current_classification": current.get("classification"),
                "classification_status": current.get("classification_status")
                or (
                    raw_current.get("classification_status", "not_evaluable")
                    if in_latest_report or latest is None and supplied[key]
                    else "missing"
                ),
                "configured_desirable_range": current.get("configured_desirable_range"),
                "configured_reference_range": current.get("configured_reference_range"),
                "laboratory_reference_range": current.get("laboratory_reference_range"),
                "laboratory_reference_status": current.get(
                    "laboratory_reference_status", "unavailable"
                ),
                "requires_attention": current.get("requires_attention"),
                "attention_reason": current.get("attention_reason"),
                "reference_source_id": spec["reference_source"],
                "direction_toward_preferred_range": spec[
                    "direction_toward_preferred_range"
                ],
                "first_classification": first.get("classification"),
                "previous_classification": previous.get("classification"),
                "latest_available_classification": available.get("classification"),
                "classification_transition": transition(first, comparable),
                "recent_classification_transition": transition(previous, comparable),
                "classification_transition_limitation": (
                    "Classifications lack comparable context or rule versions."
                    if comparable
                    and any(
                        row.get("classification")
                        and comparable.get("classification")
                        and not transition(row, comparable)
                        for row in (first, previous)
                    )
                    else None
                ),
                "trend_interpretation": _interpret(first, comparable, stats, spec),
                "historical_readings": [public_reading(row) for row in history],
                "calculation_validation_status": "unavailable",
            }
        )
    return result


def summarize_current(parameters: list[dict]) -> dict:
    within = sum(row["requires_attention"] is False for row in parameters)
    outside = [
        row["parameter"] for row in parameters if row["requires_attention"] is True
    ]
    missing = sum(row["classification_status"] == "missing" for row in parameters)
    return {
        "total_parameters": len(parameters),
        "available_parameters": sum(row["total_readings"] > 0 for row in parameters),
        "classified_parameters": within + len(outside),
        "within_desired_reference_count": within,
        "outside_desired_reference_count": len(outside),
        "missing_parameter_count": missing,
        "not_evaluable_parameter_count": len(parameters)
        - within
        - len(outside)
        - missing,
        "parameters_requiring_attention": outside,
    }
