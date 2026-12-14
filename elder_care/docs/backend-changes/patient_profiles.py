"""Authenticated profile choices for the Flutter report upload flow."""
from typing import Annotated

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from core.dependencies import get_current_user
from database import get_db
from models.user import User
from schemas.auth import OnboardingProfileResponse
from services.patient_profiles import list_owned_profiles

router = APIRouter(prefix="/auth", tags=["Patient Profiles"])


@router.get("/patient-profiles", response_model=list[OnboardingProfileResponse])
def patient_profiles(
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    return [
        OnboardingProfileResponse(
            id=profile.id,
            relationship=profile.relationship_type,
            full_name=profile.full_name,
        )
        for profile in list_owned_profiles(db, current_user.id)
    ]
