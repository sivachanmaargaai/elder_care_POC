"""Recalculate output invariants without the production rule or statistics functions."""

from collections import Counter, defaultdict
from datetime import UTC, date, datetime, time
from itertools import pairwise
from math import fsum, isclose, isfinite, sqrt
from statistics import median


def _close(actual, expected, decimals: int) -> bool:
    if expected is None or not isfinite(expected):
        return actual is None
    return actual is not None and isclose(
        actual,
        round(expected, decimals),
        abs_tol=10 ** (-decimals) * 0.51,
        rel_tol=1e-12,
    )


def _timestamp(row: dict) -> tuple:
    day, clock = row["analysis_date"], row["collection_time"]
    point = (
        datetime.combine(date.fromisoformat(day), time.fromisoformat(clock))
        if day and clock
        else None
    )
    if point and point.tzinfo:
        return day, 2, point.astimezone(UTC).isoformat()
    return day or "", int(point is not None), point.isoformat() if point else ""


def _expected_classification(reading: dict, spec: dict) -> str | None:
    if (
        reading["age_at_collection"] is None
        or reading["age_at_collection"] < spec["minimum_age"]
    ):
        return None
    if any(
        spec.get(key) and spec[key] != reading[field]
        for key, field in (
            ("specimen", "specimen"),
            ("fasting", "fasting_status"),
        )
    ):
        return None
    bands = spec["classifications"]
    if isinstance(bands, dict):
        bands = bands.get(reading["sex"], [])
    for band in bands:
        value = reading["value"]
        if "lower" in band and (
            value < band["lower"]
            or value == band["lower"]
            and not band.get("lower_inclusive", True)
        ):
            continue
        if "upper" in band and (
            value > band["upper"]
            or value == band["upper"]
            and not band.get("upper_inclusive", False)
        ):
            continue
        return band["name"]
    return None


def _expected_stats(rows: list[dict], settings: dict) -> tuple[dict, list[dict]]:
    numbers = [row["value"] for row in rows]
    count = len(numbers)
    expected = dict.fromkeys(
        (
            "first_reading",
            "previous_reading",
            "latest_reading",
            "absolute_change",
            "recent_absolute_change",
            "overall_change_percent",
            "recent_change_percent",
            "duration_days",
            "rate_per_day",
            "rate_per_30_days",
            "regression_slope_per_day",
            "r_squared",
        )
    )
    expected.update(
        total_readings=count,
        minimum=None,
        maximum=None,
        mean=None,
        median=None,
        sample_standard_deviation=None,
        overall_direction="Insufficient Data",
        trend_pattern="Insufficient Data",
    )
    scale = max(numbers, default=0) or 1
    normalized = [value / scale for value in numbers]
    if count:
        center = fsum(normalized) / count
        expected.update(
            minimum=min(numbers),
            maximum=max(numbers),
            mean=center * scale,
            median=median(normalized) * scale,
        )
        if count > 1:
            expected["sample_standard_deviation"] = (
                sqrt(fsum((value - center) ** 2 for value in normalized) / (count - 1))
                * scale
            )
    days = defaultdict(list)
    for row in rows:
        point = _timestamp(row)
        days[point[0]].append(point)
    ambiguous = "" in days or any(
        len(group) > 1
        and (
            len(set(group)) != len(group)
            or len({point[1] for point in group}) != 1
            or group[0][1] == 0
        )
        for group in days.values()
    )
    if count > 1 and (ambiguous or not all(row["trend_allowed"] for row in rows)):
        return expected, []
    ordered = sorted(rows, key=_timestamp)
    if not ordered:
        return expected, []
    expected.update(
        first_reading=ordered[0]["value"], latest_reading=ordered[-1]["value"]
    )
    if count == 1:
        return expected, ordered
    first, previous, last = (ordered[index]["value"] for index in (0, -2, -1))
    start = date.fromisoformat(ordered[0]["analysis_date"])
    times = [(date.fromisoformat(row["analysis_date"]) - start).days for row in ordered]
    duration = times[-1]
    tolerance = settings["trend_tolerance"]
    diff = last - first
    recent = last - previous

    def sign(delta: float) -> str:
        if abs(delta) <= tolerance:
            return "Stable"
        return "Increasing" if delta > 0 else "Decreasing"

    steps = {
        sign(right["value"] - left["value"]) for left, right in pairwise(ordered)
    } - {"Stable"}
    expected.update(
        previous_reading=previous,
        absolute_change=diff,
        recent_absolute_change=recent,
        overall_change_percent=diff / first * 100 if first else None,
        recent_change_percent=recent / previous * 100 if previous else None,
        duration_days=duration,
        rate_per_day=diff / duration if duration else None,
        rate_per_30_days=diff / duration * 30 if duration else None,
        overall_direction=sign(diff),
        trend_pattern=next(iter(steps))
        if len(steps) == 1
        else "Fluctuating"
        if steps
        else "Stable",
    )
    if len(set(times)) >= max(3, settings["minimum_regression_dates"]):
        xs = [x - fsum(times) / count for x in times]
        ys = [row["value"] / scale - center for row in ordered]
        xx, yy = fsum(x * x for x in xs), fsum(y * y for y in ys)
        xy = fsum(x * y for x, y in zip(xs, ys))
        expected["regression_slope_per_day"] = xy / xx * scale
        expected["r_squared"] = min(1, (xy / sqrt(xx) / sqrt(yy)) ** 2) if yy else None
    return expected, ordered


