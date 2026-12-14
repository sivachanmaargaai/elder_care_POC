import hashlib
import hmac
import json

from pathlib import Path
from core.config import settings


def calculate_actual_file_hash(report):

    root = Path(
        settings.lab_report_storage_dir
    ).resolve()

    path = (
        root / report.storage_key
    ).resolve()

    if root not in path.parents:
        raise ValueError("Invalid report storage path.")

    if not path.is_file():
        raise ValueError("Original report file missing.")

    digest = hashlib.sha256()

    with path.open("rb") as file:
        for chunk in iter(
            lambda: file.read(65536), b""
        ):
            digest.update(chunk)

    return digest.hexdigest()


def calculate_verification_fingerprint(report):

    actual_hash = calculate_actual_file_hash(report)

    if not report.file_sha256:
        raise ValueError("Stored file hash missing.")

    if not hmac.compare_digest(
        actual_hash, report.file_sha256
    ):
        raise ValueError("Original PDF hash mismatch.")

    report_fields = (
        "id",
        "patient_profile_id",
        "report_name",
        "report_type",
        "laboratory_name",
        "report_date",
        "specimen",
        "specimen_collection_date",
        "specimen_collection_time",
        "fasting_status",
        "fasting_duration_hours",
        "extracted_patient_context",
        "original_filename",
        "storage_key",
        "is_synthetic",
        "source_verified",
        "date_verified",
        "patient_identity_verified",
        "verified_by",
        "verified_at",
        "verification_notes",
    )

    result_fields = (
        "id",
        "test_name",
        "standard_test_name",
        "standardization_status",
        "lab_test_catalog_id",
        "test_date",
        "value_numeric",
        "value_text",
        "unit",
        "reference_ranges",
        "status",
        "abnormal_flag",
        "components",
        "specimen",
        "method",
        "source_page",
        "original_text",
        "result_origin",
        "standardization_method",
        "standardization_review_status",
        "reference_range_verified",
        "standardization_reviewed_by",
        "standardization_reviewed_at",
    )

    payload = {
        "file_sha256": actual_hash,

        "report": {
            name: getattr(report, name, None)
            for name in report_fields
        },

        "results": [
            {
                name: getattr(result, name, None)
                for name in result_fields
            }
            for result in sorted(
                report.results,
                key=lambda item: str(item.id)
            )
        ],
    }

    serialized = json.dumps(
        payload,
        sort_keys=True,
        separators=(",", ":"),
        ensure_ascii=False,
        default=str,
        allow_nan=False,
    )

    return hashlib.sha256(
        serialized.encode("utf-8")
    ).hexdigest()


def is_verification_current(report):

    if not report.verification_fingerprint:
        return False

    if not report.verified_at:
        return False

    if report.verified_by is None:
        return False

    try:
        current = calculate_verification_fingerprint(
            report
        )

        return hmac.compare_digest(
            current,
            report.verification_fingerprint,
        )

    except (ValueError, OSError, TypeError):
        return False
