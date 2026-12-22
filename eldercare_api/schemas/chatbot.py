"""Public API contracts and structured model outputs for the chatbot."""

from datetime import datetime
from typing import Annotated, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, JsonValue, StringConstraints

AnswerKind = Literal["report_answer", "unavailable", "clarification", "out_of_scope", "urgent"]
Question = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=4000)]


class ConversationCreate(BaseModel):
    model_config = ConfigDict(extra="forbid")
    patient_profile_id: UUID
    title: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=150)] = "Report chat"
    poc: bool = False


class ConversationResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: UUID
    patient_profile_id: UUID
    title: str
    poc: bool
    turn_count: int
    created_at: datetime
    updated_at: datetime


class ChatMessageRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    patient_profile_id: UUID
    conversation_id: UUID
    message: Question


class ChatEvidence(BaseModel):
    path: str
    value: JsonValue


class ChatMessageResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: UUID
    conversation_id: UUID
    sequence: int
    role: Literal["user", "assistant"]
    content: str
    evidence: list[ChatEvidence]
    answer_kind: AnswerKind | None
    created_at: datetime


class ChatTurnResponse(BaseModel):
    conversation_id: UUID
    model: str
    synthetic_test_only: bool
    user_message: ChatMessageResponse
    assistant_message: ChatMessageResponse


class ChatbotDraft(BaseModel):
    """Strict structured response from the answer model."""
    model_config = ConfigDict(extra="forbid")
    answer: str
    answer_kind: AnswerKind
    evidence_paths: list[str]


class ChatbotReview(BaseModel):
    model_config = ConfigDict(extra="forbid")
    approved: bool
    issues: list[str]