def _check_parameter(
    output: dict, rows: list[dict], spec: dict, stats: dict, context: dict
) -> list[str]:
    issues = []
    name = output["parameter"]
    decimals = stats["rounding_decimals"]
    expected, ordered = _expected_stats(rows, stats)
    current = [
        row
        for row in rows
        if row["report_id"] == context["latest_report_id"]
        and row["analysis_date"] == context["latest_report_date"]
    ]
    current = current[0] if len(current) == 1 else None
    existing = {**output, **output["descriptive_statistics"]}
    for key, target in expected.items():
        actual = existing.get(key)
        if key in {
            "total_readings",
            "first_reading",
            "previous_reading",
            "latest_reading",
            "duration_days",
        }:
            valid = actual == target
        elif isinstance(target, (float, int)):
            valid = _close(actual, target, decimals)
        else:
            valid = actual == target
        if not valid:
            issues.append(f"{name}: verification failed for {key}.")
    expected_ids = [
        (row["report_id"], row["analysis_date"], row["value"]) for row in rows
    ]
    actual_ids = [
        (row["source_report_id"], row["date"], row["value"])
        for row in output["historical_readings"]
    ]
    if expected_ids != actual_ids or [_timestamp(row) for row in rows] != sorted(
        _timestamp(row) for row in rows
    ):
        issues.append(f"{name}: invalid observation order or source traceability.")
    categories = [_expected_classification(row, spec) for row in rows]
    if categories != [row["classification"] for row in output["historical_readings"]]:
        issues.append(f"{name}: classification disagrees with the configured bounds.")
    if output["reference_source_id"] != spec["reference_source"] or any(
        row["reference_source_id"] != spec["reference_source"]
        for row in output["historical_readings"]
    ):
        issues.append(f"{name}: reference source mismatch.")
    expected_category = _expected_classification(current, spec) if current else None
    expected_latest = ordered[-1] if ordered else None
    expected_first = _expected_classification(ordered[0], spec) if ordered else None
    expected_previous = (
        _expected_classification(ordered[-2], spec) if len(ordered) > 1 else None
    )
    if (
        output["current_classification"] != expected_category
        or output["current_reading"] != (current["value"] if current else None)
        or output["requires_attention"]
        != (
            expected_category not in spec["preferred_categories"]
            if expected_category
            else None
        )
        or output["first_classification"] != expected_first
        or output["previous_classification"] != expected_previous
        or output["latest_reading_date"]
        != (expected_latest["analysis_date"] if expected_latest else None)
        or output["latest_available_classification"]
        != (
            _expected_classification(expected_latest, spec) if expected_latest else None
        )
    ):
        issues.append(f"{name}: current or historical classification mismatch.")
    if not rows and (
        output["total_readings"]
        or output["availability_status"] not in {"missing", "not_evaluable"}
    ):
        issues.append(f"{name}: unavailable parameter contains analytical results.")
    for key, index in (
        ("classification_transition", 0),
        ("recent_classification_transition", -2),
    ):
        transition = None
        if (
            len(ordered) >= 2
            and current is ordered[-1]
            and expected_category is not None
        ):
            baseline = ordered[index]
            category = _expected_classification(baseline, spec)
            properties = [
                field
                for field, relevant in (
                    ("specimen", spec.get("specimen")),
                    ("fasting_status", spec.get("fasting")),
                    ("sex", isinstance(spec["classifications"], dict)),
                )
                if relevant
            ]
            if category and all(
                baseline[field] == current[field] for field in properties
            ):
                transition = f"{category} to {expected_category}"
        if output[key] != transition:
            issues.append(f"{name}: invalid {key}.")
    return issues


