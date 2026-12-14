from typing import Annotated, Any
from datetime import date
from uuid import UUID

from fastapi import APIRouter, Body, Depends, Query
from sqlalchemy.orm import Session

from core.dependencies import get_current_user
from database import get_db
from models.user import User
from schemas.hybrid_summary import HybridSummaryResponse, HybridSummaryWithAnalysis
from schemas.patient_report_history import CombinedPatientReportHistoryResponse
from services.hybrid_analysis import (
    analyze_consolidated_payload,
    run_patient_hybrid_analysis,
)
from services.hybrid_input import build_hybrid_input
from services.hybrid_summary import (
    summarize_consolidated_payload,
    summarize_llm_context,
    summarize_patient_history,
)
from services.patient_report_history import get_patient_report_history


router = APIRouter(
    prefix="/patient-report-history",
    tags=["Patient Report History"],
)


@router.get(
    "",
    response_model=CombinedPatientReportHistoryResponse,
    summary="Get combined laboratory report history",
)
def get_patient_reports_by_date_range(
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
    patient_profile_id: UUID = Query(
        ..., description="Patient profile UUID"
    ),
    start_date: date | None = Query(
        None, description="Optional start date (YYYY-MM-DD)"
    ),
    end_date: date | None = Query(
        None, description="Optional end date (YYYY-MM-DD)"
    ),
):
    return get_patient_report_history(
        db=db,
        current_user_id=current_user.id,
        patient_profile_id=patient_profile_id,
        start_date=start_date,
        end_date=end_date,
    )


@router.get("/hybrid-input", summary="Get compact lipid POC input (not clinical analysis)")
def get_hybrid_input(
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
    patient_profile_id: UUID = Query(...),
    start_date: date | None = Query(None),
    end_date: date | None = Query(None),
):
    history = get_patient_report_history(
        db=db, current_user_id=current_user.id,
        patient_profile_id=patient_profile_id,
        start_date=start_date, end_date=end_date,
        include_hybrid_fields=True,
    )
    return build_hybrid_input(history)


@router.get(
    "/hybrid-analysis",
    summary="Run hybrid analytical engine on patient report history",
)
def get_hybrid_analysis(
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
    patient_profile_id: UUID = Query(..., description="Patient profile UUID"),
    start_date: date | None = Query(None, description="Optional start date (YYYY-MM-DD)"),
    end_date: date | None = Query(None, description="Optional end date (YYYY-MM-DD)"),
    analysis_type: str | None = Query(
        None, description="Optional analysis catalog override (defaults to lipid_profile)"
    ),
    poc: bool = Query(
        False, description="Enable synthetic POC mode for locally approved fixtures only"
    ),
):
    return run_patient_hybrid_analysis(
        db=db,
        current_user_id=current_user.id,
        patient_profile_id=patient_profile_id,
        start_date=start_date,
        end_date=end_date,
        analysis_type=analysis_type,
        poc=poc,
    )


@router.post(
    "/hybrid-analysis",
    summary="Run hybrid analytical engine on a consolidated AWS JSON payload",
)
def post_hybrid_analysis(
    current_user: Annotated[User, Depends(get_current_user)],
    payload: dict[str, Any] = Body(..., description="Consolidated AWS input JSON"),
    analysis_type: str | None = Query(
        None, description="Optional analysis catalog override (defaults to payload/settings)"
    ),
    poc: bool = Query(
        False, description="Enable synthetic POC mode for locally approved fixtures only"
    ),
):
    return analyze_consolidated_payload(
        payload,
        analysis_type=analysis_type,
        poc=poc,
    )


@router.get(
    "/hybrid-summary",
    response_model=HybridSummaryWithAnalysis | HybridSummaryResponse,
    summary="Generate an LLM summary from verified hybrid analysis of patient history",
)
async def get_hybrid_summary(
    current_user: Annotated[User, Depends(get_current_user)],
    db: Annotated[Session, Depends(get_db)],
    patient_profile_id: UUID = Query(..., description="Patient profile UUID"),
    include_analysis: bool = Query(False),
    start_date: date | None = Query(None, description="Optional start date (YYYY-MM-DD)"),
    end_date: date | None = Query(None, description="Optional end date (YYYY-MM-DD)"),
    analysis_type: str | None = Query(
        None, description="Optional analysis catalog override (defaults to lipid_profile)"
    ),
    poc: bool = Query(
        False, description="Enable synthetic POC mode for locally approved fixtures only"
    ),
):
    return await summarize_patient_history(
        db=db,
        include_analysis=include_analysis,
        current_user_id=current_user.id,
        patient_profile_id=patient_profile_id,
        start_date=start_date,
        end_date=end_date,
        analysis_type=analysis_type,
        poc=poc,
    )


@router.post(
    "/hybrid-summary",
    response_model=HybridSummaryResponse,
    summary="Generate an LLM summary from verified hybrid analysis of a consolidated JSON payload",
)
async def post_hybrid_summary(
    current_user: Annotated[User, Depends(get_current_user)],
    payload: dict[str, Any] = Body(..., description="Consolidated AWS input JSON"),
    analysis_type: str | None = Query(
        None, description="Optional analysis catalog override (defaults to payload/settings)"
    ),
    poc: bool = Query(
        False, description="Enable synthetic POC mode for locally approved fixtures only"
    ),
):
    return await summarize_consolidated_payload(
        payload,
        analysis_type=analysis_type,
        poc=poc,
    )


@router.post(
    "/hybrid-summary/from-context",
    response_model=HybridSummaryResponse,
    summary="Generate an LLM summary directly from a gated llm_context JSON object",
)
async def post_hybrid_summary_from_context(
    current_user: Annotated[User, Depends(get_current_user)],
    llm_context: dict[str, Any] = Body(..., description="Extracted llm_context JSON"),
):
    return await summarize_llm_context(llm_context)
