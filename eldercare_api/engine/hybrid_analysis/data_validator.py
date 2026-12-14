"""Establish independent reports, resolve demographics and gate analytical use."""

from calendar import monthrange
from collections import Counter, defaultdict
from datetime import date, timedelta
from itertools import combinations
from typing import Any

from .data_loader import fixture_digest, json_key
from .data_normalizer import label, normalize_date, numeric
from .schemas import ValidationResult


def _measurements(report: dict) -> str:
    return json_key(
        sorted(
            [
                (r["parameter"], r["test_date"], r["value"], r["unit"])
                for r in report["readings"]
                if not r["errors"]
            ],
            key=json_key,
        )
    )


def validate_duplicates(reports: list[dict]) -> None:
    active = []
    seen = set()
    for report in reports:
        duplicate = label(report["quality"].get("duplicate_status"))
        signature = report["signature"]
        if signature in seen or duplicate in {
            "confirmed_duplicate",
            "duplicate",
            "confirmed duplicate",
        }:
            report["duplicate_status"] = "duplicate"
        elif duplicate in {
            "suspected_duplicate",
            "possible_duplicate",
            "suspected",
            "unresolved",
        }:
            report["duplicate_status"] = "suspected_duplicate"
        else:
            report["duplicate_status"] = "unique"
            active.append((report, _measurements(report)))
        seen.add(signature)

    groups = defaultdict(list)
    for index, (report, values) in enumerate(active):
        for key in ("report_id", "extraction_id", "source_hash"):
            if report[key]:
                groups[(key, json_key(report[key]))].append(index)
        if report["sample_collection_date"] and values != "[]":
            event = (
                report["sample_collection_date"],
                report["sample_collection_time"],
                report["specimen"],
            )
            for key in ("file_name", "laboratory_name"):
                if source := label(report[key]):
                    groups[(key, source, event, values)].append(index)
    candidates = {pair for group in groups.values() for pair in combinations(group, 2)}
    for a, b in sorted(candidates):
        left, left_values = active[a]
        right, right_values = active[b]
        same_values = left_values == right_values and left_values != "[]"
        common_id = left["report_id"] == right["report_id"] or any(
            left[key] and left[key] == right[key]
            for key in ("extraction_id", "source_hash")
        )
        same_event = left["sample_collection_date"] and all(
            left[key] == right[key]
            for key in ("sample_collection_date", "sample_collection_time", "specimen")
        )
        same_source = any(
            label(left[key]) and label(left[key]) == label(right[key])
            for key in ("file_name", "laboratory_name")
        )
        if common_id and same_values and same_event:
            right["duplicate_status"] = "duplicate"
        elif common_id or (same_event and same_source and same_values):
            for report in (left, right):
                if report["duplicate_status"] != "duplicate":
                    report["duplicate_status"] = "suspected_duplicate"
                    report["warnings"].append(
                        "Possible duplicate or conflicting source identity."
                    )


def _birth_year_at(day: date, years: int) -> date:
    year = day.year - years
    return date(year, day.month, min(day.day, monthrange(year, day.month)[1]))


def age_at(dob: str, day: str) -> int | None:
    born, point = date.fromisoformat(dob), date.fromisoformat(day)
    if born > point:
        return None
    return point.year - born.year - ((point.month, point.day) < (born.month, born.day))


def _demographics(source: dict, as_of: date, minimum: date) -> dict:
    dob = normalize_date(source.get("date_of_birth"), minimum, as_of)
    age = numeric(source.get("age_years"))
    sex = {
        "m": "male",
        "male": "male",
        "f": "female",
        "female": "female",
        "other": "other",
    }.get(label(source.get("sex")))
    return {
        "date_of_birth": dob,
        "sex": sex,
        "age_years": int(age)
        if age is not None and age <= 130 and age.is_integer()
        else None,
    }