def _expected_combined(reports: list[dict], config: dict) -> dict:
    expected = {}
    for index, report in enumerate(reports):
        for rule in config["combined_rules"]:
            events = [
                row
                for row in report["readings"]
                if row["eligible"]
                and row["analysis_date"]
                and row["parameter"] in rule["conditions"]
                and row["date_basis"] != "report_date"
            ]
            for day in {row["analysis_date"] for row in events} or {
                report["event_date"]
            }:
                present = {
                    row["parameter"]: row
                    for row in events
                    if row["analysis_date"] == day
                }
                categories = {
                    key: _expected_classification(
                        present[key], config["parameters"][key]
                    )
                    if key in present
                    else None
                    for key in rule["conditions"]
                }
                status = (
                    "not_evaluable"
                    if None in categories.values()
                    else (
                        "matched"
                        if all(
                            categories[key] in accepted
                            for key, accepted in rule["conditions"].items()
                        )
                        else "not_matched"
                    )
                )
                values = {
                    key: present[key]["value"] if key in present else None
                    for key in categories
                }
                finding = rule["finding"] if status == "matched" else None
                expected[(index, rule["id"], day)] = (
                    status,
                    categories,
                    values,
                    finding,
                )
    return expected


def verify_results(
    output: dict,
    reports: list[dict],
    observations: list[dict],
    config: dict,
    stats: dict,
) -> list[str]:
    context = output["analysis_context"]
    issues = []
    by_parameter = defaultdict(list)
    for row in observations:
        by_parameter[row["parameter"]].append(row)
    totals = Counter()
    attention = []
    for report in reports:
        totals["total_observations"] += len(report["readings"])
        totals["unique_reports"] += report["duplicate_status"] == "unique"
    if (
        context["total_reports"] != len(reports)
        or context["total_observations"] != totals["total_observations"]
        or context["unique_reports"] != totals["unique_reports"]
        or context["eligible_observations"] != len(observations)
        or context["reports_analyzed"]
        != len({row["report_id"] for row in observations})
        or context["observations_analyzed_for_poc"]
        != (len(observations) if output["analysis_mode"] == "synthetic_poc" else 0)
        or any(
            row["patient_profile_id"] != output["patient_context"]["patient_profile_id"]
            for row in observations
        )
    ):
        issues.append("Report, observation or patient association mismatch.")
    parameters = output["parameter_analysis"]
    if [row["parameter"] for row in parameters] != list(config["parameters"]):
        issues.append("Output parameter catalog is incomplete or repeated.")
    for parameter in parameters:
        key = parameter["parameter"]
        if key not in config["parameters"]:
            parameter["calculation_validation_status"] = "invalid"
            continue
        errors = _check_parameter(
            parameter, by_parameter[key], config["parameters"][key], stats, context
        )
        issues.extend(errors)
        parameter["calculation_validation_status"] = (
            "invalid" if errors else "validated" if by_parameter[key] else "unavailable"
        )
        if parameter["requires_attention"] is True:
            attention.append(key)
        elif parameter["requires_attention"] is False:
            totals["preferred"] += 1
        elif parameter["classification_status"] == "missing":
            totals["missing"] += 1
        else:
            totals["not_evaluable"] += 1
    summary = output["overall_summary"]
    if summary != {
        "total_parameters": len(parameters),
        "available_parameters": len(by_parameter)
        - sum(not group for group in by_parameter.values()),
        "classified_parameters": totals["preferred"] + len(attention),
        "within_desired_reference_count": totals["preferred"],
        "outside_desired_reference_count": len(attention),
        "missing_parameter_count": totals["missing"],
        "not_evaluable_parameter_count": totals["not_evaluable"],
        "parameters_requiring_attention": attention,
    }:
        issues.append("Summary counts are inconsistent.")
    combined = output["combined_abnormalities"]
    expected = Counter(
        (
            reports[index]["report_id"],
            rule_id,
            day,
            status,
            tuple(categories.items()),
            tuple(values.items()),
            finding,
        )
        for (index, rule_id, day), (
            status,
            categories,
            values,
            finding,
        ) in _expected_combined(reports, config).items()
    )
    actual = Counter(
        (
            row["report_id"],
            row["rule_id"],
            row["date"],
            row["evaluation_status"],
            tuple(row["participating_classifications"].items()),
            tuple(row["participating_values"].items()),
            row["finding"],
        )
        for row in combined["evaluations"]
    )
    if (
        expected != actual
        or combined["latest_report"]
        != [
            row
            for row in combined["evaluations"]
            if row["report_id"] == context["latest_report_id"]
        ]
        or combined["historical_matched"]
        != [
            row
            for row in combined["evaluations"]
            if row["report_id"] != context["latest_report_id"]
            and row["evaluation_status"] == "matched"
        ]
    ):
        issues.append("Combined rule evaluation or grouping could not be verified.")
    return issues
