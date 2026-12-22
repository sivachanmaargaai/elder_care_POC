"""Owner-scoped chatbot conversations, model generation and checked persistence."""

import asyncio
import logging
import os
from datetime import datetime, timezone
from uuid import UUID

from fastapi import HTTPException
from openai import APIError, AsyncOpenAI
from pydantic import ValidationError
from sqlalchemy import select
from sqlalchemy.orm import Session
from starlette.concurrency import run_in_threadpool

from core.config import settings
from models import CareGroup, PatientProfile
from models.chatbot import ChatConversation, ChatMessage
from schemas.chatbot import (
    ChatbotDraft, ChatbotReview, ChatMessageRequest, ChatMessageResponse,
    ChatTurnResponse, ConversationCreate, ConversationResponse,
)
from services.chatbot_context import (
    MAX_HISTORY_MESSAGES, bounded_history, json_text, load_chatbot_context,
)
from services.chatbot_prompt import CHATBOT_REVIEW_PROMPT, CHATBOT_SYSTEM_PROMPT
from services.chatbot_validation import validate_draft
from services.model_request import parse_with_retry


logger = logging.getLogger("uvicorn.error")


def _owned_conversations(user_id: int):
    return (
        select(ChatConversation)
        .join(PatientProfile, ChatConversation.patient_profile_id == PatientProfile.id)
        .join(CareGroup, PatientProfile.care_group_id == CareGroup.id)
        .where(ChatConversation.user_id == user_id, CareGroup.owner_user_id == user_id)
    )


def _get_conversation(db: Session, user_id: int, conversation_id: UUID, *, lock=False):
    query = _owned_conversations(user_id).where(ChatConversation.id == conversation_id)
    if lock:
        query = query.with_for_update(of=ChatConversation).execution_options(populate_existing=True)
    conversation = db.scalar(query)
    if conversation is None:
        raise HTTPException(404, "Chat conversation not found.")
    return conversation


def create_conversation(db: Session, user_id: int, request: ConversationCreate):
    patient = db.scalar(
        select(PatientProfile.id)
        .join(CareGroup, PatientProfile.care_group_id == CareGroup.id)
        .where(PatientProfile.id == request.patient_profile_id, CareGroup.owner_user_id == user_id)
    )
    if patient is None:
        raise HTTPException(404, "Patient profile not found.")
    conversation = ChatConversation(user_id=user_id, **request.model_dump())
    db.add(conversation)
    db.commit()
    db.refresh(conversation)
    return ConversationResponse.model_validate(conversation)


def list_conversations(db: Session, user_id: int, patient_profile_id, limit: int, offset: int):
    query = _owned_conversations(user_id)
    if patient_profile_id is not None:
        query = query.where(ChatConversation.patient_profile_id == patient_profile_id)
    conversations = db.scalars(
        query.order_by(ChatConversation.updated_at.desc(), ChatConversation.id)
        .offset(offset).limit(limit)
    ).all()
    return [ConversationResponse.model_validate(item) for item in conversations]


def list_messages(db: Session, user_id: int, conversation_id: UUID, limit: int, offset: int):
    _get_conversation(db, user_id, conversation_id)
    messages = db.scalars(
        select(ChatMessage).where(ChatMessage.conversation_id == conversation_id)
        .order_by(ChatMessage.sequence).offset(offset).limit(limit)
    ).all()
    return [ChatMessageResponse.model_validate(item) for item in messages]


def delete_conversation(db: Session, user_id: int, conversation_id: UUID):
    conversation = _get_conversation(db, user_id, conversation_id, lock=True)
    db.delete(conversation)
    db.commit()


def _prepare_turn(db: Session, user_id: int, request: ChatMessageRequest):
    try:
        conversation = _get_conversation(db, user_id, request.conversation_id)
        if conversation.patient_profile_id != request.patient_profile_id:
            raise HTTPException(404, "Chat conversation not found for this patient.")
        poc = conversation.poc
        turn_count = conversation.turn_count
        messages = db.scalars(
            select(ChatMessage).where(ChatMessage.conversation_id == conversation.id)
            .order_by(ChatMessage.sequence.desc()).limit(MAX_HISTORY_MESSAGES)
        ).all()
        history = bounded_history(reversed(messages))
        context = load_chatbot_context(
            db, user_id=user_id, patient_profile_id=request.patient_profile_id, poc=poc,
        )
        return poc, turn_count, history, context
    finally:
        # Release the read transaction and connection before waiting on the model.
        db.rollback()


