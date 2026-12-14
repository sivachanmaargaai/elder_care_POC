from functools import lru_cache

from pydantic import Field, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    app_name: str = "Elder Care API"
    app_description: str = "API for Elder Care Management System"
    app_version: str = "1.0.0"
    app_env: str = "development"
    debug: bool = False

    database_url: str = Field(min_length=1)
    secret_key: str = Field(min_length=32)

    access_token_expire_minutes: int = Field(default=15, ge=1, le=60)
    refresh_token_idle_days: int = Field(default=7, ge=1, le=30)
    refresh_token_absolute_days: int = Field(default=30, ge=1, le=90)

    jwt_issuer: str = "elder-care-api"
    jwt_audience: str = "elder-care-mobile"


    # Redis
    redis_url: str = "redis://localhost:6379/0"

    # Confirmed laboratory report files (local storage adapter)
    lab_report_storage_dir: str = "./private_uploads"

    # Local development opt-in for running POC analysis on synthetic DB uploads
    allow_dynamic_synthetic_poc: bool = False

    # OTP
    otp_bypass_enabled: bool = False
    otp_expiry_minutes: int = Field(default=5, ge=1, le=60)
    otp_max_attempts: int = Field(default=5, ge=1, le=10)
    otp_resend_cooldown_seconds: int = Field(default=60, ge=30)
    otp_verification_ttl_seconds: int = Field(default=300, ge=60)


    @property
    def otp_expiry_seconds(self) -> int:
        return self.otp_expiry_minutes * 60

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        case_sensitive=False,
        extra="ignore",
    )

    @field_validator("refresh_token_absolute_days")
    @classmethod
    def absolute_expiry_must_cover_idle_expiry(cls, value, info):
        idle_days = info.data.get("refresh_token_idle_days", 7)
        if value < idle_days:
            raise ValueError(
                "REFRESH_TOKEN_ABSOLUTE_DAYS must be >= "
                "REFRESH_TOKEN_IDLE_DAYS"
            )
        return value


@lru_cache
def get_settings() -> Settings:
    return Settings()


settings = get_settings()
