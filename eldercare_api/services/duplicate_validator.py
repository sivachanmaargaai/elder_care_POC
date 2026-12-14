import hashlib
from collections import defaultdict
from decimal import Decimal
from pathlib import Path

from core.config import settings


def get_file_hash(report):

    if report.file_sha256:
        return report.file_sha256

    root = Path(
        settings.lab_report_storage_dir
    ).resolve()

    path = (root / report.storage_key).resolve()

    if root not in path.parents or not path.is_file():
        return None

    try:
        return hashlib.sha256(
            path.read_bytes()
        ).hexdigest()

    except OSError:
        return None


def normalize_text(value):

    return " ".join(
        str(value or "").strip().lower().split()
    )


def get_reading_signature(report):

    readings = []

    for result in report.results:

        name = normalize_text(
            result.standard_test_name
        )

        unit = normalize_text(result.unit)

        if not name or not unit:
            return None

        if result.value_numeric is None:
            return None

        value = Decimal(
            str(result.value_numeric)
        )

        if not value.is_finite():
            return None

        readings.append((
            name,
            str(value.normalize()),
            unit,
        ))

    # Require multiple comparable measurements
    if len(readings) < 3:
        return None

    names = [item[0] for item in readings]

    if len(names) != len(set(names)):
        return None

    return tuple(sorted(readings))


def _matching_pairs(reports, hashes, signatures):
    # Only reports sharing a file or a complete reading signature can be related.
    by_file = defaultdict(set)
    by_readings = defaultdict(set)
    for index, report in enumerate(reports):
        matches = set()
        for groups, key in ((by_file, hashes[report.id]), (by_readings, signatures[report.id])):
            if key is not None:
                matches.update(groups[key])
                groups[key].add(index)
        for previous in matches:
            yield reports[previous], report


def validate_duplicate_reports(reports, *, hashes=None):

    reports = list(reports)

    if hashes is None:
        hashes = {report.id: get_file_hash(report) for report in reports}

    signatures = {
        report.id: get_reading_signature(report)
        for report in reports
    }

    results = {}

    for report in reports:

        results[report.id] = {
            "status": "unique",
            "identical_file_detected": False,
            "identical_readings_detected": False,
            "metadata_conflict_detected": False,
            "related_report_ids": [],
            "issues": [],
            "requires_manual_review": False,
            "independent_analysis_allowed": True,
        }

    for first, second in _matching_pairs(reports, hashes, signatures):

        first_hash = hashes[first.id]
        second_hash = hashes[second.id]

        same_file = (
            first_hash is not None
            and first_hash == second_hash
        )

        first_signature = signatures[first.id]
        second_signature = signatures[second.id]

        same_readings = (
            first_signature is not None
            and first_signature == second_signature
        )

        different_readings = (
            first_signature is not None
            and second_signature is not None
            and first_signature != second_signature
        )

        first_lab = normalize_text(
            first.laboratory_name
        )

        second_lab = normalize_text(
            second.laboratory_name
        )

        laboratory_conflict = (
            bool(first_lab)
            and bool(second_lab)
            and first_lab != second_lab
        )

        date_conflict = (
            first.report_date is not None
            and second.report_date is not None
            and first.report_date != second.report_date
        ) or (
            first.specimen_collection_date is not None
            and second.specimen_collection_date is not None
            and first.specimen_collection_date
            != second.specimen_collection_date
        )

        association_conflict = same_file and (
            laboratory_conflict
            or different_readings
        )

        issues = []

        if same_file:
            issues.append("identical_pdf_hash")

        if same_readings:
            issues.append("identical_test_readings")

        if same_file and date_conflict:
            issues.append("conflicting_report_dates")

        if same_file and laboratory_conflict:
            issues.append("conflicting_laboratory_details")

        if same_file and different_readings:
            issues.append("conflicting_test_readings")

        if not issues:
            continue

        for current, related in [
            (first, second),
            (second, first),
        ]:

            item = results[current.id]

            item["identical_file_detected"] |= same_file

            item["identical_readings_detected"] |= (
                same_readings
            )

            item["metadata_conflict_detected"] |= (
                association_conflict
                or (same_file and date_conflict)
            )

            item["related_report_ids"].append(
                str(related.id)
            )

            item["issues"].extend(issues)

            if association_conflict:
                item["status"] = "association_conflict"

            elif (
                same_file
                and item["status"] != "association_conflict"
            ):
                item["status"] = "confirmed_duplicate"

            elif (
                same_readings
                and item["status"] == "unique"
            ):
                item["status"] = "possible_duplicate"

    for report in reports:

        item = results[report.id]

        if hashes[report.id] is None:
            item["issues"].append(
                "file_hash_unavailable"
            )

        if signatures[report.id] is None:
            item["issues"].append(
                "reading_comparison_unavailable"
            )

        if (
            item["status"] == "unique"
            and item["issues"]
        ):
            item["status"] = "insufficient_data"

        item["issues"] = sorted(
            set(item["issues"])
        )

        item["related_report_ids"] = sorted(
            set(item["related_report_ids"])
        )

        if item["status"] != "unique":
            item["requires_manual_review"] = True
            item["independent_analysis_allowed"] = False

    return results
