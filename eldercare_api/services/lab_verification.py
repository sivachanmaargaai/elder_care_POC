import hmac

from datetime import datetime, timezone
from uuid import UUID

from fastapi import HTTPException
from sqlalchemy import select, text
from sqlalchemy.orm import selectinload

from models import CareGroup, LabReport, PatientProfile
from models.lab_test_catalog import LabTestCatalog

from services.standardization_validator import (
    validate_standardization,
)

from services.verification_fingerprint import (
    calculate_verification_fingerprint,
    is_verification_current,
)

from services.verification_audit import (
    record_verification_event,
)


def require_reviewer(user):

    if not user.is_active or not user.is_admin:
        raise HTTPException(
            status_code=403,
            detail="Active administrator access required.",
        )


def get_owned_report(
    db,
    user_id,
    report_id,
    lock=False,
):

    query = (
        select(LabReport)
        .join(
            PatientProfile,
            LabReport.patient_profile_id
            == PatientProfile.id,
        )
        .join(
            CareGroup,
            PatientProfile.care_group_id
            == CareGroup.id,
        )
        .where(
            LabReport.id == report_id,
            CareGroup.owner_user_id == user_id,
        )
        .options(
            selectinload(LabReport.results)
        )
    )

    if lock:
        query = query.with_for_update(of=LabReport)

    report = db.scalars(query).first()

    if report is None:
        raise HTTPException(
            status_code=404,
            detail="Laboratory report not found.",
        )

    return report


def build_verification_status(report):

    current = is_verification_current(report)

    try:
        current_fingerprint = (
            calculate_verification_fingerprint(report)
        )
    except (ValueError, OSError, TypeError):
        current_fingerprint = None

    return {
        "report_id": str(report.id),

        "verification_current": current,

        "current_fingerprint": current_fingerprint,

        "source_verified": (
            current and report.source_verified
        ),

        "date_verified": (
            current and report.date_verified
        ),

        "patient_identity_verified": (
            current and report.patient_identity_verified
        ),

        "is_synthetic": report.is_synthetic,

        "verified_by": report.verified_by,

        "verified_at": report.verified_at,

        "verification_notes": report.verification_notes,

        "clinical_analysis_allowed": False,

        "parameters": [
            {
                "result_id": str(result.id),
                "test_name": result.test_name,
                "standard_test_name": result.standard_test_name,
                "value_numeric": result.value_numeric,
                "unit": result.unit,
                "standardization_method": (
                    result.standardization_method
                    if current else "unknown"
                ),
                "standardization_review_status": (
                    result.standardization_review_status
                    if current else "pending"
                ),
                "reference_range_verified": (
                    current
                    and result.reference_range_verified
                ),
                "result_origin": (
                    result.result_origin
                    if current else "unknown"
                ),
            }

            for result in report.results
        ],
    }


def submit_verification(
    db,
    reviewer,
    report_id: UUID,
    payload,
):

    require_reviewer(reviewer)

    try:

        report = get_owned_report(
            db=db,
            user_id=reviewer.id,
            report_id=report_id,
            lock=True,
        )

        try:
            before = calculate_verification_fingerprint(
                report
            )
        except (ValueError, OSError, TypeError) as exc:
            raise HTTPException(
                status_code=409,
                detail="Original report integrity check failed.",
            ) from exc

        if not hmac.compare_digest(
            before,
            payload.expected_fingerprint,
        ):
            raise HTTPException(
                status_code=409,
                detail="Report changed. Retrieve latest data before reviewing.",
            )

        if report.is_synthetic is True and not payload.is_synthetic:
            raise HTTPException(
                status_code=422,
                detail="Synthetic report classification cannot be removed here.",
            )

        if payload.date_verified:

            from services.report_date_validator import (
                is_valid_date,
            )

            if (
                not payload.source_verified
                or not is_valid_date(report.report_date)
                or not is_valid_date(
                    report.specimen_collection_date
                )
                or report.specimen_collection_date
                > report.report_date
            ):
                raise HTTPException(
                    status_code=422,
                    detail="Report dates cannot be verified.",
                )

        results_by_id = {
            result.id: result
            for result in report.results
        }

        requested_ids = [
            item.result_id
            for item in payload.parameters
        ]

        if len(requested_ids) != len(set(requested_ids)):
            raise HTTPException(
                status_code=422,
                detail="Duplicate result IDs in verification request.",
            )

        if not set(requested_ids).issubset(results_by_id):
            raise HTTPException(
                status_code=422,
                detail="Invalid laboratory result ID.",
            )

        now = datetime.now(timezone.utc)

        report.source_verified = payload.source_verified
        report.date_verified = payload.date_verified
        report.is_synthetic = payload.is_synthetic

        report.patient_identity_verified = False

        report.verified_by = reviewer.id
        report.verified_at = now

        report.verification_notes = (
            payload.verification_notes.strip()
        )

        # Reset previous approvals before recording
        # a new complete verification snapshot.

        for result in report.results:

            result.standardization_review_status = "pending"
            result.standardization_method = None
            result.standardization_reviewed_by = None
            result.standardization_reviewed_at = None
            result.reference_range_verified = False
            result.result_origin = None

        for item in payload.parameters:

            result = results_by_id[item.result_id]

            if (
                item.standardization_approved
                or item.reference_range_verified
                or item.result_origin != "unknown"
            ) and not payload.source_verified:

                raise HTTPException(
                    status_code=422,
                    detail="Source verification required.",
                )

            if item.standardization_approved:

                if item.standardization_method == "unknown":
                    raise HTTPException(
                        status_code=422,
                        detail="Standardization review method required.",
                    )

                catalog_entry = (
                    db.get(
                        LabTestCatalog,
                        result.lab_test_catalog_id,
                    )
                    if result.lab_test_catalog_id
                    else None
                )

                validation = validate_standardization(
                    result,
                    catalog_entry,
                )

                if not validation[
                    "technical_validation_passed"
                ]:
                    raise HTTPException(
                        status_code=422,
                        detail=(
                            "Technical validation failed for "
                            + result.test_name
                        ),
                    )

                result.standardization_review_status = (
                    "approved"
                )

                result.standardization_reviewed_at = now
                result.standardization_reviewed_by = (
                    reviewer.id
                )

            if item.reference_range_verified:
                if not result.reference_ranges:
                    raise HTTPException(
                        status_code=422,
                        detail="Reference range unavailable.",
                    )

            result.standardization_method = (
                item.standardization_method
            )

            result.reference_range_verified = (
                item.reference_range_verified
            )

            result.result_origin = item.result_origin

        db.flush()

        after = calculate_verification_fingerprint(
            report
        )

        report.verification_fingerprint = after

        record_verification_event(
            db=db,
            report_id=report.id,
            reviewer_user_id=reviewer.id,
            action="technical_verification",
            fingerprint=after,
            details={
                "previous_fingerprint": before,
                "verification": payload.model_dump(
                    mode="json"
                ),
                "clinical_approval": False,
            },
        )

        db.flush()

        response = build_verification_status(report)

        db.commit()

        return response

    except Exception:
        db.rollback()
        raise


def get_verification_audit(
    db,
    user_id,
    report_id,
):

    get_owned_report(
        db,
        user_id,
        report_id,
    )

    rows = db.execute(
        text("""
            SELECT
                id,
                reviewer_user_id,
                action,
                fingerprint,
                details,
                created_at
            FROM lab_verification_audit
            WHERE lab_report_id = :report_id
            ORDER BY created_at DESC
            LIMIT 100
        """),
        {
            "report_id": report_id,
        },
    ).mappings().all()

    return [dict(row) for row in rows]
