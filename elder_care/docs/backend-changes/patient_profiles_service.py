from sqlalchemy import select
from sqlalchemy.orm import Session

from models.care_group import CareGroup
from models.patient_profile import PatientProfile


def list_owned_profiles(db: Session, user_id: int) -> list[PatientProfile]:
    return list(db.scalars(
        select(PatientProfile)
        .join(CareGroup, PatientProfile.care_group_id == CareGroup.id)
        .where(CareGroup.owner_user_id == user_id)
        .order_by(PatientProfile.created_at, PatientProfile.id)
    ).all())