def _field(profile: Any, observations: list[dict], required: int) -> dict:
    counts = Counter(row["value"] for row in observations)
    ranked = counts.most_common()
    candidate, support = ranked[0] if ranked else (None, 0)
    if len(ranked) > 1 and ranked[1][1] == support:
        candidate = None
    majority = (
        candidate is not None
        and support >= required
        and support * 2 > len(observations)
    )
    agreement = (
        counts[profile]
        if profile is not None
        else support
        if candidate is not None
        else 0
    )
    if profile is not None:
        conflict = any(value != profile for value in counts)
        resolved = None if conflict else profile
        status = (
            "unresolved_conflict"
            if conflict
            else "consistent"
            if counts
            else "single_source_profile"
        )
    elif majority:
        resolved, status = candidate, "consensus"
    elif len(observations) == 1:
        resolved, status = None, "single_source_candidate"
    else:
        resolved, status = (
            None,
            "unresolved_conflict" if len(counts) > 1 else "unavailable",
        )
    return {
        "resolved": resolved,
        "status": status,
        "profile_value": profile,
        "report_consensus": candidate if majority else None,
        "candidate": candidate,
        "supporting_reports": agreement,
        "valid_observations": len(observations),
        "agreement_percentage": round(100 * agreement / len(observations), 2)
        if observations
        else None,
        "observations": observations,
    }


def _report_day(report: dict, dates: dict) -> str | None:
    if report["collection_date_invalid"]:
        return None
    tests = {
        r["analysis_date"] for r in report["readings"] if r["date_basis"] == "test_date"
    }
    return (
        report["sample_collection_date"]
        or (max(tests) if tests else None)
        or (report["report_date"] if dates["allow_report_date_fallback"] else None)
    )


def _reported_age(
    profile: int | None,
    observations: list[dict],
    required: int,
    dob: str | None,
    anchor: str | None,
) -> dict:
    result = _field(profile, observations, required)
    dated = [
        (date.fromisoformat(row["date"]), row["value"])
        for row in observations
        if row["date"]
    ]
    if profile is not None and anchor and dob is None:
        dated.append((date.fromisoformat(anchor), profile))
    interval = None
    if dated:
        start = max(
            _birth_year_at(day, age + 1) + timedelta(days=1) for day, age in dated
        )
        end = min(_birth_year_at(day, age) for day, age in dated)
        if start <= end:
            interval = [start.isoformat(), end.isoformat()]
    conflict = (bool(dated) and interval is None) or (
        dob is not None
        and any(age_at(dob, day.isoformat()) != age for day, age in dated)
    )
    unanchored = [row["value"] for row in observations if not row["date"]] + (
        [profile] if profile is not None and not anchor and dob is None else []
    )
    conflict = conflict or (
        bool(unanchored)
        and len({row["value"] for row in observations} | set(unanchored)) > 1
    )
    resolved = profile if profile is not None else result["report_consensus"]
    if conflict:
        result.update(
            resolved=None, status="unresolved_conflict", compatible_birth_interval=None
        )
    elif dob and anchor:
        result.update(
            resolved=age_at(dob, anchor),
            status="calculated_from_birth_date",
            compatible_birth_interval=None,
        )
    elif resolved is not None:
        result.update(
            resolved=resolved,
            status="consistent"
            if profile is not None and observations
            else result["status"],
            compatible_birth_interval=interval,
        )
    else:
        result["compatible_birth_interval"] = None
    return result


