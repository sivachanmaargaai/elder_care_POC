from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from core.dependencies import get_current_user
from database import get_db
from models.user import User

from schemas.lab_verification import (
    LabVerificationRequest,
)

from services.lab_verification import (
    require_reviewer,
    get_owned_report,
    build_verification_status,
    submit_verification,
    get_verification_audit,
)


router = APIRouter(
    prefix="/lab-reports",
    tags=["Laboratory Verification"],
)


@router.get("/{report_id}/verification")
def retrieve_verification(
    report_id: UUID,
    current_user: Annotated[
        User, Depends(get_current_user)
    ],
    db: Annotated[Session, Depends(get_db)],
):

    report = get_owned_report(
        db,
        current_user.id,
        report_id,
    )

    return build_verification_status(report)


@router.post("/{report_id}/verification")
def verify_report(
    report_id: UUID,
    payload: LabVerificationRequest,
    current_user: Annotated[
        User, Depends(get_current_user)
    ],
    db: Annotated[Session, Depends(get_db)],
):

    return submit_verification(
        db,
        current_user,
        report_id,
        payload,
    )


@router.get("/{report_id}/verification/audit")
def retrieve_verification_audit(
    report_id: UUID,
    current_user: Annotated[
        User, Depends(get_current_user)
    ],
    db: Annotated[Session, Depends(get_db)],
):

    require_reviewer(current_user)

    return get_verification_audit(
        db,
        current_user.id,
        report_id,
    )
