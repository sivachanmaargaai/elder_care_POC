from typing import Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, field_validator


class ChatHistoryMessage(BaseModel):
    model_config = ConfigDict(extra="forbid")

    role: Literal["user", "assistant"]
    content: str = Field(min_length=1, max_length=2000)

    @field_validator("content")
    @classmethod
    def content_must_not_be_blank(cls, value: str) -> str:
        cleaned = value.strip()
        if not cleaned:
            raise ValueError("Message content cannot be blank.")
        return cleaned


class ReportChatRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    patient_profile_id: UUID
    message: str = Field(min_length=1, max_length=500)
    history: list[ChatHistoryMessage] = Field(default_factory=list)
    poc: bool = False

    @field_validator("message")
    @classmethod
    def message_must_not_be_blank(cls, value: str) -> str:
        cleaned = value.strip()
        if not cleaned:
            raise ValueError("Message cannot be blank.")
        return cleaned

    @field_validator("history")
    @classmethod
    def cap_history_to_last_six(
        cls, value: list[ChatHistoryMessage]
    ) -> list[ChatHistoryMessage]:
        return value[-6:]


class ReportChatResponse(BaseModel):
    model_config = ConfigDict(extra="forbid")

    reply: str = Field(min_length=1)
    suggested_questions: list[str] = Field(default_factory=list, max_length=4)
    is_out_of_scope: bool


class LLMReportChatOutput(BaseModel):
    """Structured output returned by GPT-6 Luna for report-scoped chat."""

    model_config = ConfigDict(extra="forbid")

    is_out_of_scope: bool
    reply: str = Field(min_length=1, max_length=2500)
