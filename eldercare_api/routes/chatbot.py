"""Authenticated patient-report chatbot API, separate from the summary API."""

import json
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, Query, Response, status
from fastapi.responses import StreamingResponse
from sqlalchemy.orm import Session

from core.dependencies import get_current_user
from database import get_db
from models.user import User
from schemas.chatbot import (
    ChatMessageRequest, ChatMessageResponse, ChatTurnResponse,
    ConversationCreate, ConversationResponse,
)
from services import chatbot


router = APIRouter(prefix="/chatbot", tags=["Chatbot"])
CurrentUser = Annotated[User, Depends(get_current_user)]
Db = Annotated[Session, Depends(get_db)]
PageLimit = Annotated[int, Query(ge=1, le=100)]
PageOffset = Annotated[int, Query(ge=0)]


@router.post("/conversations", response_model=ConversationResponse, status_code=status.HTTP_201_CREATED)
def create_conversation(request: ConversationCreate, current_user: CurrentUser, db: Db):
    return chatbot.create_conversation(db, current_user.id, request)


@router.get("/conversations", response_model=list[ConversationResponse])
def list_conversations(current_user: CurrentUser, db: Db, patient_profile_id: UUID | None = None,
                       limit: PageLimit = 50, offset: PageOffset = 0):
    return chatbot.list_conversations(db, current_user.id, patient_profile_id, limit, offset)


@router.get("/conversations/{conversation_id}/messages", response_model=list[ChatMessageResponse])
def list_messages(conversation_id: UUID, current_user: CurrentUser, db: Db,
                  limit: PageLimit = 50, offset: PageOffset = 0):
    return chatbot.list_messages(db, current_user.id, conversation_id, limit, offset)


@router.delete("/conversations/{conversation_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_conversation(conversation_id: UUID, current_user: CurrentUser, db: Db):
    chatbot.delete_conversation(db, current_user.id, conversation_id)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


def _sse(event: str, data: dict) -> str:
    return f"event: {event}\ndata: {json.dumps(data, ensure_ascii=False)}\n\n"


async def _validated_events(turn: ChatTurnResponse):
    # Model tokens remain buffered until factual and safety review has passed.
    content = turn.assistant_message.content
    for index in range(0, len(content), 120):
        yield _sse("delta", {"text": content[index:index + 120]})
    yield _sse("done", turn.model_dump(mode="json"))


@router.post("/message", response_model=ChatTurnResponse,
             responses={200: {"content": {"text/event-stream": {}}}})
async def send_message(request: ChatMessageRequest, current_user: CurrentUser, db: Db,
                       stream: bool = Query(False)):
    turn = await chatbot.send_message(db, current_user.id, request)
    if stream:
        return StreamingResponse(_validated_events(turn), media_type="text/event-stream",
                                 headers={"Cache-Control": "no-store", "X-Accel-Buffering": "no"})
    return turn
