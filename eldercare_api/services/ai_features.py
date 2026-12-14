import asyncio
import logging
import time
from collections import OrderedDict
from datetime import UTC, datetime
from pathlib import Path
from uuid import UUID

from fastapi import HTTPException, UploadFile
from openai import APITimeoutError
from pydantic import ValidationError
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session
from starlette.concurrency import run_in_threadpool

from models.care_group import CareGroup
from models.lab_report import LabReport, LabResultRecord
from models.lab_test_catalog import LabTestCatalog
from models.patient_profile import PatientProfile
from schemas.ai_features import (
    LabReportConfirmationResponse,
    LabReportData,
    LabReportExtractionResponse,
)
from services.extraction_session import (
    calculate_file_hash,
    create_extraction_session,
    delete_extraction_session,
    pending_upload,
    remember_upload,
    validate_extraction_session,
)
from services.lab_report_extractor import (
    extract_lab_report as run_lab_report_extraction,
)
from services.lab_report_storage import delete_lab_report_file, save_lab_report_file

logger = logging.getLogger(__name__)
MAX_FILE_SIZE = 10 * 1024 * 1024
ALLOWED_TYPES = {
    "application/pdf": b"%PDF-",
    "image/jpeg": b"\xff\xd8\xff",
    "image/png": b'\x89PNG\r\n\x1a\n',
}
SUPPORTED_REPORT_TYPES = {
    "blood", "urine", "stool", "culture", "serology",
    "hormone", "coagulation", "other", "unknown",
}


def _check_patient_ownership(db: Session, current_user_id: int, patient_profile_id: UUID):
    patient = (
        db.query(PatientProfile)
        .join(CareGroup, PatientProfile.care_group_id == CareGroup.id)
        .filter(
            PatientProfile.id == patient_profile_id,
            CareGroup.owner_user_id == current_user_id,
        )
        .first()
    )
    if patient is None:
        raise HTTPException(status_code=404, detail="Patient profile not found.")
    return patient


async def _read_validated_file(file: UploadFile) -> tuple[bytes, str, str]:
    content_type = file.content_type or ""
    signature = ALLOWED_TYPES.get(content_type)
    if signature is None:
        raise HTTPException(status_code=400, detail="Only PDF, JPG and PNG files are allowed.")
    content = await file.read(MAX_FILE_SIZE + 1)
    if not content:
        raise HTTPException(status_code=400, detail="Uploaded file is empty.")
    if len(content) > MAX_FILE_SIZE:
        raise HTTPException(status_code=413, detail="Maximum file size is 10 MB.")
    if not content.startswith(signature):
        raise HTTPException(status_code=400, detail="File content does not match the declared file type.")
    filename = Path(file.filename or "laboratory_report").name[:255]
    return content, content_type, filename


def _check_duplicate_report(
    db: Session,
    patient_profile_id: UUID,
    file_hash: str,
):
    existing = db.query(LabReport.id).filter(
        LabReport.patient_profile_id == patient_profile_id,
        LabReport.file_sha256 == file_hash,
    ).first()

    if existing is not None:
        raise HTTPException(
            status_code=409,
            detail={
                "message": "This PDF has already been saved.",
                "lab_report_id": str(existing.id),
            },
        )


def _load_catalog(db: Session, patient_profile_id: UUID, file_hash: str):
    _check_duplicate_report(db, patient_profile_id, file_hash)
    entries = (
        db.query(LabTestCatalog.standard_test_name, LabTestCatalog.description)
        .filter(LabTestCatalog.is_active.is_(True))
        .order_by(LabTestCatalog.standard_test_name.asc())
        .all()
    )
    db.close()  # Release the read transaction while waiting for the model.
    return [{"standard_test_name": e.standard_test_name, "description": e.description} for e in entries]


_extracting = {}
# Short window for a lost response or a reselected document. Only cache successful
# model output, never the user's edited draft or the original file.
_recent_extractions = OrderedDict()
_RETRY_SECONDS = 120


def _expire_extraction(key):
    item = _recent_extractions.get(key)
    if item and item[0] <= time.monotonic():
        _recent_extractions.pop(key, None)


