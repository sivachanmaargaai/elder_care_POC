from decimal import Decimal, InvalidOperation


UNIT_RULES = {
    "total_cholesterol": {"mg/dl"},
    "ldl_cholesterol": {"mg/dl"},
    "hdl_cholesterol": {"mg/dl"},
    "triglycerides": {"mg/dl"},
    "non_hdl_cholesterol": {"mg/dl"},
    "total_cholesterol_hdl_ratio": {
        "ratio", "dimensionless", "1"
    },
    "ldl_hdl_ratio": {
        "ratio", "dimensionless", "1"
    },
}


def normalize_unit(value):

    if value is None:
        return None

    return "".join(
        str(value).strip().lower().split()
    )


def validate_numeric_value(value):

    if value is None:
        return False

    try:
        numeric = Decimal(str(value))

        return (
            numeric.is_finite()
            and numeric >= 0
        )

    except (InvalidOperation, ValueError, TypeError):
        return False


def validate_standardization(result, catalog_entry):

    issues = []

    standard_name = result.standard_test_name

    catalog_match_valid = (
        catalog_entry is not None
        and result.lab_test_catalog_id is not None
        and catalog_entry.id == result.lab_test_catalog_id
        and catalog_entry.is_active is True
        and catalog_entry.standard_test_name == standard_name
        and result.standardization_status in {
            "matched", "standardized"
        }
    )

    if not catalog_match_valid:
        issues.append("catalog_mapping_invalid")

    expected_units = UNIT_RULES.get(standard_name)

    normalized_unit = normalize_unit(result.unit)

    unit_validation_passed = (
        normalized_unit in expected_units
        if expected_units is not None
        and normalized_unit is not None
        else False
    )

    if expected_units is None:
        issues.append("unit_rule_unavailable")

    elif normalized_unit is None:
        issues.append("measurement_unit_missing")

    elif not unit_validation_passed:
        issues.append("measurement_unit_mismatch")

    numeric_value_valid = validate_numeric_value(
        result.value_numeric
    )

    if not numeric_value_valid:
        issues.append("invalid_or_missing_numeric_value")

    technical_validation_passed = (
        catalog_match_valid
        and unit_validation_passed
        and numeric_value_valid
    )

    issues.append("manual_approval_not_recorded")

    return {
        "status": (
            "validation_passed"
            if technical_validation_passed
            else "needs_review"
        ),
        "catalog_match_valid": catalog_match_valid,
        "unit_validation_passed": unit_validation_passed,
        "numeric_value_valid": numeric_value_valid,
        "expected_units": sorted(expected_units or []),
        "actual_unit": result.unit,
        "technical_validation_passed": (
            technical_validation_passed
        ),
        "standardization_approved": False,
        "requires_manual_review": True,
        "issues": issues,
    }
