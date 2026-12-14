from typing import Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field


class ParameterVerification(BaseModel):

    model_config = ConfigDict(extra="forbid")

    result_id: UUID

    standardization_approved: bool = False

    reference_range_verified: bool = False

    standardization_method: Literal[
        "manual_catalog_review",
        "ai_catalog_mapping_review",
        "unknown",
    ] = "unknown"

    result_origin: Literal[
        "reported_value",
        "reported_calculation",
        "unknown",
    ] = "unknown"


class LabVerificationRequest(BaseModel):

    model_config = ConfigDict(extra="forbid")

    expected_fingerprint: str = Field(
        min_length=64,
        max_length=64,
        pattern=r"^[a-f0-9]{64}$",
    )

    source_verified: bool = False

    date_verified: bool = False

    is_synthetic: bool

    verification_notes: str = Field(
        min_length=10,
        max_length=2000,
    )

    parameters: list[ParameterVerification] = Field(
        default_factory=list,
        max_length=500,
    )
