from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, File, Form, UploadFile
from sqlalchemy.orm import Session

from core.dependencies import get_current_user
from database import get_db
from models.user import User
from schemas.ai_features import (
    LabReportConfirmationResponse,
    LabReportExtractionResponse,
)
from services.ai_features import confirm_lab_report, extract_lab_report

router = APIRouter(prefix="/lab-reports", tags=["Lab Reports"])


@router.post("/extract", response_model=LabReportExtractionResponse)
async def extract_lab_report_data(
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
    patient_profile_id: Annotated[UUID, Form()],
    file: Annotated[UploadFile, File()],
    report_type: Annotated[str, Form()] = "unknown",
):
    """Extract any supported laboratory report without persisting it."""
    return await extract_lab_report(
        db=db,
        current_user_id=current_user.id,
        patient_profile_id=patient_profile_id,
        file=file,
        requested_report_type=report_type,
    )


@router.post("/confirm", response_model=LabReportConfirmationResponse)
async def confirm_and_save_lab_report(
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
    patient_profile_id: Annotated[UUID, Form()],
    extraction_id: Annotated[UUID, Form()],
    report: Annotated[str, Form(description="Extracted LabReportData JSON")],
    file: Annotated[UploadFile | None, File(description="Original PDF or image")] = None,
):
    """Persist the user-confirmed report and its original source document."""
    return await confirm_lab_report(
        db=db,
        current_user_id=current_user.id,
        patient_profile_id=patient_profile_id,
        report_json=report,
        extraction_id=extraction_id,
        file=file,
    )
