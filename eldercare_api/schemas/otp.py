from enum import Enum

from pydantic import BaseModel, Field, field_validator

from core.phone import normalize_phone_number


class OTPPurpose(str, Enum):
    REGISTRATION = "registration"
    LOGIN = "login"
    PASSWORD_RESET = "password_reset"


class SendOTPRequest(BaseModel):
    phone_number: str = Field(min_length=10, max_length=20)
    purpose: OTPPurpose

    @field_validator("phone_number")
    @classmethod
    def validate_phone_number(cls, value: str) -> str:
        return normalize_phone_number(value)


class SendOTPResponse(BaseModel):
    success: bool
    message: str
    expires_in: int
    retry_after: int | None = None
    # Returned only when OTP_BYPASS_ENABLED=true (development only).
    debug_otp: str | None = None


class VerifyOTPRequest(BaseModel):
    phone_number: str = Field(min_length=10, max_length=20)
    otp: str = Field(min_length=6, max_length=6, pattern=r"^\d{6}$")
    purpose: OTPPurpose

    @field_validator("phone_number")
    @classmethod
    def validate_phone_number(cls, value: str) -> str:
        return normalize_phone_number(value)


class VerifyOTPResponse(BaseModel):
    success: bool
    verified: bool
    message: str
    verification_id: str | None = None
