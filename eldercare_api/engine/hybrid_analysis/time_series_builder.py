"""Build the eligible long-format series and establish chronological comparability."""

from collections import defaultdict
from datetime import UTC, date, datetime, time

import pandas as pd

COLUMNS = [
    "patient_profile_id",
    "report_id",
    "extraction_id",
    "file_name",
    "parameter",
    "value",
    "unit",
    "analysis_date",
    "date_basis",
    "test_date",
    "sample_collection_date",
    "sample_collection_time",
    "age_at_collection",
    "sex",
    "specimen",
    "fasting_status",
    "laboratory_name",
    "method",
    "result_origin",
    "validation_status",
    "trend_allowed",
]


def clock_key(day: str | None, clock: str | None) -> tuple[str, int, str]:
    if day is None or clock is None:
        return day or "", 0, ""
    moment = datetime.combine(date.fromisoformat(day), time.fromisoformat(clock))
    if moment.tzinfo is None:
        return day, 1, moment.isoformat()
    return day, 2, moment.astimezone(UTC).isoformat()


def unambiguous(keys: list[tuple[str, int, str]]) -> bool:
    groups = defaultdict(list)
    for day, zone, clock in keys:
        if not day:
            return False
        groups[day].append((zone, clock))
    return all(
        len(group) == 1
        or (
            len({zone for zone, _ in group}) == 1
            and group[0][0] != 0
            and len(set(group)) == len(group)
        )
        for group in groups.values()
    )


def build_time_series(
    patient: str, reports: list[dict]
) -> tuple[pd.DataFrame, list[dict]]:
    observations = [
        {
            **row,
            "patient_profile_id": patient,
            "extraction_id": report["extraction_id"],
            "file_name": report["file_name"],
            "sample_collection_date": report["sample_collection_date"],
            "sample_collection_time": row["collection_time"],
            "laboratory_name": report["laboratory_name"],
            "method": row["source"].get("method"),
            "result_origin": row["source"].get("result_origin"),
        }
        for report in reports
        for row in report["readings"]
        if row["eligible"]
    ]
    observations.sort(
        key=lambda row: (
            clock_key(row["analysis_date"], row["collection_time"]),
            row["report_id"],
            row["parameter"],
            row["value"],
        )
    )
    return pd.DataFrame.from_records(observations, columns=COLUMNS), observations


def latest_report(reports: list[dict]) -> dict | None:
    eligible = [report for report in reports if report["eligible"]]
    if len(eligible) == 1:
        return eligible[0]
    if not eligible or any(not report["event_date"] for report in eligible):
        return None
    latest = max(report["event_date"] for report in eligible)
    candidates = [report for report in eligible if report["event_date"] == latest]
    keys = [
        (
            clock_key(report["event_date"], report["sample_collection_time"]),
            report["report_id"],
        )
        for report in candidates
    ]
    if not unambiguous([key for key, _ in keys]):
        return None
    key = max(keys)[1]
    return next(report for report in candidates if report["report_id"] == key)
