from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy import select
from sqlalchemy.orm import Session

from core.dependencies import get_current_user
from database import get_db
from models import CareGroup, PatientProfile
from models.user import User
from schemas.patient_profiles import PatientProfileResponse, PatientProfileUpdate

router = APIRouter(prefix="/auth/patient-profiles", tags=["Patient Profiles"])


def _owned_profile_query(user_id: int, profile_id: UUID | None = None):
    query = (
        select(PatientProfile)
        .join(CareGroup, PatientProfile.care_group_id == CareGroup.id)
        .where(CareGroup.owner_user_id == user_id)
    )
    if profile_id is not None:
        query = query.where(PatientProfile.id == profile_id)
    return query


def _serialize(profile: PatientProfile) -> PatientProfileResponse:
    return PatientProfileResponse(
        id=profile.id,
        care_group_id=profile.care_group_id,
        relationship_type=profile.relationship_type,
        full_name=profile.full_name,
        date_of_birth=profile.date_of_birth,
        gender=profile.gender,
        blood_group=profile.blood_group,
        abha_number=profile.abha_number,
        abha_verified=profile.abha_verified,
        medical_conditions=profile.medical_conditions or [],
        allergies=profile.allergies or [],
        created_at=profile.created_at,
        updated_at=profile.updated_at,
    )


@router.get("/", response_model=list[PatientProfileResponse])
def list_patient_profiles(
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    profiles = db.scalars(
        _owned_profile_query(current_user.id).order_by(PatientProfile.created_at.asc())
    ).all()
    return [_serialize(profile) for profile in profiles]


@router.patch("/{patient_profile_id}", response_model=PatientProfileResponse)
def update_patient_profile(
    patient_profile_id: UUID,
    payload: PatientProfileUpdate,
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    profile = db.scalars(
        _owned_profile_query(current_user.id, patient_profile_id)
    ).first()
    if profile is None:
        raise HTTPException(status_code=404, detail="Patient profile not found.")

    changes = payload.model_dump(exclude_unset=True)
    if not changes:
        raise HTTPException(status_code=400, detail="No profile fields were provided.")

    if "abha_number" in changes and changes["abha_number"] != profile.abha_number:
        profile.abha_verified = False

    for field, value in changes.items():
        setattr(profile, field, value)

    try:
        db.commit()
        db.refresh(profile)
    except Exception:
        db.rollback()
        raise

    return _serialize(profile)