async def _extract_once(scope, content, filename, content_type, report_type, catalog):
    # Only share work after the caller has passed ownership and duplicate checks.
    loop = asyncio.get_running_loop()
    key = (scope, filename, content_type, report_type,
           tuple((item["standard_test_name"], item.get("description")) for item in catalog))
    pending_key = (loop, key)
    cached = _recent_extractions.get(key)
    if cached and cached[0] > time.monotonic():
        return cached[1].model_copy(deep=True), "ai_catalog_mapping"

    async def run():
        try:
            report = await run_lab_report_extraction(content, filename, content_type, report_type, catalog)
            if report.parameters and len(report.model_dump_json()) < 256_000:
                _recent_extractions[key] = (time.monotonic() + _RETRY_SECONDS, report)
                _recent_extractions.move_to_end(key)
                if len(_recent_extractions) > 16:
                    _recent_extractions.popitem(last=False)
                loop.call_later(_RETRY_SECONDS, _expire_extraction, key)
            return report, "ai_catalog_mapping"
        finally:
            _extracting.pop(pending_key, None)

    if pending_key not in _extracting:
        _extracting[pending_key] = asyncio.create_task(run())
    report, method = await asyncio.shield(_extracting[pending_key])
    return report.model_copy(deep=True), method


async def extract_lab_report(
    db: Session, current_user_id: int, patient_profile_id: UUID,
    file: UploadFile, requested_report_type: str = "unknown",
) -> LabReportExtractionResponse:
    started = time.perf_counter()
    await run_in_threadpool(_check_patient_ownership, db, current_user_id, patient_profile_id)
    requested_report_type = (requested_report_type or "unknown").strip().lower()
    if requested_report_type not in SUPPORTED_REPORT_TYPES:
        raise HTTPException(status_code=422, detail="Unsupported laboratory report type.")
    content, content_type, filename = await _read_validated_file(file)

    file_hash = calculate_file_hash(content)

    catalog_payload = await run_in_threadpool(_load_catalog, db, patient_profile_id, file_hash)
    valid_names = {entry["standard_test_name"] for entry in catalog_payload}
    prepared = time.perf_counter()
    try:
        report, method = await _extract_once(
            (current_user_id, patient_profile_id, file_hash),
            content, filename, content_type, requested_report_type, catalog_payload
        )
    except (TimeoutError, APITimeoutError) as exc:
        logger.warning("Laboratory report extraction timed out.")
        raise HTTPException(
            status_code=504,
            detail="Laboratory report extraction timed out. Please try again.",
        ) from exc
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    except Exception as exc:
        logger.exception("Laboratory report extraction failed.")
        raise HTTPException(
            status_code=502,
            detail="Unable to process the laboratory report. Please try again.",
        ) from exc

    # AI output is not equivalent to human approval.

    if report.is_synthetic is not True:
        report.is_synthetic = None

    for parameter in report.parameters:
        if parameter.standard_test_name not in valid_names:
            parameter.standard_test_name = None
        parameter.standardization_status = "matched" if parameter.standard_test_name else "needs_review"
        if parameter.review_status != "unreadable":
            parameter.review_status = "needs_review"

        for component in parameter.components:
            if component.review_status != "unreadable":
                component.review_status = "needs_review"

    extracted = time.perf_counter()
    extraction_id = await create_extraction_session(
        mapping_method=method,
        user_id=current_user_id,
        patient_profile_id=patient_profile_id,
        file_hash=file_hash,
        report=report,
    )

    remember_upload(extraction_id, content, content_type, filename)
    logging.getLogger("uvicorn.error").info(
        "LAB_REVIEW_READY method=%s bytes=%d rows=%d prep=%.3fs extraction=%.3fs session=%.3fs",
        method, len(content), len(report.parameters), prepared - started, extracted - prepared,
        time.perf_counter() - extracted,
    )
    return LabReportExtractionResponse(
        can_confirm_without_file=True,
        extraction_id=extraction_id,
        patient_profile_id=patient_profile_id,
        file_name=filename,
        file_type=content_type,
        extraction_status="completed",
        requested_report_type=requested_report_type,
        detected_report_type=report.report_type,
        message="Laboratory report extracted. Review and confirm the information before saving.",
        report=report,
    )


async def confirm_lab_report(
    db: Session, current_user_id: int, patient_profile_id: UUID,
    report_json: str, file: UploadFile | None,
    extraction_id: UUID,
) -> LabReportConfirmationResponse:
    await run_in_threadpool(_check_patient_ownership, db, current_user_id, patient_profile_id)
    try:
        report = LabReportData.model_validate_json(report_json)
    except ValidationError as exc:
        raise HTTPException(
            status_code=422,
            detail=exc.errors(include_url=False)
        ) from exc

    if not report.parameters:
        raise HTTPException(
            status_code=422,
            detail="The laboratory report contains no test parameters.",
        )

    if file is None:
        content, content_type, filename = pending_upload(extraction_id)
    else:
        content, content_type, filename = await _read_validated_file(file)
    file_hash = calculate_file_hash(content)

    session = await validate_extraction_session(
        extraction_id=extraction_id,
        user_id=current_user_id,
        patient_profile_id=patient_profile_id,
        file_hash=file_hash,
        report=report,
    )

    response = await run_in_threadpool(
        _store_confirmed, db, patient_profile_id, extraction_id, report,
        content, content_type, filename, file_hash,
        (session or {}).get("mapping_method", "ai_catalog_mapping"),
    )
    for key in list(_recent_extractions):
        if key[0] == (current_user_id, patient_profile_id, file_hash):
            _recent_extractions.pop(key, None)
    await delete_extraction_session(extraction_id)
    return response


