from datetime import date, datetime
from enum import Enum
from uuid import UUID

from pydantic import (
    BaseModel,
    ConfigDict,
    EmailStr,
    Field,
    field_validator,
    model_validator,
)

from core.phone import normalize_phone_number


class CareType(str, Enum):
    MYSELF = "myself"
    MY_PARENTS = "my_parents"
    MYSELF_AND_FAMILY = "myself_and_family"


class FamilyRelationship(str, Enum):
    SELF = "self"
    FATHER = "father"
    MOTHER = "mother"
    SPOUSE = "spouse"
    CHILD = "child"
    OTHER_DEPENDENT = "other_dependent"


class Gender(str, Enum):
    MALE = "male"
    FEMALE = "female"
    OTHER = "other"
    PREFER_NOT_TO_SAY = "prefer_not_to_say"


class PatientProfileCreate(BaseModel):
    relationship: FamilyRelationship
    full_name: str = Field(min_length=2, max_length=150)
    date_of_birth: date | None = None
    gender: Gender | None = None
    blood_group: str | None = Field(default=None, max_length=5)
    medical_conditions: list[str] = Field(default_factory=list, max_length=30)
    allergies: list[str] = Field(default_factory=list, max_length=30)
    abha_number: str | None = Field(default=None, min_length=14, max_length=14)

    @field_validator("full_name")
    @classmethod
    def clean_full_name(cls, value: str) -> str:
        value = " ".join(value.split())
        if len(value) < 2:
            raise ValueError("Patient name must contain at least 2 characters.")
        return value

    @field_validator("blood_group")
    @classmethod
    def normalize_blood_group(cls, value: str | None) -> str | None:
        if value is None or not value.strip():
            return None
        normalized = value.strip().upper()
        allowed = {"A+", "A-", "B+", "B-", "AB+", "AB-", "O+", "O-"}
        if normalized not in allowed:
            raise ValueError("Enter a valid blood group.")
        return normalized

    @field_validator("abha_number")
    @classmethod
    def validate_abha_number(cls, value: str | None) -> str | None:
        if value is None or not value.strip():
            return None
        value = value.strip()
        if not value.isdigit() or len(value) != 14:
            raise ValueError("ABHA number must contain exactly 14 digits.")
        return value

    @field_validator("medical_conditions", "allergies")
    @classmethod
    def clean_name_lists(cls, values: list[str]) -> list[str]:
        cleaned = []
        seen = set()
        for item in values:
            item = " ".join(item.split())
            if not item:
                continue
            key = item.casefold()
            if key not in seen:
                seen.add(key)
                cleaned.append(item[:120])
        return cleaned


class RegisterRequest(BaseModel):
    full_name: str = Field(min_length=2, max_length=150)
    phone_number: str = Field(min_length=10, max_length=20)
    email: EmailStr
    password: str = Field(min_length=12, max_length=128)
    verification_id: str = Field(min_length=20, max_length=200)

    care_type: CareType
    patient_profiles: list[PatientProfileCreate] = Field(min_length=1, max_length=20)

    @field_validator("full_name")
    @classmethod
    def validate_full_name(cls, value: str) -> str:
        cleaned = " ".join(value.split())
        if len(cleaned) < 2:
            raise ValueError("Full name must contain at least 2 characters.")
        return cleaned

    @field_validator("phone_number")
    @classmethod
    def validate_phone_number(cls, value: str) -> str:
        return normalize_phone_number(value)

    @model_validator(mode="after")
    def validate_care_profiles(self):
        relationships = [profile.relationship for profile in self.patient_profiles]
        non_repeatable = [
            relationship for relationship in relationships
            if relationship != FamilyRelationship.OTHER_DEPENDENT
        ]
        if len(non_repeatable) != len(set(non_repeatable)):
            raise ValueError("Self, father, mother, and spouse can each be added only once.")

        has_self = FamilyRelationship.SELF in relationships
        has_parent = (
            FamilyRelationship.FATHER in relationships
            or FamilyRelationship.MOTHER in relationships
        )
        has_other_family = any(
            relationship != FamilyRelationship.SELF
            for relationship in relationships
        )

        if self.care_type == CareType.MYSELF and relationships != [FamilyRelationship.SELF]:
            raise ValueError("For 'myself', add only your own patient profile.")
        if self.care_type == CareType.MY_PARENTS and (has_self or not has_parent):
            raise ValueError("For 'my_parents', add at least one parent and no self profile.")
        if self.care_type == CareType.MYSELF_AND_FAMILY and (not has_self or not has_other_family):
            raise ValueError("For 'myself_and_family', add your own profile and at least one family member.")

        return self


class LoginRequest(BaseModel):
    identifier: str = Field(min_length=3, max_length=255)
    password: str = Field(min_length=1, max_length=128)

    @field_validator("identifier")
    @classmethod
    def normalize_identifier(cls, value: str) -> str:
        value = value.strip()
        if "@" in value:
            return value.lower()
        try:
            return normalize_phone_number(value)
        except ValueError:
            raise ValueError("Enter a valid email address or phone number.")


class RefreshRequest(BaseModel):
    refresh_token: str = Field(min_length=20, max_length=512)


class LogoutRequest(BaseModel):
    refresh_token: str = Field(min_length=20, max_length=512)


class UserResponse(BaseModel):
    id: int
    full_name: str
    email: EmailStr
    phone_number: str | None
    is_active: bool
    created_at: datetime

    model_config = ConfigDict(from_attributes=True)


class TokenResponse(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    expires_in: int


class AuthResponse(BaseModel):
    user: UserResponse
    tokens: TokenResponse


class OnboardingProfileResponse(BaseModel):
    id: UUID
    relationship: str
    full_name: str


class RegisterResponse(BaseModel):
    user: UserResponse
    care_group_id: UUID
    patient_profiles: list[OnboardingProfileResponse]
    onboarding_completed: bool
    tokens: TokenResponse


class MessageResponse(BaseModel):
    message: str
