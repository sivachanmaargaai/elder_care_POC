
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy import select
from sqlalchemy.orm import Session

from core.dependencies import get_current_user
from database import get_db
from models import CareGroup, LabReport, LabResultRecord, PatientProfile
from models.user import User
from schemas.lab_reports import (
    LabReportDetail,
    LabReportListItem,
    LabTestResultResponse,
)

router = APIRouter(prefix="/lab-reports", tags=["Lab Reports"])


def _owned_report_query(user_id: int):
    return (
        select(LabReport)
        .join(
            PatientProfile,
            LabReport.patient_profile_id == PatientProfile.id,
        )
        .join(
            CareGroup,
            PatientProfile.care_group_id == CareGroup.id,
        )
        .where(CareGroup.owner_user_id == user_id)
    )


@router.get("/", response_model=list[LabReportListItem])
def get_lab_reports(
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
    patient_profile_id: UUID | None = None,
    report_type: str | None = Query(default=None, max_length=30),
    limit: int = Query(default=20, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
):
    query = _owned_report_query(current_user.id)

    if patient_profile_id:
        query = query.where(
            LabReport.patient_profile_id == patient_profile_id
        )

    if report_type:
        query = query.where(
            LabReport.report_type == report_type.strip().lower()
        )

    reports = db.scalars(
        query.order_by(
            LabReport.report_date.desc().nullslast(),
            LabReport.created_at.desc(),
        )
        .limit(limit)
        .offset(offset)
    ).all()

    return reports


@router.get("/{lab_report_id}", response_model=LabReportDetail)
def get_lab_report(
    lab_report_id: UUID,
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    report = db.scalars(
        _owned_report_query(current_user.id).where(
            LabReport.id == lab_report_id
        )
    ).first()

    if report is None:
        raise HTTPException(
            status_code=404,
            detail="Laboratory report not found.",
        )

    return report


@router.get(
    "/{lab_report_id}/tests",
    response_model=list[LabTestResultResponse],
)
def get_lab_report_tests(
    lab_report_id: UUID,
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    report = db.scalars(
        _owned_report_query(current_user.id).where(
            LabReport.id == lab_report_id
        )
    ).first()

    if report is None:
        raise HTTPException(
            status_code=404,
            detail="Laboratory report not found.",
        )

    results = db.scalars(
        select(LabResultRecord)
        .where(LabResultRecord.lab_report_id == lab_report_id)
        .order_by(LabResultRecord.test_name.asc())
    ).all()

    return results