def _store_confirmed(db, patient_profile_id, extraction_id, report,
                     content, content_type, filename, file_hash, mapping_method):
    _check_duplicate_report(db, patient_profile_id, file_hash)
    storage_key = None

    try:
        storage_key = save_lab_report_file(content, content_type)

        lab_report = LabReport(
            patient_profile_id=patient_profile_id,
            extraction_id=extraction_id,
            confirmed_extraction_snapshot=report.model_dump(mode="json"),
            file_sha256=file_hash,
            is_synthetic=(
                True if report.is_synthetic is True else None
            ),
            source_verified=False,
            date_verified=False,
            patient_identity_verified=False,
            extracted_patient_context=report.patient_context.model_dump(
                mode="json"
            ),
            report_name=report.report_name,
            report_type=report.report_type,
            laboratory_name=report.laboratory_name,
            report_date=report.report_date,
            specimen=report.specimen,
            specimen_collection_date=report.specimen_collection_date,
            specimen_collection_time=report.specimen_collection_time,
            fasting_status=report.fasting_status,
            fasting_duration_hours=report.fasting_duration_hours,
            original_filename=filename,
            storage_key=storage_key,
            mime_type=content_type,
        )

        active_catalog_by_name = {
            entry.standard_test_name: entry
            for entry in db.query(LabTestCatalog.id, LabTestCatalog.standard_test_name)
            .filter(LabTestCatalog.is_active.is_(True)).all()
        }
        for item in report.parameters:
            catalog_entry = active_catalog_by_name.get(item.standard_test_name) if item.standard_test_name else None
            standard_name = catalog_entry.standard_test_name if catalog_entry else None
            lab_report.results.append(LabResultRecord(
                test_name=item.test_name,
                result_origin=item.result_origin,
                standard_test_name=standard_name,
                standardization_status="matched" if catalog_entry else "needs_review",
                lab_test_catalog_id=catalog_entry.id if catalog_entry else None,
                standardization_method=(
                    mapping_method if catalog_entry else "unknown"
                ),
                standardization_review_status="pending",
                reference_range_verified=False,
                test_date=item.test_date,
                value_numeric=item.value_numeric,
                value_text=item.value_text,
                unit=item.unit,
                reference_ranges=[r.model_dump(mode="json", exclude_none=True) for r in item.reference_ranges],
                status=item.status,
                abnormal_flag=item.abnormal_flag,
                components=[c.model_dump(mode="json", exclude_none=True) for c in item.components],
                specimen=item.specimen,
                method=item.method,
                source_page=item.source_page,
                original_text=item.original_text,
                extraction_confidence=item.extraction_confidence,
                review_status=(
                    "unreadable"
                    if item.review_status == "unreadable"
                    else "needs_review"
                ),
            ))
        db.add(lab_report)
        db.flush()

        confirmation_response = LabReportConfirmationResponse(
            lab_report_id=lab_report.id,
            patient_profile_id=patient_profile_id,
            report_type=report.report_type,
            report_name=report.report_name,
            results_saved=len(report.parameters),
            file_name=filename,
            message="Laboratory report and confirmed results saved successfully.",
            created_at=lab_report.created_at or datetime.now(UTC),
        )

        db.commit()
    except IntegrityError as exc:
        db.rollback()

        if storage_key:
            delete_lab_report_file(storage_key)

        constraint = getattr(
            getattr(exc.orig, "diag", None),
            "constraint_name",
            None,
        )

        if constraint == "uq_lab_reports_patient_file_sha256":
            raise HTTPException(
                status_code=409,
                detail="This PDF has already been saved.",
            ) from exc

        logger.exception("Laboratory report integrity error.")

        raise HTTPException(
            status_code=500,
            detail="Unable to save laboratory report.",
        ) from exc

    except Exception as exc:
        db.rollback()
        if storage_key:
            delete_lab_report_file(storage_key)
        logger.exception("Confirmed laboratory report could not be saved.")
        raise HTTPException(status_code=500, detail="Unable to save the confirmed laboratory report.") from exc

    return confirmation_response
