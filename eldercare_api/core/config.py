from functools import lru_cache
import json
from urllib.parse import urlsplit

from pydantic import Field, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


def parse_cors_origins(raw: str | list[str] | None) -> list[str]:
    """Parse and validate explicit CORS origins (no wildcards)."""
    if raw is None:
        return []
    if isinstance(raw, list):
        candidates = raw
    else:
        text = raw.strip()
        if not text:
            return []
        if text.startswith("["):
            loaded = json.loads(text)
            if not isinstance(loaded, list) or not all(
                isinstance(item, str) for item in loaded
            ):
                raise ValueError("CORS_ORIGINS JSON must be a list of origin strings.")
            candidates = loaded
        else:
            candidates = text.split(",")

    origins: list[str] = []
    seen: set[str] = set()
    for entry in candidates:
        cleaned = entry.strip().rstrip("/")
        if not cleaned:
            continue
        if cleaned == "*" or "*" in cleaned:
            raise ValueError("Wildcard CORS origins are not allowed.")
        parsed = urlsplit(cleaned)
        if (
            parsed.scheme not in ("http", "https")
            or not parsed.netloc
            or parsed.path
            or parsed.query
            or parsed.fragment
        ):
            raise ValueError(
                f"Invalid CORS origin {entry!r}; use scheme://host[:port] with no path."
            )
        origin = f"{parsed.scheme}://{parsed.netloc}"
        if origin not in seen:
            seen.add(origin)
            origins.append(origin)
    return origins


class Settings(BaseSettings):
    app_name: str = "Elder Care API"
    app_description: str = "API for Elder Care Management System"
    app_version: str = "1.0.0"
    app_env: str = "development"
    debug: bool = False
    cors_origins: str = ""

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

    # Independent patient-report chatbot configuration
    openai_chatbot_model: str = Field(default="gpt-6-luna", min_length=1)
    chatbot_timeout_seconds: int = Field(default=90, ge=10, le=180)

    # OTP
    otp_bypass_enabled: bool = False
    otp_expiry_minutes: int = Field(default=5, ge=1, le=60)
    otp_max_attempts: int = Field(default=5, ge=1, le=10)
    otp_resend_cooldown_seconds: int = Field(default=60, ge=30)
    otp_verification_ttl_seconds: int = Field(default=300, ge=60)


    @property
    def otp_expiry_seconds(self) -> int:
        return self.otp_expiry_minutes * 60

    @property
    def parsed_cors_origins(self) -> list[str]:
        return parse_cors_origins(self.cors_origins)

    @field_validator("cors_origins")
    @classmethod
    def validate_cors_origins(cls, value: str) -> str:
        parse_cors_origins(value)
        return value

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
