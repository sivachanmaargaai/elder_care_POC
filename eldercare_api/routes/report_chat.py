from typing import Annotated

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from core.dependencies import get_current_user
from database import get_db
from models.user import User
from schemas.report_chat import ReportChatRequest, ReportChatResponse
from services.report_chat import ask_report_assistant

router = APIRouter(prefix="/chat", tags=["Report Chat"])


@router.post("/report-assistant", response_model=ReportChatResponse)
async def report_assistant_chat(
    payload: ReportChatRequest,
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
):
    """Answer report-scoped questions grounded strictly in verified analytical JSON."""
    return await ask_report_assistant(
        db=db,
        current_user_id=current_user.id,
        payload=payload,
    )
