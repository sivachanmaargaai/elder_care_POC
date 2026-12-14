from collections import defaultdict
from datetime import date
from uuid import UUID

from fastapi import HTTPException
from sqlalchemy import case, func, select
from sqlalchemy.orm import Session, selectinload

from models import CareGroup, LabReport, PatientProfile
from models.lab_test_catalog import LabTestCatalog
from services.analysis_readiness import (
    build_analysis_readiness,
    build_data_quality_summary,
)
from services.demographic_validator import validate_demographics
from services.duplicate_validator import get_file_hash, validate_duplicate_reports
from services.reference_range_validator import get_reference_range_context
from services.report_date_validator import validate_report_dates
from services.standardization_validator import validate_standardization
from services.verification_context import (
    build_parameter_verification,
    build_verification_context,
)


def _calculate_age(
    date_of_birth: date | None,
    as_of: date,
) -> int | None:

    if date_of_birth is None or date_of_birth > as_of:
        return None

    return as_of.year - date_of_birth.year - (
        (as_of.month, as_of.day)
        < (date_of_birth.month, date_of_birth.day)
    )


def _validate_date(value: date | None) -> date | None:

    if value is None:
        return None

    if value.year < 1900 or value > date.today():
        return None

    return value


def _remove_reference_ranges(value):

    if isinstance(value, dict):
        return {
            key: _remove_reference_ranges(item)
            for key, item in value.items()
            if key != "reference_ranges"
        }

    if isinstance(value, list):
        return [
            _remove_reference_ranges(item)
            for item in value
        ]

    return value


def _find_conflicting_report_dates(reports, hashes):
    groups = defaultdict(list)
    for report in reports:
        file_hash = hashes[report.id]
        if file_hash is not None:
            groups[file_hash].append(report)

    conflicting_ids = set()

    for items in groups.values():

        if len(items) < 2:
            continue

        date_pairs = {
            (
                item.report_date,
                item.specimen_collection_date,
            )
            for item in items
        }

        if len(date_pairs) > 1:
            conflicting_ids.update(
                item.id for item in items
            )

    return conflicting_ids