def _client() -> AsyncOpenAI:
    api_key = os.getenv("OPENAI_API_KEY")
    if not api_key:
        raise HTTPException(503, "Chatbot model credentials are not configured.")
    return AsyncOpenAI(api_key=api_key, timeout=settings.chatbot_timeout_seconds, max_retries=0)


async def _parse(client, *, prompt, payload, response_type, max_output_tokens):
    result = await parse_with_retry(
        client,
        budget=settings.chatbot_timeout_seconds,
        first_timeout=min(45, settings.chatbot_timeout_seconds),
        model=settings.openai_chatbot_model,
        store=False,
        reasoning={"effort": "low"},
        max_output_tokens=max_output_tokens,
        input=[{"role": "developer", "content": prompt},
               {"role": "user", "content": json_text(payload)}],
        text_format=response_type,
    )
    parsed = getattr(result, "output_parsed", None)
    if not isinstance(parsed, response_type):
        raise HTTPException(502, "The chatbot returned an incomplete or unavailable response.")
    return parsed


async def generate_validated_answer(context: dict, history: list[dict], question: str):
    payload = {"analytical_report": context, "conversation_history": history, "question": question}
    try:
        async with asyncio.timeout(settings.chatbot_timeout_seconds):
            async with _client() as client:
                for _ in range(2):
                    draft = await _parse(
                        client, prompt=CHATBOT_SYSTEM_PROMPT, payload=payload,
                        response_type=ChatbotDraft, max_output_tokens=3500,
                    )
                    evidence, issues = validate_draft(draft, context)
                    if not issues:
                        review = await _parse(
                            client, prompt=CHATBOT_REVIEW_PROMPT,
                            payload={**payload, "candidate": draft.model_dump(mode="json"),
                                     "evidence": [item.model_dump(mode="json") for item in evidence]},
                            response_type=ChatbotReview, max_output_tokens=1500,
                        )
                        if review.approved and not review.issues:
                            return draft, evidence
                        issues = review.issues or ["Answer did not pass factual and safety review."]
                    payload = {**payload, "previous_candidate": draft.model_dump(mode="json"),
                               "repair_feedback": [issue[:500] for issue in issues[:20]]}
    except TimeoutError as exc:
        raise HTTPException(504, "The chatbot timed out. Please try again.") from exc
    except (APIError, ValidationError) as exc:
        logger.warning("CHATBOT_MODEL_FAILURE type=%s", type(exc).__name__)
        raise HTTPException(502, "The chatbot model is temporarily unavailable.") from exc
    raise HTTPException(502, "The chatbot could not produce a verified answer. Please rephrase your question.")


def _save_turn(db, user_id, request, turn_count, poc, draft, evidence):
    try:
        conversation = _get_conversation(db, user_id, request.conversation_id, lock=True)
        if conversation.patient_profile_id != request.patient_profile_id or conversation.poc != poc:
            raise HTTPException(404, "Chat conversation not found for this patient.")
        if conversation.turn_count != turn_count:
            raise HTTPException(409, "The conversation changed. Please retry your message.")
        user_message = ChatMessage(
            conversation_id=conversation.id, sequence=turn_count * 2 + 1,
            role="user", content=request.message, evidence=[],
        )
        assistant_message = ChatMessage(
            conversation_id=conversation.id, sequence=turn_count * 2 + 2,
            role="assistant", content=draft.answer.strip(),
            evidence=[item.model_dump(mode="json") for item in evidence], answer_kind=draft.answer_kind,
        )
        conversation.turn_count += 1
        conversation.updated_at = datetime.now(timezone.utc)
        db.add_all([user_message, assistant_message])
        db.flush()
        response = ChatTurnResponse(
            conversation_id=conversation.id, model=settings.openai_chatbot_model,
            synthetic_test_only=poc,
            user_message=ChatMessageResponse.model_validate(user_message),
            assistant_message=ChatMessageResponse.model_validate(assistant_message),
        )
        db.commit()
        return response
    except Exception:
        db.rollback()
        raise


async def send_message(db: Session, user_id: int, request: ChatMessageRequest) -> ChatTurnResponse:
    poc, turn_count, history, context = await run_in_threadpool(_prepare_turn, db, user_id, request)
    draft, evidence = await generate_validated_answer(context, history, request.message)
    return await run_in_threadpool(_save_turn, db, user_id, request, turn_count, poc, draft, evidence)
