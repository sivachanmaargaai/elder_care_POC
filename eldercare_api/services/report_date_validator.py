from datetime import date


def is_valid_date(value):

    return (
        isinstance(value, date)
        and date(1900, 1, 1) <= value <= date.today()
    )


def validate_report_dates(
    report_date,
    collection_date,
    conflicting_duplicate_dates=False,
):

    issues = []

    valid_report_date = (
        report_date if is_valid_date(report_date) else None
    )

    valid_collection_date = (
        collection_date if is_valid_date(collection_date) else None
    )

    if report_date is None:
        issues.append("missing_report_date")

    elif valid_report_date is None:
        issues.append("invalid_report_date")

    if collection_date is None:
        issues.append("missing_collection_date")

    elif valid_collection_date is None:
        issues.append("invalid_collection_date")

    if (
        valid_report_date is not None
        and valid_collection_date is not None
        and valid_collection_date > valid_report_date
    ):
        issues.append("collection_date_after_report_date")

    if conflicting_duplicate_dates:
        issues.append(
            "conflicting_dates_for_identical_pdf"
        )

    effective_date = None
    date_source = None

    if (
        "collection_date_after_report_date" in issues
        or "conflicting_dates_for_identical_pdf" in issues
    ):
        status = "conflict_detected"

    elif (
        "invalid_report_date" in issues
        or "invalid_collection_date" in issues
    ):
        status = "invalid_date"

    elif (
        valid_report_date is None
        and valid_collection_date is None
    ):
        status = "missing_date"

    else:
        status = "unverified"

        if valid_collection_date is not None:
            effective_date = valid_collection_date
            date_source = "specimen_collection_date"

        else:
            effective_date = valid_report_date
            date_source = "report_date"

        issues.append("source_date_not_verified")

    return {
        "status": status,
        "effective_date": effective_date,
        "date_source": date_source,
        "source_verified": False,
        "issues": issues,
        "requires_manual_review": True,
        "trend_analysis_allowed": False,
    }