def get_patient_report_history(
    db: Session,
    current_user_id: int,
    patient_profile_id: UUID,
    start_date: date | None = None,
    end_date: date | None = None,
    include_hybrid_fields: bool = False,
) -> dict:

    # Validate optional date range
    if (
        start_date is not None
        and end_date is not None
        and start_date > end_date
    ):
        raise HTTPException(
            status_code=422,
            detail="start_date must be earlier than or equal to end_date.",
        )

    # Validate patient ownership
    patient = db.scalar(
        select(PatientProfile)
        .join(
            CareGroup,
            PatientProfile.care_group_id == CareGroup.id,
        )
        .where(
            PatientProfile.id == patient_profile_id,
            CareGroup.owner_user_id == current_user_id,
        )
    )

    if patient is None:
        raise HTTPException(
            status_code=404,
            detail="Patient profile not found.",
        )

    # Ignore clearly invalid dates during filtering
    valid_collection_date = case(
        (
            LabReport.specimen_collection_date.between(
                date(1900, 1, 1),
                date.today(),
            ),
            LabReport.specimen_collection_date,
        ),
        else_=None,
    )

    valid_report_date = case(
        (
            LabReport.report_date.between(
                date(1900, 1, 1),
                date.today(),
            ),
            LabReport.report_date,
        ),
        else_=None,
    )

    effective_report_date = func.coalesce(
        valid_collection_date,
        valid_report_date,
    )

    # Retrieve reports for the requested patient
    query = (
        select(LabReport)
        .where(
            LabReport.patient_profile_id == patient_profile_id
        )
        .options(selectinload(LabReport.results))
    )

    # Apply optional date filters
    if start_date is not None:
        query = query.where(
            effective_report_date >= start_date
        )

    if end_date is not None:
        query = query.where(
            effective_report_date <= end_date
        )

    query = query.order_by(
        effective_report_date.desc().nulls_last(),
        LabReport.created_at.desc(),
    )

    reports = db.scalars(query).all()

    # Date filters must not hide a duplicate outside the selected period.
    all_patient_reports = reports
    if reports and (start_date is not None or end_date is not None):
        all_patient_reports = db.scalars(
            select(LabReport)
            .where(LabReport.patient_profile_id == patient_profile_id)
            .options(selectinload(LabReport.results))
        ).all()

    hashes = {report.id: get_file_hash(report) for report in all_patient_reports}
    conflicting_date_ids = _find_conflicting_report_dates(all_patient_reports, hashes)
    duplicate_results = validate_duplicate_reports(all_patient_reports, hashes=hashes)

    catalog_entries = db.scalars(
        select(LabTestCatalog)
    ).all() if reports else []

    catalog_by_id = {
        entry.id: entry
        for entry in catalog_entries
    }

    response_items = []

    for report in reports:

        # Exclude reports containing no test results
        if not report.results:
            continue

        # Validate report dates
        report_date = _validate_date(
            report.report_date
        )

        collection_date = _validate_date(
            report.specimen_collection_date
        )

        date_review_status = None

        if report_date is None or collection_date is None:
            date_review_status = "needs_review"

        # Retrieve demographics extracted from the PDF
        extracted_context = (
            report.extracted_patient_context or {}
        )

        pdf_patient_context = {
            "date_of_birth": extracted_context.get(
                "date_of_birth"
            ),
            "age_years": extracted_context.get(
                "age_years"
            ),
            "sex": extracted_context.get(
                "sex"
            ),
        }

        demographic_validation = validate_demographics(
            profile_context={
                "date_of_birth": patient.date_of_birth,
                "sex": patient.gender,
            },
            report_context=pdf_patient_context,
            reference_date=collection_date or report_date,
        )

        date_validation = validate_report_dates(
            report_date=report.report_date,
            collection_date=report.specimen_collection_date,
            conflicting_duplicate_dates=(
                report.id in conflicting_date_ids
            ),
        )

        date_review_status = "needs_review"

        verification_context = build_verification_context(
            report
        )

        if (
            verification_context["source_verified"]
            and verification_context["date_verified"]
            and date_validation["status"] == "unverified"
            and report_date is not None
            and collection_date is not None
        ):
            date_validation["status"] = "verified"
            date_validation["source_verified"] = True

            date_validation["issues"] = [
                issue
                for issue in date_validation["issues"]
                if issue != "source_date_not_verified"
            ]

            date_validation["requires_manual_review"] = False

            date_validation["trend_analysis_allowed"] = True

            date_review_status = "verified"

        parameters = []

        for result in sorted(
            report.results,
            key=lambda item: item.test_name.casefold(),
        ):

            standardization_validation = validate_standardization(
                result,
                catalog_by_id.get(
                    result.lab_test_catalog_id
                ),
            )

            parameter_verification = build_parameter_verification(
                result=result,
                verification_context=verification_context,
                technical_validation=standardization_validation[
                    "technical_validation_passed"
                ],
            )

            standardization_validation[
                "standardization_approved"
            ] = parameter_verification[
                "standardization_approved"
            ]

            standardization_validation[
                "requires_manual_review"
            ] = parameter_verification[
                "requires_manual_review"
            ]

            if parameter_verification["standardization_approved"]:
                standardization_validation["issues"] = [
                    issue
                    for issue in standardization_validation["issues"]
                    if issue != "manual_approval_not_recorded"
                ]

            reference_context = get_reference_range_context(
                result.reference_ranges
            )

            reference_context[
                "laboratory_reference_verified"
            ] = bool(
                reference_context["laboratory_reference_available"]
                and parameter_verification[
                    "reference_range_verified"
                ]
            )

            parameters.append({
                "test_name": result.test_name,

                "reference_range_context": reference_context,
                "standard_test_name": result.standard_test_name,
                "standardization_status": (
                    result.standardization_status
                    if standardization_validation[
                        "technical_validation_passed"
                    ]
                    else "needs_review"
                ),
                "standardization_validation": (
                    standardization_validation
                ),
                "standardization_method": parameter_verification["standardization_method"],
                "standardization_review_status": parameter_verification["standardization_review_status"],
                "value_numeric": result.value_numeric,
                "value_text": result.value_text,
                "unit": result.unit,
                "result_origin": parameter_verification["result_origin"],
                "status": result.status,
                "abnormal_flag": result.abnormal_flag,
                "components": _remove_reference_ranges(
                    result.components or []
                ),
                "specimen": result.specimen,
                "method": result.method,
                "source_page": result.source_page,
                "original_text": result.original_text,
                "extraction_confidence": result.extraction_confidence,
                "review_status": result.review_status,
            })
            if include_hybrid_fields:
                parameters[-1]["_hybrid_source"] = {
                    "test_date": result.test_date,
                    "reference_ranges": result.reference_ranges,
                    "result_origin": result.result_origin,
                }

        analysis_readiness = build_analysis_readiness(
            demographic=demographic_validation,
            date_validation=date_validation,
            duplicate=duplicate_results[report.id],
            parameters=parameters,
            verification_context=verification_context,
        )


        response_items.append({
            "report_id": str(report.id),
            "file_name": report.original_filename,

            "report": {
                "report_name": report.report_name,
                "report_type": report.report_type,
                "laboratory_name": report.laboratory_name,

                "patient_context": pdf_patient_context,
                "demographic_validation": demographic_validation,

                "report_date": report_date,
                "sample_collection_date": collection_date,

                "sample_collection_time": (
                    report.specimen_collection_time
                ),

                "date_review_status": date_review_status,
                "date_validation": date_validation,
                "duplicate_validation": duplicate_results[report.id],
                "analysis_readiness": analysis_readiness,
                "verification_context": verification_context,

                "fasting_status": (
                    report.fasting_status or "unknown"
                ).lower(),

                "fasting_duration_hours": (
                    report.fasting_duration_hours
                ),

                "specimen": report.specimen,
                "parameters": parameters,
            },
        })
        if include_hybrid_fields:
            response_items[-1]["_hybrid_source"] = {
                "extraction_id": report.extraction_id,
                "confirmed_extraction_snapshot": report.confirmed_extraction_snapshot,
                "historical_extraction_evidence": report.historical_extraction_evidence,
            }

    return {
        "patient_profile_id": patient.id,

        "patient_context": {
            "date_of_birth": patient.date_of_birth,

            "age_years": _calculate_age(
                patient.date_of_birth,
                date.today(),
            ),

            "sex": patient.gender,
        },

        "data_quality_summary": build_data_quality_summary(
            response_items
        ),


        "total_reports": len(response_items),

        "reports": response_items,
    }
