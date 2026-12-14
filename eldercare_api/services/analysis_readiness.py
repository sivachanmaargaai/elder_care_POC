def build_analysis_readiness(
    demographic,
    date_validation,
    duplicate,
    parameters,
    verification_context=None,
):

    verification_context = verification_context or {}

    issues = []
    warnings = []

    total = len(parameters)

    technically_valid = sum(
        p.get(
            "standardization_validation", {}
        ).get(
            "technical_validation_passed"
        ) is True
        for p in parameters
    )

    approved = sum(
        p.get(
            "standardization_validation", {}
        ).get(
            "standardization_approved"
        ) is True
        for p in parameters
    )

    # Demographic validation.

    demographic_status = demographic.get("status")

    if demographic_status == "conflict_detected":
        issues.append("demographic_conflict")

    elif demographic_status != "matched":
        issues.append("demographic_data_incomplete")

    # Date validation.

    date_status = date_validation.get("status")

    if date_status == "conflict_detected":
        issues.append("report_date_conflict")

    elif date_status == "invalid_date":
        issues.append("invalid_report_date")

    elif date_status == "missing_date":
        issues.append("missing_report_date")

    if date_validation.get("source_verified") is not True:
        issues.append("report_date_not_verified")

    # Duplicate and association validation.

    duplicate_status = duplicate.get("status")

    duplicate_issues = {
        "confirmed_duplicate": "duplicate_report",
        "possible_duplicate": "possible_duplicate_report",
        "association_conflict": "report_association_conflict",
    }

    if duplicate_status in duplicate_issues:

        issues.append(
            duplicate_issues[duplicate_status]
        )

    elif duplicate_status != "unique":
        issues.append("duplicate_validation_incomplete")

    if duplicate.get(
        "independent_analysis_allowed"
    ) is not True:

        issues.append("independent_analysis_not_allowed")

    # Laboratory parameter validation.

    if total == 0:
        issues.append("no_lab_parameters")

    if technically_valid != total:

        issues.append(
            "parameter_technical_validation_failed"
        )

    if approved != total:

        issues.append(
            "standardization_approval_pending"
        )

    # Reference range provenance.

    missing_references = sum(
        p.get(
            "reference_range_context", {}
        ).get(
            "laboratory_reference_available"
        ) is not True
        for p in parameters
    )

    unverified_references = sum(
        p.get(
            "reference_range_context", {}
        ).get(
            "laboratory_reference_verified"
        ) is not True
        for p in parameters
    )

    if missing_references:

        warnings.append(
            "laboratory_reference_ranges_missing"
        )

    if unverified_references:

        warnings.append(
            "laboratory_reference_ranges_not_verified"
        )

    # Persistent verification validation.

    if verification_context.get(
        "verification_current"
    ) is not True:

        issues.append("report_verification_not_current")

    if verification_context.get(
        "source_verified"
    ) is not True:

        issues.append("report_source_not_verified")

    # Synthetic data must never enter clinical analysis.

    synthetic = verification_context.get(
        "is_synthetic"
    )

    if synthetic is True:

        issues.append(
            "synthetic_report_not_for_clinical_use"
        )

    elif (
        synthetic is not False
        or verification_context.get(
            "data_classification"
        ) != "non_synthetic"
    ):

        issues.append(
            "report_classification_unknown"
        )

    if verification_context.get(
        "patient_identity_verified"
    ) is not True:

        issues.append("patient_identity_not_verified")

    # Clinical release remains disabled until
    # qualified clinical authorization is implemented.

    issues.append(
        "clinical_authorization_not_implemented"
    )

    ready = not issues

    return {
        "status": "ready" if ready else "blocked",

        "clinical_analysis_allowed": ready,

        "age_based_analysis_allowed": (
            ready
            and demographic.get(
                "age_based_analysis_allowed"
            ) is True
        ),

        "sex_based_analysis_allowed": (
            ready
            and demographic.get(
                "sex_based_analysis_allowed"
            ) is True
        ),

        "trend_analysis_allowed": (
            ready
            and date_validation.get(
                "trend_analysis_allowed"
            ) is True
        ),

        "independent_analysis_allowed": (
            ready
            and duplicate.get(
                "independent_analysis_allowed"
            ) is True
        ),

        "total_parameters": total,

        "technically_valid_parameters": technically_valid,

        "approved_parameters": approved,

        "blocking_issues": sorted(set(issues)),

        "warnings": warnings,

        "requires_manual_review": not ready,
    }


def build_data_quality_summary(reports):

    readiness = [
        item["report"]["analysis_readiness"]
        for item in reports
    ]

    total_reports = len(readiness)

    ready_reports = sum(
        item["clinical_analysis_allowed"] is True
        for item in readiness
    )

    blocked_reports = total_reports - ready_reports

    if total_reports == 0:
        status = "no_data"

    elif ready_reports == 0:
        status = "blocked"

    elif blocked_reports:
        status = "partially_ready"

    else:
        status = "ready"

    return {
        "status": status,

        "total_reports": total_reports,

        "analysis_ready_reports": ready_reports,

        "blocked_reports": blocked_reports,

        "total_parameters": sum(
            item["total_parameters"]
            for item in readiness
        ),

        "technically_valid_parameters": sum(
            item["technically_valid_parameters"]
            for item in readiness
        ),

        "approved_parameters": sum(
            item["approved_parameters"]
            for item in readiness
        ),

        "requires_manual_review": blocked_reports > 0,
    }
