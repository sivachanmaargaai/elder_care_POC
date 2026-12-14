from datetime import date


def parse_date(value):
    if value is None:
        return None

    if isinstance(value, date):
        parsed = value
    else:
        try:
            parsed = date.fromisoformat(str(value))
        except (ValueError, TypeError):
            return None

    if parsed.year < 1900 or parsed > date.today():
        return None

    return parsed


def calculate_age(dob, reference_date):
    if dob is None or reference_date is None:
        return None

    if dob > reference_date:
        return None

    return reference_date.year - dob.year - (
        (reference_date.month, reference_date.day)
        < (dob.month, dob.day)
    )


def normalize_sex(value):
    if value is None:
        return None

    value = str(value).strip().lower()

    mapping = {
        "m": "male",
        "male": "male",
        "f": "female",
        "female": "female",
        "other": "other",
    }

    return mapping.get(value)


def validate_demographics(
    profile_context,
    report_context,
    reference_date=None,
):
    conflicts = []
    missing = []
    warnings = []

    reference_date = parse_date(reference_date)

    profile_dob = parse_date(
        profile_context.get("date_of_birth")
    )

    report_dob = parse_date(
        report_context.get("date_of_birth")
    )

    profile_sex = normalize_sex(
        profile_context.get("sex")
    )

    report_sex = normalize_sex(
        report_context.get("sex")
    )

    reported_age = report_context.get("age_years")

    if (
        type(reported_age) is not int
        or not 0 <= reported_age <= 130
    ):
        reported_age = None

    # Validate date of birth
    if profile_dob is None or report_dob is None:
        missing.append("date_of_birth")

    elif profile_dob != report_dob:
        conflicts.append("date_of_birth")

    # Calculate age at the report date
    expected_profile_age = calculate_age(
        profile_dob,
        reference_date,
    )

    expected_report_age = calculate_age(
        report_dob,
        reference_date,
    )

    if reference_date is None:
        warnings.append(
            "Report date unavailable for historical age validation."
        )

    # Compare reported age with registered DOB
    if reported_age is None or expected_profile_age is None:
        missing.append("age_years")

    elif reported_age != expected_profile_age:
        conflicts.append("age_years")

    # Validate internal PDF age and DOB consistency
    if (
        reported_age is not None
        and expected_report_age is not None
        and reported_age != expected_report_age
    ):
        if "age_years" not in conflicts:
            conflicts.append("age_years")

        warnings.append(
            "Reported age is inconsistent with PDF date of birth."
        )

    if reference_date is not None:
        if (
            profile_dob is not None
            and profile_dob > reference_date
        ) or (
            report_dob is not None
            and report_dob > reference_date
        ):
            if "date_of_birth" not in conflicts:
                conflicts.append("date_of_birth")

            warnings.append(
                "Date of birth occurs after the report reference date."
            )

    # Validate sex without case sensitivity
    if profile_sex is None or report_sex is None:
        missing.append("sex")

    elif profile_sex != report_sex:
        conflicts.append("sex")

    # Determine overall status
    if conflicts:
        status = "conflict_detected"

    elif missing:
        status = "insufficient_data"

    else:
        status = "matched"

    age_allowed = (
        status == "matched"
        and reference_date is not None
        and reported_age is not None
    )

    sex_allowed = (
        status == "matched"
        and profile_sex in {"male", "female"}
        and profile_sex == report_sex
    )

    return {
        "status": status,
        "conflicting_fields": conflicts,
        "missing_fields": missing,
        "warnings": warnings,
        "requires_manual_review": status != "matched",
        "reference_date": reference_date,
        "expected_profile_age": expected_profile_age,
        "reported_age": reported_age,
        "age_based_analysis_allowed": age_allowed,
        "sex_based_analysis_allowed": sex_allowed,
    }
