from typing import Literal

from pydantic import BaseModel, ConfigDict, Field


class ParameterSummaryPoint(BaseModel):
    model_config = ConfigDict(extra="forbid")

    parameter: str = Field(min_length=1, max_length=150)
    display_name: str = Field(min_length=1, max_length=150)
    latest_report_date: str | None = None
    latest_value: str = Field(min_length=1, max_length=100)
    previous_value: str | None = Field(default=None, max_length=100)
    first_value: str | None = Field(default=None, max_length=100)
    change_summary: str = Field(min_length=1, max_length=400)
    overall_change_summary: str | None = Field(default=None, max_length=400)
    reference_range: str | None = Field(default=None, max_length=200)
    current_classification: str | None = Field(default=None, max_length=150)
    point: str = Field(
        min_length=1,
        max_length=1400,
        description=(
            "Natural, conversational plain-text explanation written for an "
            "ordinary person or caregiver, communicating meaningful numerical "
            "values, percentage changes, and the applicable reference limit."
        ),
    )
    ratio_context_note: str | None = Field(default=None, max_length=500)


class CombinedFindingsSummary(BaseModel):
    model_config = ConfigDict(extra="forbid")

    latest_report_findings: list[str] = Field(default_factory=list)
    earlier_resolved_findings: list[str] = Field(default_factory=list)
    persistent_findings: list[str] = Field(default_factory=list)


class HybridSummaryContent(BaseModel):
    """External structured summary payload preserving all existing API fields."""

    model_config = ConfigDict(extra="forbid")

    latest_report_date: str | None = None
    headline: str = Field(min_length=1, max_length=300)
    overall_overview: str = Field(min_length=1, max_length=2000)
    normal: list[ParameterSummaryPoint] = Field(default_factory=list)
    need_focus: list[ParameterSummaryPoint] = Field(default_factory=list)
    combined_findings: CombinedFindingsSummary
    data_gaps_and_limitations: list[str] = Field(default_factory=list)
    questions_for_doctor: list[str] = Field(default_factory=list)
    reference_sources: list[str] = Field(default_factory=list)
    disclaimer: str = Field(min_length=1, max_length=600)


class LLMNarrativeParameterItem(BaseModel):
    """Internal LLM-only narrative output for a single parameter."""

    model_config = ConfigDict(extra="forbid")

    parameter: str = Field(
        min_length=1,
        max_length=150,
        description=(
            "Exact snake_case parameter identifier copied verbatim from input "
            "`parameter` (for example `total_cholesterol`, `ldl_cholesterol`, "
            "`total_cholesterol_hdl_ratio`). Never use display_name."
        ),
    )
    point: str = Field(
        min_length=1,
        max_length=1400,
        description=(
            "Standalone, conversational everyday-English explanation tailored to "
            "`story_focus` (2-5 short sentences). Vary opening and sentence flow; "
            "briefly explain non-ratio tests in simple words and include the "
            "latest, previous, and first readings, reference limit, and exact "
            "recent and overall percentage changes/directions when available."
        ),
    )
    ratio_context_note: str | None = Field(
        default=None,
        max_length=500,
        description=(
            "Required only for dimensionless ratio parameters (state clearly that "
            "this ratio alone does not determine overall heart health or "
            "cardiovascular risk); set to null for non-ratio parameters."
        ),
    )


class LLMParameterBatch(BaseModel):
    model_config = ConfigDict(extra="forbid")
    items: list[LLMNarrativeParameterItem] = Field(min_length=1, max_length=3)


class LLMCombinedFindingExplanation(BaseModel):
    """Internal LLM-only explanation mapped to a grouped finding identifier."""

    model_config = ConfigDict(extra="forbid")

    finding_id: str = Field(
        min_length=1,
        max_length=100,
        description=(
            "Exact finding identifier copied verbatim from `combined_findings[i].finding_id` "
            "(for example `LIPID_COMBINED_001`)."
        ),
    )
    latest_explanation: str | None = Field(
        default=None,
        max_length=600,
        description=(
            "Natural plain-English explanation when latest_evaluation_status is "
            "'matched', naming latest_date with year and preserving exact severity "
            "distinctions (for example Above Desirable vs High); null otherwise."
        ),
    )
    historical_explanation: str | None = Field(
        default=None,
        max_length=800,
        description=(
            "Natural plain-English history when finding_category is 'persistent' "
            "or 'earlier_resolved', naming every exact historical_matched_dates "
            "entry (plus latest_date if persistent) with year and preserving exact "
            "severity differences such as Borderline High vs High; null otherwise."
        ),
    )


class LLMOverviewNarrativeOutput(BaseModel):
    """Internal LLM-only narrative output for overview, combined findings, and questions."""

    model_config = ConfigDict(extra="forbid")

    headline: str = Field(min_length=1, max_length=300)
    overall_overview: str = Field(
        min_length=1,
        max_length=2000,
        description=(
            "3-4 warm, clear everyday-English sentences stating the total number "
            "of reports reviewed, the exact date span from first to latest report, "
            "which parameters are within normal limits, and which still need "
            "attention. Never mention synthetic data, testing, software, or verification."
        ),
    )
    combined_finding_explanations: list[LLMCombinedFindingExplanation] = Field(
        default_factory=list
    )
    questions_for_doctor: list[str] = Field(default_factory=list)


class LLMNarrativeOutput(BaseModel):
    """Internal schema combining per-parameter and overview GPT-6 Luna narratives."""

    model_config = ConfigDict(extra="forbid")

    headline: str = Field(min_length=1, max_length=300)
    overall_overview: str = Field(min_length=1, max_length=2000)
    parameter_explanations: list[LLMNarrativeParameterItem] = Field(default_factory=list)
    combined_finding_explanations: list[LLMCombinedFindingExplanation] = Field(
        default_factory=list
    )
    questions_for_doctor: list[str] = Field(default_factory=list)


class HybridSummaryResponse(BaseModel):
    schema_version: Literal["1.0"] = "1.0"
    summary_status: Literal[
        "completed",
        "synthetic_test_only",
        "blocked",
        "not_configured",
    ]
    analysis_status: str
    analysis_mode: str | None = None
    is_synthetic: bool | None = None
    ready_for_synthetic_llm_test: bool = False
    ready_for_patient_facing_llm: bool = False
    model_used: str | None = None
    warnings: list[str] = Field(default_factory=list)
    limitations: list[str] = Field(default_factory=list)
    blocked_reason: str | None = None
    summary: HybridSummaryContent | None = None


class HybridSummaryWithAnalysis(HybridSummaryResponse):
    analysis: dict