def resolve_demographics(
    data: dict, reports: list[dict], settings: dict, as_of: date
) -> dict:
    minimum = date.fromisoformat(settings["dates"]["minimum_date"])
    required = max(2, settings["demographics"]["minimum_consensus_reports"])
    profile = _demographics(data.get("patient_context") or {}, as_of, minimum)
    votes = defaultdict(list)
    independent_dates = []
    for report in reports:
        report["event_date"] = _report_day(report, settings["dates"])
        demo = _demographics(report["patient_context"], as_of, minimum)
        report["normalized_patient_context"] = demo
        if report["duplicate_status"] != "unique":
            continue
        if report["event_date"]:
            independent_dates.append(report["event_date"])
        for key, value in demo.items():
            if value is not None:
                votes[key].append(
                    {
                        "report_id": report["report_id"],
                        "value": value,
                        "date": report["event_date"],
                    }
                )
    anchor = max(independent_dates, default=None)
    fields = {
        key: _field(profile[key], votes[key], required)
        for key in ("date_of_birth", "sex")
    }
    fields["age_years"] = _reported_age(
        profile["age_years"],
        votes["age_years"],
        required,
        fields["date_of_birth"]["resolved"],
        anchor,
    )
    conflicts = sorted(
        key
        for key, result in fields.items()
        if result["status"] == "unresolved_conflict"
    )
    return {
        "date_of_birth": fields["date_of_birth"]["resolved"],
        "age_years": fields["age_years"]["resolved"],
        "sex": fields["sex"]["resolved"],
        "resolution_status": "unresolved_conflict"
        if conflicts
        else "consistent"
        if all(x["resolved"] is not None for x in fields.values())
        else "partial",
        "conflicting_fields": conflicts,
        "fields": fields,
        "supporting_reports": fields["sex"]["supporting_reports"],
        "agreement_percentage": fields["sex"]["agreement_percentage"],
    }


def _reading_age(resolved: dict, report: dict, day: str | None) -> int | None:
    if (
        "age_years" in resolved["conflicting_fields"]
        or "date_of_birth" in resolved["conflicting_fields"]
    ):
        return None
    if day and resolved["date_of_birth"]:
        return age_at(resolved["date_of_birth"], day)
    age = resolved["fields"]["age_years"]
    interval = age.get("compatible_birth_interval")
    if day and interval:
        start, end = (age_at(point, day) for point in interval)
        return start if start == end else None
    if day is None and not age["valid_observations"]:
        return age["resolved"]
    if day == report["event_date"] and age["resolved"] is not None:
        return report["normalized_patient_context"]["age_years"]
    return None


def _deduplicate_readings(report: dict) -> None:
    groups = defaultdict(list)
    for reading in report["readings"]:
        if not reading["errors"]:
            groups[(reading["parameter"], reading["analysis_date"])].append(reading)
    for group in groups.values():
        if len({row["value"] for row in group}) > 1:
            for reading in group:
                reading["errors"].append(
                    "Conflicting measurements for the same report event."
                )
        else:
            for reading in group[1:]:
                reading["errors"].append(
                    "Repeated observation within the report event."
                )


def _math_consistency(report: dict, catalog: dict, settings: dict) -> None:
    events = defaultdict(dict)
    for row in report["readings"]:
        if (
            not row["errors"]
            and row["analysis_date"]
            and row["date_basis"] != "report_date"
        ):
            events[row["analysis_date"]][row["parameter"]] = row
    for rows in events.values():
        for parameter, spec in catalog.items():
            formula = spec.get("consistency")
            if not formula or parameter not in rows:
                continue
            reading = rows[parameter]
            left, right = (rows.get(key) for key in formula["operands"])
            if formula["operation"] == "ratio" and right and right["value"] == 0:
                reading["errors"].append("Zero denominator in ratio consistency check.")
                continue
            if not left or not right or left["errors"] or right["errors"]:
                reading["warnings"].append(
                    "Consistency check unavailable without both same-event operands."
                )
                continue
            a, b = left["value"], right["value"]
            half = settings["source_concentration_resolution"] / 2
            if formula["operation"] == "difference":
                expected = a - b
                tolerance = settings["non_hdl_absolute_tolerance"]
                compatible = abs(reading["value"] - expected) <= tolerance + 1e-12
            else:
                lower = max(a - half, 0) / (b + half)
                upper = (a + half) / (b - half) if b > half else float("inf")
                tolerance = settings["ratio_absolute_tolerance"]
                compatible = (
                    lower - tolerance - 1e-12
                    <= reading["value"]
                    <= upper + tolerance + 1e-12
                )
            if not compatible:
                reading["errors"].append(
                    "Reported result fails same-event mathematical consistency."
                )


