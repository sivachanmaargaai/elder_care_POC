from services.verification_fingerprint import (
    is_verification_current,
)


def build_verification_context(report):

    current = is_verification_current(report)

    synthetic = report.is_synthetic

    return {
        "verification_status": (
            "verified"
            if current and report.source_verified
            else "partially_verified"
            if current
            else "stale"
            if report.verification_fingerprint
            else "pending"
        ),

        "verification_current": current,

        "source_verified": bool(
            current and report.source_verified
        ),

        "date_verified": bool(
            current and report.date_verified
        ),

        "patient_identity_verified": bool(
            current and report.patient_identity_verified
        ),

        "is_synthetic": synthetic,

        "data_classification": (
            "synthetic"
            if synthetic is True
            else "non_synthetic"
            if synthetic is False and current
            else "unknown"
        ),

        "verified_at": (
            report.verified_at
            if current else None
        ),

        "verified_by": (
            report.verified_by
            if current else None
        ),

        "requires_manual_review": (
            not current
            or not report.source_verified
            or not report.date_verified
            or not report.patient_identity_verified
            or synthetic is not False
        ),
    }


def build_parameter_verification(
    result,
    verification_context,
    technical_validation,
):

    current = (
        verification_context["verification_current"]
        and verification_context["source_verified"]
    )

    approved = bool(
        current
        and technical_validation
        and result.standardization_review_status
        == "approved"
        and result.standardization_reviewed_by
        is not None
        and result.standardization_reviewed_at
        is not None
    )

    return {
        "standardization_approved": approved,

        "standardization_method": (
            result.standardization_method or "unknown"
            if current else "unknown"
        ),

        "standardization_review_status": (
            "approved"
            if approved else "pending"
        ),

        "reference_range_verified": bool(
            current
            and result.reference_range_verified
            and result.reference_ranges
        ),

        "result_origin": (
            result.result_origin or "unknown"
            if current else "unknown"
        ),

        "requires_manual_review": not approved,
    }