def _authorized(
    data: dict,
    requested: bool,
    settings: dict,
    *,
    allow_dynamic_synthetic: bool = False,
) -> bool:
    if not requested or data.get("is_synthetic") is not True:
        return False
    if not all(
        (report.get("quality") or {}).get("is_synthetic") is True
        for report in data["reports"]
    ):
        return False
    if allow_dynamic_synthetic:
        return True
    return fixture_digest(data) in settings["poc"]["approved_fixture_sha256"]


def validate_reports(
    data: dict,
    reports: list[dict],
    config: dict,
    settings: dict,
    as_of: date,
    poc: bool,
    *,
    allow_dynamic_synthetic: bool = False,
) -> tuple[dict, bool]:
    validate_duplicates(reports)
    demographics = resolve_demographics(data, reports, settings, as_of)
    authorized = _authorized(
        data,
        poc,
        settings,
        allow_dynamic_synthetic=allow_dynamic_synthetic,
    )
    quality = data.get("data_quality") or {}
    standard = (
        not poc
        and data.get("is_synthetic") is not True
        and quality.get("clinical_analysis_allowed") is True
        and quality.get("status") != "blocked"
    )
    warnings, errors = set(), set()
    if poc and not authorized:
        errors.add(
            "Synthetic POC requires a locally approved fixture fingerprint and synthetic source flags."
        )
    elif authorized:
        warnings.add(
            "Synthetic software testing only. Upstream approvals and verification states are preserved."
        )
    elif not standard:
        warnings.add("Upstream restrictions block standard analysis.")
    missing_units = 0
    unsupported = set()
    for report in reports:
        report_quality = report["quality"]
        verified = (
            all(
                report_quality.get(key) is True
                for key in (
                    "clinical_analysis_allowed",
                    "source_verified",
                    "date_verified",
                    "patient_identity_verified",
                )
            )
            and report_quality.get("analysis_status")
            not in (
                "blocked",
                "pending",
                "rejected",
                "needs_review",
            )
            and report_quality.get("verification_status")
            not in (
                "pending",
                "rejected",
                "failed",
                "needs_review",
            )
            and report_quality.get("is_synthetic") is not True
        )
        report["eligible"] = report["duplicate_status"] == "unique" and (
            authorized or standard and verified
        )
        _deduplicate_readings(report)
        _math_consistency(report, config["parameters"], settings["validation"])
        for row in report["readings"]:
            row["age_at_collection"] = _reading_age(
                demographics, report, row["analysis_date"]
            )
            row["sex"] = demographics["sex"]
            row["specimen"] = report["specimen"]
            row["fasting_status"] = report["fasting_status"]
            row["collection_time"] = (
                report["sample_collection_time"]
                if row["date_basis"] == "sample_collection_date"
                else None
            )
            approved = (
                row["source"].get("technical_validation_passed") is True
                and row["source"].get("standardization_review_status") == "approved"
                and row["source"].get("review_status") in ("approved", "verified")
            )
            row["eligible"] = bool(
                not row["errors"] and report["eligible"] and (authorized or approved)
            )
            row["trend_allowed"] = row["eligible"] and (
                authorized
                or report_quality.get("trend_analysis_allowed") is True
                and quality.get("trend_analysis_allowed") is not False
            )
            row["validation_status"] = (
                "invalid"
                if row["errors"]
                else "valid"
                if row["eligible"]
                else "excluded"
            )
            if not row["parameter"]:
                name = row["source"].get("parameter")
                if isinstance(name, str) and name.strip():
                    unsupported.add(name)
            missing_units += sum(
                ref["unit"] in (None, "") for ref in row["reference_ranges"]
            )
            warnings.update(row["warnings"])
            errors.update(row["errors"] if row["parameter"] else [])
        warnings.update(report["warnings"])
    if missing_units:
        warnings.add("Laboratory reference-range units are missing for some readings.")
    if demographics["conflicting_fields"]:
        warnings.add(
            "Some demographic fields have unresolved conflicting observations."
        )
    return ValidationResult(
        warnings=sorted(warnings),
        errors=sorted(errors),
        demographic_resolution=demographics,
        unsupported_parameters=sorted(unsupported),
        missing_reference_range_units=missing_units,
    ).model_dump(), authorized
