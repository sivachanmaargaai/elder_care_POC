"""LLM summarization service consuming compact, de-identified llm_context."""

import asyncio
import hashlib
import json
import logging
import os
import re
import time
from collections import OrderedDict
from datetime import date
from pathlib import Path
from typing import Any
from uuid import UUID

from dotenv import load_dotenv
from fastapi import HTTPException
from openai import APITimeoutError, AsyncOpenAI
from pydantic import ValidationError
from sqlalchemy.orm import Session
from starlette.concurrency import run_in_threadpool

from engine.hybrid_analysis import data_loader
from engine.hybrid_analysis.data_loader import load_yaml
from schemas.hybrid_summary import (
    CombinedFindingsSummary,
    HybridSummaryContent,
    HybridSummaryResponse,
    HybridSummaryWithAnalysis,
    LLMCombinedFindingExplanation,
    LLMNarrativeOutput,
    LLMNarrativeParameterItem,
    LLMOverviewNarrativeOutput,
    LLMParameterBatch,
    ParameterSummaryPoint,
)
from services.hybrid_analysis import (
    analyze_consolidated_payload,
    run_patient_hybrid_analysis,
)
from services.model_request import parse_with_retry

load_dotenv()

logger = logging.getLogger("uvicorn.error")

OPENAI_SUMMARY_TIMEOUT = 120
MAX_SUMMARY_ATTEMPTS = 3
MAX_SUMMARY_CONCURRENCY = 4
SUMMARY_BATCH_SIZE = 3
SUMMARY_MODEL = os.getenv(
    "OPENAI_SUMMARY_MODEL",
    os.getenv(
        "OPENAI_LAB_REPORT_MODEL",
        os.getenv("OPENAI_BLOOD_REPORT_MODEL", "gpt-6"),
    ),
)

# Optional single-variable request tuning parameters (None omits from API call).
SUMMARY_VERBOSITY: str | None = None
SUMMARY_REASONING_EFFORT: str | None = None
SUMMARY_TEMPERATURE: float | None = None

PLAIN_LANGUAGE_GLOSSARY: dict[str, str] = {
    "total_cholesterol": "The total amount of cholesterol in the blood.",
    "ldl_cholesterol": "Commonly known as bad cholesterol.",
    "hdl_cholesterol": "Commonly known as good cholesterol.",
    "triglycerides": "A type of fat found in the blood.",
    "non_hdl_cholesterol": (
        "All cholesterol other than HDL (total minus protective HDL)."
    ),
    "total_cholesterol_hdl_ratio": (
        "A dimensionless comparison between overall cholesterol and protective HDL."
    ),
    "ldl_hdl_ratio": (
        "A dimensionless comparison between LDL and protective HDL."
    ),
}

RATIO_PARAMETERS = {"total_cholesterol_hdl_ratio", "ldl_hdl_ratio"}

HIGHER_IS_BETTER: dict[str, bool] = {
    "hdl_cholesterol": True,
    "total_cholesterol": False,
    "ldl_cholesterol": False,
    "triglycerides": False,
    "non_hdl_cholesterol": False,
    "total_cholesterol_hdl_ratio": False,
    "ldl_hdl_ratio": False,
}

STORY_FOCUS_MEANINGS: dict[str, str] = {
    "moved_into_range": (
        "First reading was outside the reference range, and the latest reading has moved within it."
    ),
    "improved_still_outside_range": (
        "Moving in the right direction over time, though the latest reading is still outside the reference range."
    ),
    "worsened_outside_range": (
        "Shifted outside the reference range or worsened while already outside it."
    ),
    "worsened_toward_outside": (
        "Still within the reference range for now, though readings moved toward the outer limit."
    ),
    "protective_rise": (
        "Higher values are protective here (such as good HDL cholesterol), and the level has risen."
    ),
    "stable_within_range": (
        "Steadily within the reference range with minimal net shift."
    ),
    "stable_outside_range": (
        "Remained largely unchanged outside the reference range."
    ),
    "ratio_summary": (
        "Unitless comparison ratio; explain briefly in everyday words with no mg/dL."
    ),
    "insufficient_history": (
        "Single reading or missing previous comparison; describe only the available result without inventing a trend."
    ),
    "neutral": (
        "Summarize the available readings, reference limit, and changes clearly from the supplied facts."
    ),
}

# Invented illustrative style examples using non-dataset numbers/dates ONLY.
PROMPT_STYLE_EXAMPLES: tuple[tuple[str, str], ...] = (
    (
        "moved_into_range",
        "Good news for triglycerides, a common blood fat: finishing at 142 mg/dL beats the 160 mg/dL boundary. That is an 18.86% drop from 175 mg/dL last time and a 49.29% reduction from 280 mg/dL in May, even though values bounced between tests. Clearing that cutoff flips earlier highs into a steady normal mark.",
    ),
    (
        "improved_still_outside_range",
        "Non-HDL cholesterol groups every particle outside HDL, and sitting at 148 mg/dL means it has not quite cleared 138 mg/dL. Dropping 16.85% from 178 mg/dL and 39.34% below the 244 mg/dL check in April shows clear momentum. It just has ten points left to cross that ceiling.",
    ),
    (
        "protective_rise",
        "Because HDL sweeps extra cholesterol out of circulation, climbing chronologically from 31 mg/dL in March to 47 mg/dL in July and 61 mg/dL most recently - up 96.77% overall and 29.79% since July - is encouraging. Despite minor earlier dips, this protective marker stands solidly past 45 mg/dL.",
    ),
)

PROMPT_STYLE_EXAMPLE_SENTENCES: tuple[str, ...] = tuple(
    sentence.strip()
    for _, example in PROMPT_STYLE_EXAMPLES
    for sentence in re.split(r"(?<=[.!?])\s+", example.strip())
    if sentence.strip()
)

BASE_SUMMARY_INSTRUCTIONS = """
Explain each supplied test independently in 2-5 short, varied, plain English sentences for an older reader. Copy each parameter ID exactly once. Use only its own facts. No Markdown, diagnoses, disease predictions, treatment advice or personal targets.
Explain non-ratio tests simply. Follow story_focus and higher_is_better. Include each available first, previous and latest value, numeric reference limits, and exact recent and overall percentages with correct directions. Never invent missing history. Omit calendar dates in points. Only mention fluctuations for Fluctuating trends and never call them steady. Preserve severity exactly, especially Borderline High and Above Desirable.
Use distinct openings and sentence patterns. Avoid repeated phrases, jargon and software language. For ratios omit units and say in ratio_context_note that this ratio alone cannot determine heart health or cardiovascular risk. Otherwise return a null note.
""".strip()

OVERVIEW_SUMMARY_INSTRUCTIONS = """
You write the overall summary, combined findings, and practical doctor questions for an elderly parent or caregiver in clear, calm everyday English. Use plain text only (never **bold**, *italics*, #, or code fences).

- `headline`: One concise plain-English takeaway sentence.
- `overall_overview`: Write 3-4 clear sentences mentioning the total number of reports analyzed, the exact date span from first to latest report, which named parameters are now within normal limits, and which still need attention. Never include disclaimers, software-testing notes, or words like "synthetic", "software", "test data", or "verified". Do not call "Above Desirable" or "Borderline High" results "high".
- `combined_finding_explanations`: Copy each `finding_id` verbatim. Explain co-occurring findings naturally without jargon or implying any condition is cured:
  * If `latest_evaluation_status` is "matched", write `latest_explanation` including `latest_date` (with year).
  * If `finding_category` is "persistent" or "earlier_resolved", write `historical_explanation` naming EVERY date from `historical_matched_dates` (plus `latest_date` for persistent findings) with calendar year.
  * Preserve exact severity differences in `classifications` (for example, explicitly distinguish Borderline High or Above Desirable from High rather than calling every observation high).
- `questions_for_doctor`: 2-4 concise, practical questions tailored to what still needs attention (never recommend medicines or treatment).

Return `LLMOverviewNarrativeOutput`.
""".strip()

_PERCENT_RE = re.compile(r"([+-]?\d+(?:\.\d+)?)\s*(?:%|percent\b)", flags=re.IGNORECASE)
_NUM_TOKEN_RE = re.compile(r"(?<![A-Za-z0-9_.])([+-]?\d+(?:\.\d+)?)(?!\.\d)(?![A-Za-z0-9_])")
_CURRENT_HIGH_RE = re.compile(
    r"\b(?:remains?|is|are|stays?)\s+(?:still\s+|currently\s+|now\s+|too\s+|very\s+|somewhat\s+)?(?<!borderline\s)high\b",
    flags=re.IGNORECASE,
)
_BARE_HIGH_RE = re.compile(r"(?<!borderline\s)\bhigh\b", flags=re.IGNORECASE)
_NEGATED_HIGH_PREFIX_RE = re.compile(
    r"(?:borderline|not(?:\s+classified\s+as)?|rather\s+than|instead\s+of|no\s+longer|below)\s+$",
    flags=re.IGNORECASE,
)


def _has_affirmative_bare_high(text: str) -> bool:
    for m in _BARE_HIGH_RE.finditer(text or ""):
        prefix = (text or "")[max(0, m.start() - 28) : m.start()]
        if _NEGATED_HIGH_PREFIX_RE.search(prefix):
            continue
        return True
    return False
_OVERVIEW_BOILERPLATE_TERMS = ("synthetic", "software", "test data", "verified")
_MONTH_MAP: dict[str, int] = {
    "jan": 1,
    "january": 1,
    "feb": 2,
    "february": 2,
    "mar": 3,
    "march": 3,
    "apr": 4,
    "april": 4,
    "may": 5,
    "jun": 6,
    "june": 6,
    "jul": 7,
    "july": 7,
    "aug": 8,
    "august": 8,
    "sep": 9,
    "sept": 9,
    "september": 9,
    "oct": 10,
    "october": 10,
    "nov": 11,
    "november": 11,
    "dec": 12,
    "december": 12,
}
_MONTH_PATTERN = (
    r"(?:January|Jan|February|Feb|March|Mar|April|Apr|May|June|Jun|July|Jul|"
    r"August|Aug|September|Sept|Sep|October|Oct|November|Nov|December|Dec)"
)
_DATE_MENTION_RE = re.compile(
    rf"(?P<iso>\b\d{{4}}-\d{{2}}-\d{{2}}\b)"
    rf"|(?P<mdy>\b(?P<m1>{_MONTH_PATTERN})\.?\s+(?P<d1>0?[1-9]|[12]\d|3[01])(?:st|nd|rd|th)?(?:\s*,?\s*(?P<y1>(?:19|20)\d{{2}}))?\b)"
    rf"|(?P<dmy>\b(?P<d2>0?[1-9]|[12]\d|3[01])(?:st|nd|rd|th)?\s+(?:of\s+)?(?P<m2>{_MONTH_PATTERN})\.?(?:\s*,?\s*(?P<y2>(?:19|20)\d{{2}}))?\b)"
)
_YEAR_RE = re.compile(r"\b(?:19|20)\d{2}\b")
_NUMBER_WORDS: dict[int, tuple[str, ...]] = {
    1: ("one", "single"),
    2: ("two",),
    3: ("three",),
    4: ("four",),
    5: ("five",),
    6: ("six",),
    7: ("seven",),
    8: ("eight",),
    9: ("nine",),
    10: ("ten",),
    11: ("eleven",),
    12: ("twelve",),
    13: ("thirteen",),
    14: ("fourteen",),
    15: ("fifteen",),
    16: ("sixteen",),
    17: ("seventeen",),
    18: ("eighteen",),
    19: ("nineteen",),
    20: ("twenty",),
}
_PARAM_ALIASES: dict[str, tuple[str, ...]] = {
    "total_cholesterol": ("total cholesterol",),
    "ldl_cholesterol": ("ldl cholesterol", "ldl", "bad cholesterol"),
    "hdl_cholesterol": ("hdl cholesterol", "hdl", "good cholesterol"),
    "triglycerides": ("triglycerides", "triglyceride"),
    "non_hdl_cholesterol": ("non-hdl cholesterol", "non hdl cholesterol", "non-hdl", "non hdl"),
    "total_cholesterol_hdl_ratio": (
        "total-cholesterol-to-hdl ratio",
        "total cholesterol to hdl ratio",
        "total cholesterol-to-hdl ratio",
        "total cholesterol/hdl ratio",
        "tc/hdl ratio",
        "tc hdl ratio",
    ),
    "ldl_hdl_ratio": (
        "ldl-to-hdl ratio",
        "ldl to hdl ratio",
        "ldl/hdl ratio",
        "ldl hdl ratio",
    ),
}
_NEGATIVE_CHANGE_CUES = (
    "decrease",
    "decreased",
    "decreasing",
    "drop",
    "dropped",
    "fall",
    "fell",
    "fallen",
    "lower",
    "lowered",
    "reduce",
    "reduced",
    "reduction",
    "down",
    "decline",
    "declined",
    "dip",
    "dipped",
    "ease",
    "eased",
    "slip",
    "slipped",
    "shrink",
    "shrank",
    "shrunk",
    "cut",
)
_POSITIVE_CHANGE_CUES = (
    "increase",
    "increased",
    "increasing",
    "rise",
    "rose",
    "risen",
    "higher",
    "gain",
    "gained",
    "up",
    "climb",
    "climbed",
    "lift",
    "lifted",
    "boost",
    "boosted",
    "grow",
    "grew",
    "grown",
)
_STABLE_CUES = ("no change", "unchanged", "stable", "remained the same", "steady")
_ROBOTIC_PHRASES = (
    "supplied desirable limit",
    "configured preferred range",
    "configured preferred category",
    "configured desirable category",
    "rule matched",
    "not matched",
    "combined rule",
    "rule_id",
    "the overall direction was",
    "demonstrated a fluctuating pattern",
    "supplied analytical interpretation",
)
_UNSUPPORTED_MEDICAL_CLAIMS = (
    "you have heart disease",
    "diagnosed with",
    "has been cured",
    "condition is cured",
    "free from cardiovascular disease",
    "completely healthy",
    "prescribe",
    "recommended dosage",
    "take statin",
)


def _format_num(value: Any, *, is_ratio: bool = False) -> str | None:
    if value is None or isinstance(value, bool):
        return None
    num = float(value)
    if num.is_integer():
        return f"{int(num)}.0" if is_ratio else str(int(num))
    text = f"{num:.2f}".rstrip("0").rstrip(".")
    return text


def _format_measurement(value: Any, unit: str | None, *, is_ratio: bool = False) -> str | None:
    formatted = _format_num(value, is_ratio=is_ratio)
    if formatted is None:
        return None
    if is_ratio or not unit or unit.casefold() == "ratio":
        return formatted
    return f"{formatted} {unit}"


def _latest_summary_reading(entry: dict[str, Any]) -> Any:
    latest = entry.get("latest_reading")
    # An unambiguous result on the latest report can exist even when earlier
    # results cannot be put in chronological order.
    return latest if latest is not None else entry.get("current_reading")


def _format_signed_measurement(value: Any, unit: str | None, *, is_ratio: bool = False) -> str | None:
    if value is None or isinstance(value, bool):
        return None
    num = float(value)
    abs_text = _format_num(abs(num), is_ratio=is_ratio)
    if abs_text is None:
        return None
    sign = "+" if num > 0 else "-" if num < 0 else ""
    if is_ratio or not unit or unit.casefold() == "ratio":
        return f"{sign}{abs_text}"
    return f"{sign}{abs_text} {unit}"


def _format_signed_percent(value: Any) -> str | None:
    if value is None or isinstance(value, bool):
        return None
    num = float(value)
    abs_text = _format_num(abs(num), is_ratio=False)
    sign = "+" if num > 0 else "-" if num < 0 else ""
    return f"{sign}{abs_text}%"


def _build_change_summary(
    diff: Any,
    pct: Any,
    unit: str | None,
    *,
    is_ratio: bool,
    suffix: str,
    baseline_value: Any,
    has_comparison: bool,
) -> str | None:
    if not has_comparison:
        return None
    diff_text = _format_signed_measurement(diff, unit, is_ratio=is_ratio)
    pct_text = _format_signed_percent(pct)
    if diff_text is not None and pct_text is not None:
        return f"{diff_text} ({pct_text}) {suffix}"
    if diff_text is not None and baseline_value == 0:
        return f"{diff_text} {suffix} (percentage unavailable from zero baseline)"
    if diff_text is not None:
        return f"{diff_text} {suffix}"
    return None


def _group_combined_findings(llm_context: dict[str, Any]) -> list[dict[str, Any]]:
    """Group latest and historical combined findings deterministically by rule_id."""
    param_names = {
        entry["parameter"]: entry.get("display_name") or entry["parameter"]
        for entry in llm_context.get("parameter_analysis") or []
        if isinstance(entry, dict) and entry.get("parameter")
    }
    latest_report_date = (llm_context.get("analysis_period") or {}).get(
        "latest_report_date"
    )
    combined = llm_context.get("combined_abnormalities") or {}
    latest_by_id: dict[str, dict[str, Any]] = {}
    for row in combined.get("latest_report") or []:
        if isinstance(row, dict) and row.get("rule_id"):
            latest_by_id[row["rule_id"]] = row

    hist_by_id: dict[str, list[dict[str, Any]]] = {}
    for row in combined.get("historical_matched") or []:
        if isinstance(row, dict) and row.get("rule_id"):
            hist_by_id.setdefault(row["rule_id"], []).append(row)

    grouped: list[dict[str, Any]] = []
    for rule_id in sorted(set(latest_by_id) | set(hist_by_id)):
        latest_entry = latest_by_id.get(rule_id)
        latest_status = (latest_entry or {}).get("evaluation_status")
        hist_entries = sorted(
            hist_by_id.get(rule_id, []),
            key=lambda item: (item.get("date") or "", str(item.get("participating_values"))),
        )
        latest_date = (latest_entry or {}).get("date") or latest_report_date
        hist_dates = sorted(
            {
                row.get("date")
                for row in hist_entries
                if row.get("date") and (latest_status != "matched" or row.get("date") != latest_date)
            }
        )

        if latest_status != "matched" and not hist_dates:
            continue

        if latest_status == "matched" and hist_dates:
            category = "persistent"
        elif latest_status == "matched":
            category = "latest_only"
        elif latest_status == "not_matched" and hist_dates:
            category = "earlier_resolved"
        else:
            # Never infer persistence or resolution from missing/unevaluable latest status.
            category = "uncertain_not_evaluable"

        raw_params = (
            (latest_entry or {}).get("participating_parameters")
            or (hist_entries[0].get("participating_parameters") if hist_entries else [])
            or []
        )
        grouped.append(
            {
                "finding_id": rule_id,
                "participating_parameters": [param_names.get(p, p) for p in raw_params],
                "finding_category": category,
                "latest_evaluation_status": latest_status or "unavailable",
                "latest_date": latest_date,
                "current_values": (latest_entry or {}).get("participating_values"),
                "current_classifications": (latest_entry or {}).get(
                    "participating_classifications"
                ),
                "historical_matched_dates": hist_dates,
                "historical_observations": [
                    {
                        "date": row.get("date"),
                        "values": row.get("participating_values"),
                        "classifications": row.get("participating_classifications"),
                    }
                    for row in hist_entries
                    if row.get("date") in hist_dates
                ],
            }
        )
    return grouped


def derive_story_focus(entry: dict[str, Any]) -> str:
    """Derive a deterministic narrative focus enum strictly from engine fields."""
    param_id = str(entry.get("parameter") or "")
    total = entry.get("total_readings") or 0
    if total <= 1 or entry.get("previous_reading") is None:
        return "insufficient_history"
    if param_id in RATIO_PARAMETERS:
        return "ratio_summary"

    higher_is_better = HIGHER_IS_BETTER.get(
        param_id, entry.get("direction_toward_preferred_range") == "Increasing"
    )
    requires_attention = entry.get("requires_attention")
    interp = str(entry.get("trend_interpretation") or "").strip()
    overall_dir = str(entry.get("overall_direction") or "").strip()
    pref_dir = str(entry.get("direction_toward_preferred_range") or "").strip()
    first_cls = str(entry.get("first_classification") or "").strip().casefold()
    curr_cls = str(entry.get("current_classification") or "").strip().casefold()

    outside_labels = {
        "high",
        "borderline high",
        "above desirable",
        "very high",
        "low",
        "above reference range",
        "high risk",
        "average risk",
    }
    within_labels = {
        "desirable",
        "normal",
        "optimal",
        "acceptable",
        "within reference range",
        "below average risk",
    }
    moving_good = bool(pref_dir and overall_dir == pref_dir)
    moving_bad = bool(
        pref_dir
        and overall_dir in ("Increasing", "Decreasing")
        and overall_dir != pref_dir
    )

    if higher_is_better:
        if (
            moving_good
            or interp == "Moved into the configured preferred range"
            or (overall_dir == "Increasing" and requires_attention is False)
        ):
            return "protective_rise"
        if requires_attention is True and (
            moving_bad or interp == "Moved outside the configured preferred range"
        ):
            return "worsened_outside_range"
        if requires_attention is False and moving_bad:
            return "worsened_toward_outside"

    if interp == "Moved into the configured preferred range" or (
        requires_attention is False
        and first_cls in outside_labels
        and curr_cls in within_labels
    ):
        return "moved_into_range"

    if interp == "Moved toward the configured preferred range and remains outside it" or (
        requires_attention is True and moving_good
    ):
        return "improved_still_outside_range"

    if interp == "Moved outside the configured preferred range" or (
        requires_attention is True and moving_bad
    ):
        return "worsened_outside_range"

    if requires_attention is False and moving_bad:
        return "worsened_toward_outside"

    if requires_attention is True and (
        overall_dir not in ("Increasing", "Decreasing")
        or interp
        in (
            "Remains in the same configured reference grouping",
            "Observed fluctuation",
        )
    ):
        return "stable_outside_range"

    if requires_attention is False and (
        overall_dir not in ("Increasing", "Decreasing")
        or interp
        in (
            "Remains in the same configured reference grouping",
            "Observed fluctuation",
        )
        or moving_good
    ):
        return "stable_within_range"

    return "neutral"


def build_summary_llm_context(llm_context: dict[str, Any]) -> dict[str, Any]:
    """Create a compact, chronologically structured view for natural LLM summarization."""
    analysis_period = llm_context.get("analysis_period") or {}
    patient_ctx = llm_context.get("patient_context") or {}
    demo_res = patient_ctx.get("demographic_resolution") or {}
    overall = llm_context.get("overall_summary") or {}

    parameters: list[dict[str, Any]] = []
    missing_parameters: list[dict[str, Any]] = []
    for entry in llm_context.get("parameter_analysis") or []:
        if not isinstance(entry, dict) or not entry.get("parameter"):
            continue
        param_id = entry["parameter"]
        is_ratio = param_id in RATIO_PARAMETERS
        total = entry.get("total_readings") or 0
        plain_desc = PLAIN_LANGUAGE_GLOSSARY.get(
            param_id, entry.get("description") or param_id
        )

        if total == 0:
            missing_parameters.append(
                {
                    "parameter": param_id,
                    "display_name": entry.get("display_name") or param_id,
                    "plain_description": plain_desc,
                    "availability_status": entry.get("availability_status"),
                    "classification_status": entry.get("classification_status"),
                }
            )
            continue

        raw_timeline = [
            row for row in (entry.get("historical_readings") or []) if isinstance(row, dict)
        ]
        timeline = sorted(
            raw_timeline,
            key=lambda row: (
                row.get("date") or "",
                str(row.get("source_report_id") or ""),
            ),
        )
        first_date = timeline[0].get("date") if timeline else None
        prev_date = timeline[-2].get("date") if len(timeline) >= 2 else None
        latest_date = entry.get("latest_reading_date") or (
            analysis_period.get("latest_report_date")
            if entry.get("latest_reading") is None and entry.get("current_reading") is not None
            else (timeline[-1].get("date") if timeline else None)
        ) or analysis_period.get("latest_report_date")
        section = (
            "normal"
            if entry.get("requires_attention") is False
            else "need_focus"
        )
        story_focus = derive_story_focus(entry)
        higher_is_better = HIGHER_IS_BETTER.get(
            param_id, entry.get("direction_toward_preferred_range") == "Increasing"
        )
        limitations = [
            msg
            for msg in (
                entry.get("classification_transition_limitation"),
                entry.get("applicability_reason"),
            )
            if msg
            and "synthetic" not in msg.casefold()
            and "software testing" not in msg.casefold()
        ]
        if total > 1 and entry.get("previous_reading") == 0 and entry.get("recent_change_percent") is None:
            limitations.append(
                "Recent percentage change is unavailable because the previous reading was zero."
            )
        if total > 1 and entry.get("first_reading") == 0 and entry.get("overall_change_percent") is None:
            limitations.append(
                "Overall percentage change is unavailable because the first reading was zero."
            )
        if total > 1 and entry.get("chronological_status") == "unavailable":
            limitations.append(
                "Multiple readings exist, but their order cannot be confirmed. "
                "Do not use the timeline to infer the previous result or a change."
            )

        parameters.append(
            {
                "parameter": param_id,
                "display_name": entry.get("display_name") or param_id,
                "plain_description": plain_desc,
                "unit": entry.get("unit"),
                "is_dimensionless_ratio": is_ratio,
                "higher_is_better": higher_is_better,
                "section": section,
                "requires_attention": entry.get("requires_attention"),
                "story_focus": story_focus,
                "story_focus_meaning": STORY_FOCUS_MEANINGS.get(
                    story_focus, STORY_FOCUS_MEANINGS["neutral"]
                ),
                "total_readings": total,
                "availability_status": entry.get("availability_status"),
                "first": {
                    "value": _format_num(entry.get("first_reading"), is_ratio=is_ratio),
                    "date": first_date,
                    "classification": entry.get("first_classification"),
                },
                "previous": {
                    "value": _format_num(entry.get("previous_reading"), is_ratio=is_ratio),
                    "date": prev_date,
                    "classification": entry.get("previous_classification"),
                }
                if entry.get("previous_reading") is not None
                else None,
                "latest": {
                    "value": _format_num(_latest_summary_reading(entry), is_ratio=is_ratio),
                    "date": latest_date,
                    "classification": entry.get("current_classification")
                    or entry.get("classification_status"),
                },
                "recent_change": {
                    "absolute": _format_num(entry.get("recent_absolute_change"), is_ratio=is_ratio),
                    "percent": entry.get("recent_change_percent"),
                }
                if total > 1
                else None,
                "overall_change": {
                    "absolute": _format_num(entry.get("absolute_change"), is_ratio=is_ratio),
                    "percent": entry.get("overall_change_percent"),
                }
                if total > 1
                else None,
                "general_laboratory_reference_range": (
                    entry.get("configured_desirable_range")
                    or entry.get("configured_reference_range")
                ),
                "overall_direction": entry.get("overall_direction"),
                "trend_pattern": entry.get("trend_pattern"),
                "direction_toward_preferred_range": entry.get(
                    "direction_toward_preferred_range"
                ),
                "history_timeline": [
                    {
                        "date": row.get("date"),
                        "value": _format_num(row.get("value"), is_ratio=is_ratio),
                        "classification": row.get("classification"),
                    }
                    for row in timeline
                ],
                "limitations": limitations,
            }
        )

    first_report_date = analysis_period.get("start_date")
    latest_report_date = analysis_period.get("latest_report_date") or analysis_period.get("end_date")

    return {
        "analysis_period": {
            "analysis_type": analysis_period.get("analysis_type"),
            "first_report_date": first_report_date,
            "start_date": first_report_date,
            "end_date": analysis_period.get("end_date"),
            "latest_report_date": latest_report_date,
            "duration_days": analysis_period.get("duration_days"),
            "total_reports": analysis_period.get("total_reports"),
            "reports_analyzed": analysis_period.get("reports_analyzed"),
        },
        "patient_context": {
            "age_years": patient_ctx.get("age_years"),
            "sex": patient_ctx.get("sex"),
            "demographic_status": demo_res.get("status"),
        },
        "overall_summary": {
            "total_parameters": overall.get("total_parameters"),
            "available_parameters": overall.get("available_parameters"),
            "within_recommended_count": overall.get("within_desired_reference_count"),
            "outside_recommended_count": overall.get("outside_desired_reference_count"),
            "missing_parameter_count": overall.get("missing_parameter_count"),
            "not_evaluable_parameter_count": overall.get(
                "not_evaluable_parameter_count"
            ),
            "parameters_requiring_attention": overall.get(
                "parameters_requiring_attention"
            ),
        },
        "parameters": parameters,
        "missing_parameters": missing_parameters,
        "combined_findings": _group_combined_findings(llm_context),
    }


def build_parameter_llm_input(
    compact_context: dict[str, Any],
    param_entry: dict[str, Any],
) -> dict[str, Any]:
    """Build an isolated per-parameter payload containing only its facts and high-level counts."""
    period = compact_context.get("analysis_period") or {}
    overall = compact_context.get("overall_summary") or {}
    return {
        "overall_context": {
            "total_reports": period.get("total_reports"),
            "first_report_date": period.get("first_report_date") or period.get("start_date"),
            "latest_report_date": period.get("latest_report_date"),
            "within_recommended_count": overall.get("within_recommended_count"),
            "outside_recommended_count": overall.get("outside_recommended_count"),
        },
        **param_entry,
    }


def build_overview_llm_input(compact_context: dict[str, Any]) -> dict[str, Any]:
    """Build compact input for headline, overall_overview, combined findings, and doctor questions."""
    period = compact_context.get("analysis_period") or {}
    overall = compact_context.get("overall_summary") or {}
    statuses = []
    for p in compact_context.get("parameters") or []:
        unit = p.get("unit")
        is_ratio = bool(p.get("is_dimensionless_ratio"))
        latest_val = _format_measurement((p.get("latest") or {}).get("value"), unit, is_ratio=is_ratio)
        first_val = _format_measurement((p.get("first") or {}).get("value"), unit, is_ratio=is_ratio)
        latest_cls = (p.get("latest") or {}).get("classification")
        first_cls = (p.get("first") or {}).get("classification")
        ref = p.get("general_laboratory_reference_range")
        statuses.append(
            {
                "parameter": p.get("parameter"),
                "display_name": p.get("display_name"),
                "section": p.get("section"),
                "story_focus": p.get("story_focus"),
                "status_line": (
                    f"{p.get('display_name')} ({p.get('section')}): "
                    f"first {first_val} ({first_cls}) -> latest {latest_val} ({latest_cls}), "
                    f"limit {ref}"
                ),
            }
        )
    return {
        "analysis_period": {
            "analysis_type": period.get("analysis_type"),
            "first_report_date": period.get("first_report_date") or period.get("start_date"),
            "latest_report_date": period.get("latest_report_date"),
            "total_reports": period.get("total_reports"),
            "reports_analyzed": period.get("reports_analyzed"),
        },
        "overall_summary": overall,
        "parameter_statuses": statuses,
        "missing_parameters": compact_context.get("missing_parameters") or [],
        "combined_findings": compact_context.get("combined_findings") or [],
    }


def _build_reference_sources(llm_context: dict[str, Any]) -> list[str]:
    sources: list[str] = []
    for ref in llm_context.get("reference_sources") or []:
        if not isinstance(ref, dict):
            continue
        org = ref.get("organization") or ref.get("source_id") or "Reference"
        title = ref.get("title") or ""
        section = ref.get("section") or ""
        url = ref.get("url") or ""
        alt = ref.get("alternate_url")
        label = ", ".join(part for part in (org, title, section) if part)
        if url and alt:
            sources.append(f"{label}: {url} ; alternate URL: {alt}")
        elif url:
            sources.append(f"{label}: {url}")
        elif label:
            sources.append(label)
    return sources


def _build_data_gaps_and_limitations(
    llm_context: dict[str, Any],
    compact_context: dict[str, Any],
) -> list[str]:
    items: list[str] = []
    missing = compact_context.get("missing_parameters") or []
    if missing:
        names = ", ".join(m["display_name"] for m in missing)
        items.append(
            f"No measurements were available in the supplied reports for: {names}."
        )
    else:
        items.append("All configured parameters had readings available; none were missing.")

    for param in compact_context.get("parameters") or []:
        for msg in param.get("limitations") or []:
            items.append(f"{param['display_name']}: {msg}")

    for warning in llm_context.get("warnings") or []:
        if "reference-range units are missing" in warning.casefold():
            items.append(
                "Laboratory reference-range unit metadata was missing for some "
                "individual readings; the measurement values and units themselves "
                "remain valid."
            )
        elif warning not in items:
            items.append(warning)

    for lim in llm_context.get("limitations") or []:
        if lim not in items:
            items.append(lim)
    return items


def _build_disclaimer(llm_context: dict[str, Any]) -> str:
    is_synthetic = llm_context.get("is_synthetic") is True
    patient_ready = llm_context.get("ready_for_patient_facing_llm") is True
    if is_synthetic or not patient_ready:
        return (
            "Informational summary based solely on verified analytical findings. "
            "These data are synthetic/non-clinical for testing only and are not "
            "approved for patient-facing clinical use, diagnosis, or treatment advice."
        )
    return (
        "Informational summary based solely on verified analytical findings. "
        "General laboratory reference ranges are not a medical diagnosis or "
        "treatment plan; discuss results with a qualified healthcare professional."
    )


def _assemble_summary_content(
    narrative: LLMNarrativeOutput,
    llm_context: dict[str, Any],
    compact_context: dict[str, Any],
) -> HybridSummaryContent:
    """Merge Python-computed deterministic fields with GPT-6 Luna narratives."""
    analysis_period = llm_context.get("analysis_period") or {}
    latest_report_date = analysis_period.get("latest_report_date")
    nar_by_param = {item.parameter: item for item in narrative.parameter_explanations}
    nar_by_finding = {
        item.finding_id: item for item in narrative.combined_finding_explanations
    }

    normal_items: list[ParameterSummaryPoint] = []
    focus_items: list[ParameterSummaryPoint] = []

    for entry in llm_context.get("parameter_analysis") or []:
        if not isinstance(entry, dict) or (entry.get("total_readings") or 0) == 0:
            continue
        param_id = entry["parameter"]
        is_ratio = param_id in RATIO_PARAMETERS
        unit = entry.get("unit")
        total = entry.get("total_readings") or 0
        nar = nar_by_param[param_id]

        latest_val = _format_measurement(
            _latest_summary_reading(entry), unit, is_ratio=is_ratio
        ) or "Unavailable"
        prev_val = _format_measurement(
            entry.get("previous_reading"), unit, is_ratio=is_ratio
        )
        first_val = _format_measurement(
            entry.get("first_reading"), unit, is_ratio=is_ratio
        )

        change_summary = (
            _build_change_summary(
                entry.get("recent_absolute_change"),
                entry.get("recent_change_percent"),
                unit,
                is_ratio=is_ratio,
                suffix="since the previous report",
                baseline_value=entry.get("previous_reading"),
                has_comparison=total > 1 and entry.get("previous_reading") is not None,
            )
            or (
                "Only one reading available; no previous reading to compare."
                if total == 1
                else "Multiple readings available. A chronological comparison is unavailable."
            )
        )
        overall_summary = _build_change_summary(
            entry.get("absolute_change"),
            entry.get("overall_change_percent"),
            unit,
            is_ratio=is_ratio,
            suffix="from the first reading",
            baseline_value=entry.get("first_reading"),
            has_comparison=total > 1 and entry.get("first_reading") is not None,
        )

        point_obj = ParameterSummaryPoint(
            parameter=param_id,
            display_name=entry.get("display_name") or param_id,
            latest_report_date=entry.get("latest_reading_date") or latest_report_date,
            latest_value=latest_val,
            previous_value=prev_val,
            first_value=first_val,
            change_summary=change_summary,
            overall_change_summary=overall_summary,
            reference_range=(
                entry.get("configured_desirable_range")
                or entry.get("configured_reference_range")
            ),
            current_classification=(
                entry.get("current_classification") or entry.get("classification_status")
            ),
            point=nar.point,
            ratio_context_note=nar.ratio_context_note,
        )
        if entry.get("requires_attention") is False:
            normal_items.append(point_obj)
        else:
            focus_items.append(point_obj)

    latest_findings: list[str] = []
    resolved_findings: list[str] = []
    persistent_findings: list[str] = []
    for group in compact_context.get("combined_findings") or []:
        fid = group["finding_id"]
        fnar = nar_by_finding.get(fid)
        if not fnar:
            continue
        category = group["finding_category"]
        if group["latest_evaluation_status"] == "matched" and fnar.latest_explanation:
            latest_findings.append(fnar.latest_explanation)
        if category == "persistent" and fnar.historical_explanation:
            persistent_findings.append(fnar.historical_explanation)
        elif category == "earlier_resolved" and fnar.historical_explanation:
            resolved_findings.append(fnar.historical_explanation)

    return HybridSummaryContent(
        latest_report_date=latest_report_date,
        headline=narrative.headline,
        overall_overview=narrative.overall_overview,
        normal=normal_items,
        need_focus=focus_items,
        combined_findings=CombinedFindingsSummary(
            latest_report_findings=latest_findings,
            earlier_resolved_findings=resolved_findings,
            persistent_findings=persistent_findings,
        ),
        data_gaps_and_limitations=_build_data_gaps_and_limitations(
            llm_context, compact_context
        ),
        questions_for_doctor=list(narrative.questions_for_doctor),
        reference_sources=_build_reference_sources(llm_context),
        disclaimer=_build_disclaimer(llm_context),
    )


def _strip_dates_only(text: str) -> str:
    stripped = _DATE_MENTION_RE.sub(" ", text or "")
    return _YEAR_RE.sub(" ", stripped)


def _strip_dates_and_percents(text: str) -> str:
    stripped = _strip_dates_only(text)
    return _PERCENT_RE.sub(" ", stripped)


def _extract_numeric_values(cleaned_text: str) -> list[float]:
    values: list[float] = []
    for match in _NUM_TOKEN_RE.finditer(cleaned_text):
        try:
            values.append(float(match.group(1)))
        except ValueError:
            continue
    return values


def _number_in_values(target: float, values: list[float]) -> bool:
    return any(abs(val - target) <= 1e-4 for val in values)


def _extract_reference_limit_numbers(ref_range: str | None) -> list[float]:
    if not ref_range:
        return []
    limits: list[float] = []
    for match in _NUM_TOKEN_RE.finditer(ref_range):
        try:
            limits.append(float(match.group(1)))
        except ValueError:
            continue
    return limits


def _check_percentage_in_text(
    text: str,
    target_pct: float,
    label: str,
    parameter: str,
) -> list[str]:
    """Verify exact percentage magnitude and increase/decrease direction in prose."""
    explicit_matches = list(_PERCENT_RE.finditer(text))
    date_stripped = _strip_dates_only(text)
    bare_candidates: list[re.Match[str]] = []
    unit_after_re = re.compile(
        r"^\s*(?:mg/d[lL]|g/d[lL]|mmol/[lL]|mg|points?|readings?|reports?|days?|months?|years?)\b",
        flags=re.IGNORECASE,
    )
    baseline_before_re = re.compile(
        r"\b(?:at|from|to|was|were|is|are|below|under|above|over|than|limit of|range of|cutoff of|floor of|target of)\s+$",
        flags=re.IGNORECASE,
    )
    for m in _NUM_TOKEN_RE.finditer(date_stripped):
        prefix = date_stripped[max(0, m.start() - 20) : m.start()]
        suffix = date_stripped[m.end() : min(len(date_stripped), m.end() + 20)]
        if unit_after_re.match(suffix) or baseline_before_re.search(prefix):
            continue
        win = date_stripped[max(0, m.start() - 75) : min(len(date_stripped), m.end() + 55)].casefold()
        has_any_cue = any(
            re.search(rf"\b{cue}\b", win)
            for cue in (*_POSITIVE_CHANGE_CUES, *_NEGATIVE_CHANGE_CUES)
        )
        if has_any_cue:
            bare_candidates.append(m)

    if target_pct == 0:
        has_zero_pct = any(abs(float(m.group(1))) < 0.015 for m in explicit_matches)
        lowered = text.casefold()
        if has_zero_pct or any(cue in lowered for cue in _STABLE_CUES):
            return []
        return [
            f"{parameter}: `point` must mention 0% / no change for {label}."
        ]

    matched_explicit = [
        (text, m)
        for m in explicit_matches
        if abs(abs(float(m.group(1))) - abs(target_pct)) <= 0.015
    ]
    matched_bare = [
        (date_stripped, m)
        for m in bare_candidates
        if abs(abs(float(m.group(1))) - abs(target_pct)) <= 0.015
    ]
    candidates = matched_explicit or matched_bare
    if not candidates:
        return [
            f"{parameter}: `point` is missing the {label} percentage ({abs(target_pct)}%)."
        ]

    all_cues = (*_POSITIVE_CHANGE_CUES, *_NEGATIVE_CHANGE_CUES)
    for src_text, m in candidates:
        raw_num = m.group(1)
        left_raw = re.split(
            r"(?:(?<!\d)\.(?!\d)|;)",
            src_text[max(0, m.start() - 75) : m.start()],
        )[-1]
        left_after_pct = re.split(r"(?:%|percent\b)", left_raw, flags=re.IGNORECASE)[-1]
        left_local = (
            left_after_pct
            if any(re.search(rf"\b{cue}\b", left_after_pct, flags=re.IGNORECASE) for cue in all_cues)
            else left_raw
        )
        right_local = re.split(
            r"(?:(?<!\d)\.(?!\d)|;|%|\b(?:while|though|yet)\b|\band\b(?=\s+(?:then\s+)?(?:it\s+|they\s+)?(?:increase|increased|decrease|decreased|rose|risen|fell|fallen|dropped|climbed|gained|reduced|by\s+\d|\d+(?:\.\d+)?\s*(?:%|percent))))",
            src_text[m.end() : min(len(src_text), m.end() + 55)],
            maxsplit=1,
            flags=re.IGNORECASE,
        )[0]
        window = re.sub(r"\bups?\s+and\s+downs?\b", " ", f"{left_local} {right_local}").casefold()
        has_pos_cue = any(re.search(rf"\b{cue}\b", window) for cue in _POSITIVE_CHANGE_CUES)
        has_neg_cue = any(re.search(rf"\b{cue}\b", window) for cue in _NEGATIVE_CHANGE_CUES)
        if target_pct < 0 and (raw_num.startswith("+") or (has_pos_cue and not has_neg_cue)):
            continue
        if target_pct > 0 and (raw_num.startswith("-") or (has_neg_cue and not has_pos_cue)):
            continue
        return []

    direction = "decrease" if target_pct < 0 else "increase"
    return [
        (f"{parameter}: `point` percentage for {label} ({abs(target_pct)}%) has "
        f"an inconsistent {direction} direction.")
    ]


def _date_mentioned_in_text(
    iso_date: str,
    text: str,
    all_years: set[str] | None = None,
) -> bool:
    """Match an ISO YYYY-MM-DD date or its unambiguous natural English date in prose."""
    if not iso_date or not text:
        return False
    if iso_date in text:
        return True
    try:
        parsed = date.fromisoformat(iso_date)
    except ValueError:
        return False

    year_str = str(parsed.year)
    month_full = parsed.strftime("%B")
    month_variants = [month_full, month_full[:3]]
    if parsed.month == 9:
        month_variants.append("Sept")
    months_pat = "|".join(re.escape(m) for m in dict.fromkeys(month_variants))
    day_pat = rf"0?{parsed.day}(?:st|nd|rd|th)?"

    explicit_patterns = (
        rf"\b(?:{months_pat})\.?\s+{day_pat}\s*,?\s*{year_str}\b",
        rf"\b{day_pat}\s+(?:of\s+)?(?:{months_pat})\.?\s*,?\s*{year_str}\b",
    )
    if any(re.search(pat, text, flags=re.IGNORECASE) for pat in explicit_patterns):
        return True

    # Allow shared-year lists such as "October 5, November 2, and November 10, 2026"
    # only when the year itself appears in text and there is no multi-year ambiguity.
    single_year_context = all_years is None or len(all_years) <= 1
    if single_year_context and re.search(rf"\b{year_str}\b", text):
        shared_year_patterns = (
            rf"\b(?:{months_pat})\.?\s+{day_pat}\b",
            rf"\b{day_pat}\s+(?:of\s+)?(?:{months_pat})\.?\b",
        )
        return any(
            re.search(pat, text, flags=re.IGNORECASE) for pat in shared_year_patterns
        )
    return False


def _validate_parameter_dates(
    text: str,
    parameter: str,
    timeline_dates: list[str],
) -> list[str]:
    """Validate that any reading dates mentioned in `point` exist in history and appear chronologically within each sentence."""
    errors: list[str] = []
    valid_set = set(timeline_dates)
    parsed_timeline: list[tuple[str, date]] = []
    for d in timeline_dates:
        try:
            parsed_timeline.append((d, date.fromisoformat(d)))
        except ValueError:
            continue

    sentences = _split_sentences(text or "") or [text or ""]
    for sent in sentences:
        resolved_in_sentence: list[str] = []
        for m in _DATE_MENTION_RE.finditer(sent):
            raw = m.group(0)
            iso_tok = m.group("iso")
            if iso_tok:
                if iso_tok not in valid_set:
                    errors.append(
                        f"{parameter}: date {raw!r} in `point` is not a reading date for this parameter."
                    )
                else:
                    resolved_in_sentence.append(iso_tok)
                continue

            month_raw = (m.group("m1") or m.group("m2") or "").strip().rstrip(".").casefold()
            day_raw = m.group("d1") or m.group("d2") or ""
            year_raw = m.group("y1") or m.group("y2")
            month_num = _MONTH_MAP.get(month_raw)
            if not month_num or not day_raw:
                continue
            day_num = int(day_raw)
            if year_raw:
                try:
                    candidate = date(int(year_raw), month_num, day_num).isoformat()
                except ValueError:
                    errors.append(f"{parameter}: invalid date {raw!r} in `point`.")
                    continue
                if candidate not in valid_set:
                    errors.append(
                        f"{parameter}: date {raw!r} in `point` is not a reading date for this parameter."
                    )
                else:
                    resolved_in_sentence.append(candidate)
            else:
                matches = [
                    iso
                    for iso, dt_obj in parsed_timeline
                    if dt_obj.month == month_num and dt_obj.day == day_num
                ]
                if not matches:
                    errors.append(
                        f"{parameter}: date {raw!r} in `point` is not a reading date in this parameter's history."
                    )
                    continue
                last_resolved = resolved_in_sentence[-1] if resolved_in_sentence else ""
                chosen = next((iso for iso in matches if iso >= last_resolved), matches[0])
                resolved_in_sentence.append(chosen)

        for idx in range(len(resolved_in_sentence) - 1):
            if resolved_in_sentence[idx] > resolved_in_sentence[idx + 1]:
                errors.append(
                    f"{parameter}: dates in `point` must be in chronological order "
                    f"({resolved_in_sentence[idx]} appeared before {resolved_in_sentence[idx + 1]})."
                )
                return errors

    return errors


def _count_mentioned_in_text(count: int, text: str) -> bool:
    if count <= 0:
        return True
    if re.search(rf"\b{count}\b", text):
        return True
    for word in _NUMBER_WORDS.get(count, ()):
        if re.search(rf"\b{re.escape(word)}\b", text, flags=re.IGNORECASE):
            return True
    return False


def _split_sentences(text: str) -> list[str]:
    cleaned = re.sub(r"\s+", " ", (text or "").strip())
    if not cleaned:
        return []
    return [part.strip() for part in re.split(r"(?<=[.!?])\s+(?=[A-Z0-9\"'])", cleaned) if part.strip()]


def _opening_four_words(text: str) -> tuple[str, ...]:
    tokens = re.findall(r"[a-z0-9]+(?:[-'/][a-z0-9]+)*", (text or "").casefold())
    return tuple(tokens[:4])


def _normalize_skeleton_token(token: str) -> str:
    if re.fullmatch(r"[+-]?\d+(?:\.\d+)?%?", token):
        return "<num>%" if token.endswith("%") else "<num>"
    if token in {"was", "were", "is", "are"}:
        return "<be>"
    if token in {"mg/dl", "g/dl", "mmol/l"}:
        return "<unit>"
    return token


def _sentence1_opening_skeleton(
    text: str,
    parameter: str,
    display_name: str | None = None,
) -> tuple[str, ...]:
    sentences = _split_sentences(text)
    if not sentences:
        return ()
    sent1 = sentences[0].casefold()
    sent1_clean = re.sub(r"^(?:your|the|a|an)\s+", "", sent1).strip()

    aliases = list(_PARAM_ALIASES.get(parameter, ()))
    if display_name:
        aliases.append(display_name.casefold())
    aliases.append(parameter.replace("_", " ").casefold())
    aliases = sorted({a for a in aliases if a}, key=len, reverse=True)

    remainder: str | None = None
    for alias in aliases:
        pat = re.compile(rf"\b{re.escape(alias)}\b", flags=re.IGNORECASE)
        match = pat.search(sent1_clean)
        if match:
            after = sent1_clean[match.end() :].lstrip(" ,:-")
            after_tokens = re.findall(r"[a-z0-9]+(?:[./'-][a-z0-9]+)*%?", after)
            if len(after_tokens) >= 3:
                remainder = after
                break

    target = remainder if remainder is not None else sent1
    tokens = re.findall(r"[a-z0-9]+(?:[./'-][a-z0-9]+)*%?", target)
    return tuple(_normalize_skeleton_token(tok) for tok in tokens[:3])


def _check_severity_wording_in_point(
    text: str,
    parameter: str,
    current_class: str | None,
    historical_classes: list[str],
) -> list[str]:
    curr = (current_class or "").strip().casefold()
    if curr not in {"above desirable", "borderline high"}:
        return []
    had_high = any((c or "").strip().casefold() == "high" for c in historical_classes)
    if not had_high and _has_affirmative_bare_high(text):
        return [
            (f"{parameter}: do not describe a {current_class} reading as 'high' "
            "when none of the readings were classified as High.")
        ]
    if _CURRENT_HIGH_RE.search(text):
        return [
            (f"{parameter}: latest classification is {current_class!r}, not 'High'; "
            "do not call the current reading high.")
        ]
    return []


def _check_combined_finding_severity(
    group: dict[str, Any],
    item: LLMCombinedFindingExplanation,
) -> list[str]:
    errors: list[str] = []
    fid = item.finding_id
    current_classes = [
        str(val).strip()
        for val in (group.get("current_classifications") or {}).values()
        if val
    ]
    current_has_high = any(c.casefold() == "high" for c in current_classes)

    if (
        group.get("latest_evaluation_status") == "matched"
        and item.latest_explanation
        and current_classes
        and not current_has_high
        and _has_affirmative_bare_high(item.latest_explanation)
    ):
        errors.append(
            f"{fid}: `latest_explanation` must reflect exact classifications "
            f"({current_classes}) and avoid calling them 'high'."
        )

    if (
        group.get("finding_category") in ("persistent", "earlier_resolved")
        and item.historical_explanation
    ):
        hist_obs_classes = [
            str(cls).strip()
            for obs in (group.get("historical_observations") or [])
            for cls in (obs.get("classifications") or {}).values()
            if cls
        ]
        all_group_classes = [*hist_obs_classes]
        if group.get("finding_category") == "persistent":
            all_group_classes.extend(current_classes)

        any_high = any(c.casefold() == "high" for c in all_group_classes)
        has_borderline = any(c.casefold() == "borderline high" for c in hist_obs_classes)

        if all_group_classes and not any_high and _has_affirmative_bare_high(item.historical_explanation):
            errors.append(
                f"{fid}: `historical_explanation` must not describe Borderline High / "
                "Above Desirable observations as 'high'."
            )
        if any_high and has_borderline and "borderline" not in item.historical_explanation.casefold():
            errors.append(
                f"{fid}: `historical_explanation` must preserve exact severity distinctions "
                "by noting 'Borderline High' rather than flattening all dates to high."
            )
        if (
            group.get("finding_category") == "persistent"
            and current_classes
            and not current_has_high
            and _CURRENT_HIGH_RE.search(item.historical_explanation)
        ):
            errors.append(
                f"{fid}: persistent `historical_explanation` must not call latest "
                f"{current_classes} readings 'high'."
            )
    return errors


def _validate_single_parameter_narrative(
    item: LLMNarrativeParameterItem,
    source: dict[str, Any],
    param_compact: dict[str, Any] | None = None,
) -> list[str]:
    """Validate an individual parameter narrative item against exact engine facts."""
    errors: list[str] = []
    parameter = item.parameter
    point = item.point or ""
    lowered = point.casefold()

    if "**" in point or "```" in point:
        errors.append(
            f"{parameter}: `point` must contain plain text without Markdown formatting (`**` or code fences)."
        )
    if item.ratio_context_note and ("**" in item.ratio_context_note or "```" in item.ratio_context_note):
        errors.append(
            f"{parameter}: `ratio_context_note` must not contain Markdown formatting."
        )

    for text in (point, item.ratio_context_note or ""):
        txt_low = text.casefold()
        robotic_hit = next((p for p in _ROBOTIC_PHRASES if p in txt_low), None)
        if robotic_hit:
            errors.append(
                f"{parameter}: avoid robotic/software phrase ({robotic_hit!r})."
            )
        safety_hit = next((p for p in _UNSUPPORTED_MEDICAL_CLAIMS if p in txt_low), None)
        if safety_hit:
            errors.append(
                f"{parameter}: unsupported medical claim or diagnosis detected ({safety_hit!r})."
            )

    for example_sent in PROMPT_STYLE_EXAMPLE_SENTENCES:
        if example_sent.casefold() in lowered:
            errors.append(
                f"{parameter}: do not copy phrasing from the prompt style examples."
            )
            break

    total = source.get("total_readings") or 0
    recent_pct = source.get("recent_change_percent")
    overall_pct = source.get("overall_change_percent")

    if total > 1 and source.get("previous_reading") is not None and recent_pct is not None:
        errors.extend(
            _check_percentage_in_text(
                point, float(recent_pct), "recent change", parameter
            )
        )
    if total > 1 and source.get("first_reading") is not None and overall_pct is not None:
        errors.extend(
            _check_percentage_in_text(
                point, float(overall_pct), "overall change", parameter
            )
        )

    cleaned_for_nums = _strip_dates_and_percents(point)
    found_nums = _extract_numeric_values(cleaned_for_nums)

    latest_val = _latest_summary_reading(source)
    if latest_val is not None and not _number_in_values(float(latest_val), found_nums):
        errors.append(
            f"{parameter}: `point` must mention the latest reading ({_format_num(latest_val, is_ratio=parameter in RATIO_PARAMETERS)})."
        )
    if total > 1 and source.get("previous_reading") is not None:
        prev_val = float(source["previous_reading"])
        if not _number_in_values(prev_val, found_nums):
            errors.append(
                f"{parameter}: `point` must mention the previous reading ({_format_num(prev_val, is_ratio=parameter in RATIO_PARAMETERS)})."
            )
    if total > 1 and source.get("first_reading") is not None:
        first_val = float(source["first_reading"])
        if not _number_in_values(first_val, found_nums):
            errors.append(
                f"{parameter}: `point` must mention the first reading ({_format_num(first_val, is_ratio=parameter in RATIO_PARAMETERS)})."
            )

    ref_range = (
        source.get("configured_desirable_range")
        or source.get("configured_reference_range")
    )
    for limit_num in _extract_reference_limit_numbers(ref_range):
        if not _number_in_values(limit_num, found_nums):
            errors.append(
                f"{parameter}: `point` must include the reference limit number ({_format_num(limit_num)}) from {ref_range!r}."
            )

    if parameter in RATIO_PARAMETERS:
        note = (item.ratio_context_note or "").casefold()
        if not note or not (
            ("heart" in note or "cardiovascular" in note)
            and ("not" in note or "cannot" in note)
        ):
            errors.append(
                f"{parameter}: `ratio_context_note` must clearly state "
                "the ratio alone does not determine overall heart health or cardiovascular risk."
            )
        if "mg/dl" in lowered:
            errors.append(
                f"{parameter}: ratio explanation must treat the ratio as "
                "dimensionless and must not include mg/dL."
            )

    timeline_dates = [
        row["date"]
        for row in (param_compact or {}).get("history_timeline") or (source.get("historical_readings") or [])
        if isinstance(row, dict) and row.get("date")
    ]
    if timeline_dates:
        errors.extend(_validate_parameter_dates(point, parameter, timeline_dates))

    hist_classes = [
        str(row.get("classification") or "")
        for row in (source.get("historical_readings") or [])
        if isinstance(row, dict) and row.get("classification")
    ]
    errors.extend(
        _check_severity_wording_in_point(
            point,
            parameter,
            source.get("current_classification"),
            hist_classes,
        )
    )
    return errors


def _validate_overview_narrative(
    overview: LLMOverviewNarrativeOutput,
    llm_context: dict[str, Any],
    compact_context: dict[str, Any],
) -> list[str]:
    """Validate overview text, date span, report count, boilerplate, and combined findings."""
    errors: list[str] = []

    analysis_period = compact_context.get("analysis_period") or llm_context.get("analysis_period") or {}
    total_reports = analysis_period.get("total_reports") or analysis_period.get("reports_analyzed")
    if (
        isinstance(total_reports, int) and total_reports > 0
        and not _count_mentioned_in_text(total_reports, overview.overall_overview)
    ):
        errors.append(
            f"overall_overview: must mention the number of analyzed reports ({total_reports})."
        )

    start_date = analysis_period.get("first_report_date") or analysis_period.get("start_date")
    end_date = analysis_period.get("latest_report_date") or analysis_period.get("end_date")
    span_years = {
        d[:4]
        for d in (start_date, end_date)
        if isinstance(d, str) and len(d) >= 4
    }
    if start_date and not _date_mentioned_in_text(start_date, overview.overall_overview, span_years):
        errors.append(
            f"overall_overview: must include the analysis start date ({start_date})."
        )
    if end_date and not _date_mentioned_in_text(end_date, overview.overall_overview, span_years):
        errors.append(
            f"overall_overview: must include the latest report date ({end_date})."
        )

    overview_lower = overview.overall_overview.casefold()
    for term in _OVERVIEW_BOILERPLATE_TERMS:
        if re.search(rf"\b{re.escape(term)}\b", overview_lower) or (term == "test data" and "test data" in overview_lower):
            errors.append(
                f"overall_overview: must not contain testing/verification boilerplate ({term!r})."
            )

    available_current_classes = [
        str(entry.get("current_classification") or "").casefold()
        for entry in (llm_context.get("parameter_analysis") or [])
        if isinstance(entry, dict) and (entry.get("total_readings") or 0) > 0
    ]
    if (
        available_current_classes and "high" not in available_current_classes
        and _CURRENT_HIGH_RE.search(overview.overall_overview)
    ):
        errors.append(
            "overall_overview: do not call current readings 'high' when current classifications are Above Desirable / Borderline High rather than High."
        )

    expected_findings = {
        g["finding_id"]: g for g in compact_context.get("combined_findings") or []
    }
    actual_finding_ids = [
        item.finding_id for item in overview.combined_finding_explanations
    ]
    if len(actual_finding_ids) != len(set(actual_finding_ids)):
        errors.append("Duplicate `finding_id` values in `combined_finding_explanations`.")
    missing_findings = sorted(set(expected_findings) - set(actual_finding_ids))
    extra_findings = sorted(set(actual_finding_ids) - set(expected_findings))
    if missing_findings:
        errors.append(f"Missing grouped findings: {missing_findings}.")
    if extra_findings:
        errors.append(f"Unexpected grouped findings: {extra_findings}.")

    for item in overview.combined_finding_explanations:
        group = expected_findings.get(item.finding_id)
        if not group:
            continue
        category = group["finding_category"]
        group_years = {
            d[:4]
            for d in [group.get("latest_date"), *(group.get("historical_matched_dates") or [])]
            if isinstance(d, str) and len(d) >= 4
        }
        if group["latest_evaluation_status"] == "matched":
            if not item.latest_explanation or not item.latest_explanation.strip():
                errors.append(
                    f"{item.finding_id}: `latest_explanation` is required when matched on latest report."
                )
            elif group["latest_date"] and not _date_mentioned_in_text(
                group["latest_date"], item.latest_explanation, group_years
            ):
                errors.append(
                    f"{item.finding_id}: `latest_explanation` must include {group['latest_date']}."
                )
        if category in ("persistent", "earlier_resolved"):
            if not item.historical_explanation or not item.historical_explanation.strip():
                errors.append(
                    f"{item.finding_id}: `historical_explanation` is required for {category} findings."
                )
            else:
                for hist_date in group["historical_matched_dates"]:
                    if not _date_mentioned_in_text(
                        hist_date, item.historical_explanation, group_years
                    ):
                        errors.append(
                            f"{item.finding_id}: `historical_explanation` omitted date {hist_date}."
                        )
                if (
                    category == "persistent"
                    and group["latest_date"]
                    and not _date_mentioned_in_text(
                        group["latest_date"], item.historical_explanation, group_years
                    )
                ):
                    errors.append(
                        f"{item.finding_id}: persistent `historical_explanation` must include latest date {group['latest_date']}."
                    )
        errors.extend(_check_combined_finding_severity(group, item))

    text_pool = [
        overview.headline,
        overview.overall_overview,
        *overview.questions_for_doctor,
        *(
            txt
            for item in overview.combined_finding_explanations
            for txt in (item.latest_explanation or "", item.historical_explanation or "")
        ),
    ]
    for text in text_pool:
        if not text:
            continue
        if "**" in text or "```" in text:
            errors.append(
                "Explanation fields must contain plain text without Markdown formatting (`**` or code fences)."
            )
            break
        lowered = text.casefold()
        robotic_hit = next((p for p in _ROBOTIC_PHRASES if p in lowered), None)
        if robotic_hit:
            errors.append(
                f"Avoid robotic/software phrase ({robotic_hit!r}) in narrative explanations."
            )
            break
        safety_hit = next((p for p in _UNSUPPORTED_MEDICAL_CLAIMS if p in lowered), None)
        if safety_hit:
            errors.append(
                f"Unsupported medical claim or diagnosis detected ({safety_hit!r})."
            )
            break

    return errors


def _maximal_shared_ngrams(
    texts_by_param: dict[str, str],
    *,
    min_count: int,
    max_n: int = 8,
) -> dict[tuple[str, ...], list[str]]:
    """Find maximal 3+ word phrases appearing in at least `min_count` parameter texts."""
    ngram_params: dict[tuple[str, ...], list[str]] = {}
    for pid, text in texts_by_param.items():
        tokens = re.findall(r"[a-z0-9]+(?:[./'-][a-z0-9]+)*%?", (text or "").casefold())
        seen_for_param: set[tuple[str, ...]] = set()
        for n in range(3, min(max_n + 1, len(tokens) + 1)):
            for i in range(len(tokens) - n + 1):
                gram = tuple(tokens[i : i + n])
                if gram not in seen_for_param:
                    seen_for_param.add(gram)
                    ngram_params.setdefault(gram, []).append(pid)

    repeated = {gram: pids for gram, pids in ngram_params.items() if len(pids) >= min_count}
    maximal: dict[tuple[str, ...], list[str]] = {}
    for gram, pids in sorted(repeated.items(), key=lambda kv: -len(kv[0])):
        gram_set = set(pids)
        covered = False
        for existing_gram, existing_pids in maximal.items():
            if len(existing_gram) > len(gram) and set(existing_pids) >= gram_set:
                for j in range(len(existing_gram) - len(gram) + 1):
                    if existing_gram[j : j + len(gram)] == gram:
                        covered = True
                        break
            if covered:
                break
        if not covered:
            maximal[gram] = pids
    return maximal


def _validate_parameter_diversity(
    items: list[LLMNarrativeParameterItem],
    expected_params: dict[str, dict[str, Any]],
) -> tuple[list[str], dict[str, list[str]]]:
    """Detect template locking, matching opening 4-grams, and over-repeated 3+ word phrases."""
    errors: list[str] = []
    feedback_by_param: dict[str, list[str]] = {}

    ordered_items = [item for item in items if item.parameter in expected_params]

    # 5e(1): No pair may share the exact same first 4 words.
    first4_groups: dict[tuple[str, ...], list[str]] = {}
    for item in ordered_items:
        f4 = _opening_four_words(item.point)
        if len(f4) == 4:
            first4_groups.setdefault(f4, []).append(item.parameter)
    for f4, pids in first4_groups.items():
        if len(pids) >= 2:
            phrase = " ".join(f4)
            errors.append(
                f"Opening 4-word collision ({phrase!r}) across parameters {pids}."
            )
            for pid in pids[1:]:
                feedback_by_param.setdefault(pid, []).append(
                    f"Do not start your opening with {phrase!r}; another parameter already uses those first four words."
                )

    # 5e(2): No more than 2 points share the same sentence count AND Sentence-1 skeleton after param name.
    skel_groups: dict[tuple[int, tuple[str, ...]], list[str]] = {}
    for item in ordered_items:
        sent_count = len(_split_sentences(item.point))
        display_name = (expected_params.get(item.parameter) or {}).get("display_name")
        skeleton = _sentence1_opening_skeleton(item.point, item.parameter, display_name)
        if sent_count > 0 and skeleton:
            skel_groups.setdefault((sent_count, skeleton), []).append(item.parameter)
    for (sent_count, skeleton), pids in skel_groups.items():
        if len(pids) > 2:
            skel_str = " ".join(skeleton)
            errors.append(
                f"{len(pids)} parameters share sentence count {sent_count} and "
                f"Sentence-1 opening skeleton {skel_str!r}: {pids}."
            )
            for pid in pids[2:]:
                feedback_by_param.setdefault(pid, []).append(
                    f"Vary your structure: avoid having {sent_count} sentences AND "
                    f"Sentence-1 opening skeleton ({skel_str!r}) matching multiple other parameters."
                )

    # 5f: No single phrase of 3+ words may appear in more than 3 points.
    maximal_grams = _maximal_shared_ngrams(
        {item.parameter: item.point for item in ordered_items},
        min_count=4,
        max_n=8,
    )

    for gram, pids in maximal_grams.items():
        phrase = " ".join(gram)
        errors.append(
            f"Repeated 3+ word phrase {phrase!r} appears in {len(pids)} parameters ({pids})."
        )
        for pid in pids[3:]:
            feedback_by_param.setdefault(pid, []).append(
                f"Do not reuse the phrase {phrase!r}; express that idea with fresh everyday wording."
            )

    return errors, feedback_by_param


def _validate_llm_narrative(
    narrative: LLMNarrativeOutput,
    llm_context: dict[str, Any],
    compact_context: dict[str, Any],
) -> list[str]:
    """Validate LLM narrative completeness, values, percentages, dates, and safety."""
    errors: list[str] = []

    expected_params = {
        entry["parameter"]: entry
        for entry in llm_context.get("parameter_analysis") or []
        if isinstance(entry, dict)
        and entry.get("parameter")
        and (entry.get("total_readings") or 0) > 0
    }
    compact_params_by_id = {
        entry["parameter"]: entry
        for entry in compact_context.get("parameters") or []
        if isinstance(entry, dict) and entry.get("parameter")
    }
    actual_param_ids = [item.parameter for item in narrative.parameter_explanations]
    if len(actual_param_ids) != len(set(actual_param_ids)):
        errors.append("Duplicate parameters returned in `parameter_explanations`.")
    missing_params = sorted(set(expected_params) - set(actual_param_ids))
    extra_params = sorted(set(actual_param_ids) - set(expected_params))
    if missing_params:
        errors.append(f"Missing parameters in `parameter_explanations`: {missing_params}.")
    if extra_params:
        errors.append(f"Unexpected parameters in `parameter_explanations`: {extra_params}.")

    for item in narrative.parameter_explanations:
        source = expected_params.get(item.parameter)
        if not source:
            continue
        errors.extend(
            _validate_single_parameter_narrative(
                item,
                source,
                compact_params_by_id.get(item.parameter),
            )
        )

    overview = LLMOverviewNarrativeOutput(
        headline=narrative.headline,
        overall_overview=narrative.overall_overview,
        combined_finding_explanations=narrative.combined_finding_explanations,
        questions_for_doctor=narrative.questions_for_doctor,
    )
    errors.extend(_validate_overview_narrative(overview, llm_context, compact_context))

    return errors


def _validate_summary_content(
    parsed: HybridSummaryContent,
    llm_context: dict[str, Any],
) -> list[str]:
    """Validate final merged HybridSummaryContent against original analytical context."""
    errors: list[str] = []

    expected_latest_date = (llm_context.get("analysis_period") or {}).get(
        "latest_report_date"
    )
    if expected_latest_date and parsed.latest_report_date != expected_latest_date:
        errors.append(
            f"latest_report_date must be {expected_latest_date!r}, "
            f"got {parsed.latest_report_date!r}."
        )

    param_entries = llm_context.get("parameter_analysis") or []
    param_by_id = {
        entry["parameter"]: entry
        for entry in param_entries
        if isinstance(entry, dict) and entry.get("parameter")
    }
    expected_normal = {
        entry["parameter"]
        for entry in param_entries
        if isinstance(entry, dict)
        and (entry.get("total_readings") or 0) > 0
        and entry.get("requires_attention") is False
    }
    expected_focus = {
        entry["parameter"]
        for entry in param_entries
        if isinstance(entry, dict)
        and (entry.get("total_readings") or 0) > 0
        and entry.get("requires_attention") is not False
    }

    actual_normal = [item.parameter for item in parsed.normal]
    actual_focus = [item.parameter for item in parsed.need_focus]
    if len(actual_normal) != len(set(actual_normal)):
        errors.append("Duplicate parameters found in `normal`.")
    if len(actual_focus) != len(set(actual_focus)):
        errors.append("Duplicate parameters found in `need_focus`.")
    overlap = set(actual_normal) & set(actual_focus)
    if overlap:
        errors.append(f"Parameters appear in both sections: {sorted(overlap)}.")
    if set(actual_normal) != expected_normal:
        errors.append(
            f"`normal` parameters must be {sorted(expected_normal)}, "
            f"got {sorted(set(actual_normal))}."
        )
    if set(actual_focus) != expected_focus:
        errors.append(
            f"`need_focus` parameters must be {sorted(expected_focus)}, "
            f"got {sorted(set(actual_focus))}."
        )

    for item in [*parsed.normal, *parsed.need_focus]:
        source = param_by_id.get(item.parameter)
        if not source:
            continue
        expected_class = source.get("current_classification")
        if (
            expected_class
            and item.current_classification
            and item.current_classification.strip().casefold()
            != str(expected_class).strip().casefold()
        ):
            errors.append(
                f"Classification mismatch for {item.parameter}: expected "
                f"{expected_class!r}, got {item.current_classification!r}."
            )
        param_errors = _validate_single_parameter_narrative(
            LLMNarrativeParameterItem(
                parameter=item.parameter,
                point=item.point,
                ratio_context_note=item.ratio_context_note,
            ),
            source,
        )
        errors.extend(param_errors)


    analysis_period = llm_context.get("analysis_period") or {}
    total_reports = analysis_period.get("total_reports") or analysis_period.get("reports_analyzed")
    if (
        isinstance(total_reports, int) and total_reports > 0
        and not _count_mentioned_in_text(total_reports, parsed.overall_overview)
    ):
        errors.append(
            f"overall_overview: must mention the number of analyzed reports ({total_reports})."
        )
    start_date = analysis_period.get("start_date")
    end_date = analysis_period.get("latest_report_date") or analysis_period.get("end_date")
    span_years = {
        d[:4] for d in (start_date, end_date) if isinstance(d, str) and len(d) >= 4
    }
    if start_date and not _date_mentioned_in_text(start_date, parsed.overall_overview, span_years):
        errors.append(f"overall_overview: must include start date ({start_date}).")
    if end_date and not _date_mentioned_in_text(end_date, parsed.overall_overview, span_years):
        errors.append(f"overall_overview: must include latest report date ({end_date}).")
    overview_lower = parsed.overall_overview.casefold()
    for term in _OVERVIEW_BOILERPLATE_TERMS:
        if re.search(rf"\b{re.escape(term)}\b", overview_lower) or (term == "test data" and "test data" in overview_lower):
            errors.append(
                f"overall_overview: must not contain testing/verification boilerplate ({term!r})."
            )

    sources_text = " ".join(parsed.reference_sources)
    for ref in llm_context.get("reference_sources") or []:
        if not isinstance(ref, dict):
            continue
        for key in ("url", "alternate_url"):
            url = ref.get(key)
            if url and url not in sources_text:
                errors.append(f"Reference URL missing or altered: {url}")

    compact_groups = _group_combined_findings(llm_context)
    if (
        any(g["latest_evaluation_status"] == "matched" for g in compact_groups)
        and not parsed.combined_findings.latest_report_findings
    ):
        errors.append("latest_report_findings cannot be empty when latest rules matched.")
    if (
        any(g["finding_category"] == "persistent" for g in compact_groups)
        and not parsed.combined_findings.persistent_findings
    ):
        errors.append("persistent_findings cannot be empty when persistent findings exist.")
    if (
        any(g["finding_category"] == "earlier_resolved" for g in compact_groups)
        and not parsed.combined_findings.earlier_resolved_findings
    ):
        errors.append(
            "earlier_resolved_findings cannot be empty when earlier resolved findings exist."
        )

    text_fields = [
        parsed.headline,
        parsed.overall_overview,
        parsed.disclaimer,
        *parsed.combined_findings.latest_report_findings,
        *parsed.combined_findings.earlier_resolved_findings,
        *parsed.combined_findings.persistent_findings,
        *parsed.data_gaps_and_limitations,
        *parsed.questions_for_doctor,
        *(item.point for item in [*parsed.normal, *parsed.need_focus]),
    ]
    for text in text_fields:
        if "**" in text or "```" in text:
            errors.append(
                "Explanation fields must contain plain text without Markdown formatting (`**` or code fences)."
            )
            break

    narrative_fields = [
        parsed.headline,
        parsed.overall_overview,
        *parsed.combined_findings.latest_report_findings,
        *parsed.combined_findings.earlier_resolved_findings,
        *parsed.combined_findings.persistent_findings,
        *(item.point for item in [*parsed.normal, *parsed.need_focus]),
    ]
    for text in narrative_fields:
        lowered = text.casefold()
        hit = next((phrase for phrase in _ROBOTIC_PHRASES if phrase in lowered), None)
        if hit:
            errors.append(
                f"Narrative must avoid robotic/software phrasing ({hit!r}) and explain in natural English."
            )
            break

    try:
        serialized = json.dumps(
            parsed.model_dump(mode="json"),
            ensure_ascii=False,
            allow_nan=False,
        )
        HybridSummaryContent.model_validate_json(serialized)
    except (TypeError, ValueError, ValidationError) as exc:
        errors.append(f"JSON serialization/schema validation failed: {exc}")

    return errors


def _client() -> AsyncOpenAI:
    api_key = os.getenv("OPENAI_API_KEY")
    if not api_key:
        raise HTTPException(
            status_code=503,
            detail="OPENAI_API_KEY is not configured.",
        )
    return AsyncOpenAI(
        api_key=api_key,
        timeout=float(OPENAI_SUMMARY_TIMEOUT),
        max_retries=0,
    )


def _build_summary_response(
    *,
    summary_status: str,
    analysis_status: str,
    analysis_mode: str | None,
    is_synthetic: bool | None,
    ready_synthetic: bool,
    ready_patient: bool,
    model_used: str | None,
    warnings: list[str],
    limitations: list[str],
    blocked_reason: str | None,
    summary: HybridSummaryContent | None,
) -> HybridSummaryResponse:
    return HybridSummaryResponse(
        summary_status=summary_status,
        analysis_status=analysis_status,
        analysis_mode=analysis_mode,
        is_synthetic=is_synthetic,
        ready_for_synthetic_llm_test=ready_synthetic,
        ready_for_patient_facing_llm=ready_patient,
        model_used=model_used,
        warnings=warnings,
        limitations=limitations,
        blocked_reason=blocked_reason,
        summary=summary,
    )


def _blocked_summary_response(
    analysis_report: dict[str, Any],
    *,
    summary_status: str,
    reason: str,
) -> HybridSummaryResponse:
    llm_context = analysis_report.get("llm_context") or {}
    quality = analysis_report.get("data_quality") or {}
    return _build_summary_response(
        summary_status=summary_status,
        analysis_status=analysis_report.get("analysis_status", "blocked"),
        analysis_mode=analysis_report.get("analysis_mode"),
        is_synthetic=analysis_report.get("is_synthetic"),
        ready_synthetic=llm_context.get("ready_for_synthetic_llm_test") is True,
        ready_patient=llm_context.get("ready_for_patient_facing_llm") is True,
        model_used=None,
        warnings=list(llm_context.get("warnings") or quality.get("warnings") or []),
        limitations=list(
            llm_context.get("limitations") or quality.get("limitations") or []
        ),
        blocked_reason=reason,
        summary=None,
    )


def _build_parse_request_kwargs(
    *,
    system_prompt: str,
    user_content: str,
    text_format: type[Any],
    request_overrides: dict[str, Any] | None = None,
) -> dict[str, Any]:
    kwargs: dict[str, Any] = {
        "model": SUMMARY_MODEL,
        "input": [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": user_content},
        ],
        "text_format": text_format,
    }
    overrides = request_overrides or {}
    verbosity = overrides.get("verbosity", SUMMARY_VERBOSITY)
    reasoning_effort = overrides.get("reasoning_effort", SUMMARY_REASONING_EFFORT)
    temperature = overrides.get("temperature", SUMMARY_TEMPERATURE)
    if verbosity is not None:
        kwargs["text"] = {"verbosity": verbosity}
    if reasoning_effort is not None:
        kwargs["reasoning"] = {"effort": reasoning_effort}
    if temperature is not None:
        kwargs["temperature"] = temperature
    return kwargs


def _extract_usage_metrics(response: Any) -> dict[str, int]:
    usage = getattr(response, "usage", None)
    if usage is None:
        return {"input_tokens": 0, "cached_tokens": 0, "output_tokens": 0, "reasoning_tokens": 0, "total_tokens": 0}
    in_details = getattr(usage, "input_tokens_details", None)
    out_details = getattr(usage, "output_tokens_details", None)
    return {
        "input_tokens": int(getattr(usage, "input_tokens", 0) or 0),
        "cached_tokens": int(getattr(in_details, "cached_tokens", 0) or 0),
        "output_tokens": int(getattr(usage, "output_tokens", 0) or 0),
        "reasoning_tokens": int(getattr(out_details, "reasoning_tokens", 0) or 0),
        "total_tokens": int(getattr(usage, "total_tokens", 0) or 0),
    }


def _safe_raw_response_snapshot(response: Any) -> dict[str, Any]:
    parsed = getattr(response, "output_parsed", None)
    return {
        "response_id": getattr(response, "id", None),
        "model": getattr(response, "model", None),
        "status": getattr(response, "status", None),
        "usage": _extract_usage_metrics(response),
        "output_text": getattr(response, "output_text", None),
        "output_parsed": parsed.model_dump(mode="json") if hasattr(parsed, "model_dump") else None,
    }


async def _parse_with_semaphore(
    *,
    client: AsyncOpenAI,
    semaphore: asyncio.Semaphore,
    call_label: str,
    system_prompt: str,
    user_content: str,
    text_format: type[Any],
    attempt: int,
    request_overrides: dict[str, Any] | None = None,
    call_records: list[dict[str, Any]] | None = None,
) -> Any:
    request_kwargs = _build_parse_request_kwargs(
        system_prompt=system_prompt,
        user_content=user_content,
        text_format=text_format,
        request_overrides=request_overrides,
    )
    async with semaphore:
        started = time.perf_counter()
        try:
            response = await parse_with_retry(
                client, budget=OPENAI_SUMMARY_TIMEOUT, first_timeout=55, **request_kwargs,
            )
        except HTTPException:
            raise
        except (TimeoutError, APITimeoutError) as exc:
            logger.warning(
                "HYBRID_SUMMARY_TIMEOUT model=%s call=%s attempt=%s",
                SUMMARY_MODEL,
                call_label,
                attempt,
            )
            raise HTTPException(
                status_code=504,
                detail="Summary generation timed out. Please try again.",
            ) from exc
        except Exception as exc:
            logger.exception(
                "HYBRID_SUMMARY_FAILED model=%s call=%s attempt=%s",
                SUMMARY_MODEL,
                call_label,
                attempt,
            )
            raise HTTPException(
                status_code=502,
                detail="Unable to generate the laboratory summary.",
            ) from exc
        elapsed = round(time.perf_counter() - started, 3)

    if call_records is not None:
        call_records.append(
            {
                "call_label": call_label,
                "attempt": attempt,
                "elapsed_seconds": elapsed,
                "text_format": text_format.__name__,
                "raw_response": _safe_raw_response_snapshot(response),
                "validation_errors": [],
            }
        )
    return response


async def _generate_single_parameter(
    *,
    client: AsyncOpenAI,
    semaphore: asyncio.Semaphore,
    param_id: str,
    param_compact: dict[str, Any],
    source: dict[str, Any],
    param_input_json: str,
    initial_feedback: list[str] | None = None,
    starting_attempt: int = 1,
    max_attempts: int = MAX_SUMMARY_ATTEMPTS,
    request_overrides: dict[str, Any] | None = None,
    call_records: list[dict[str, Any]] | None = None,
) -> tuple[LLMNarrativeParameterItem, int]:
    """Generate and validate one parameter narrative with bounded retries."""
    last_errors = list(initial_feedback or [])
    for attempt in range(starting_attempt, max_attempts + 1):
        user_content = (
            f"Explain the `{param_id}` laboratory result in natural, calm everyday "
            "English for a patient or caregiver using `LLMNarrativeParameterItem`:\n\n"
            f"{param_input_json}"
        )
        if last_errors:
            user_content += (
                "\n\nYour previous draft failed validation with these issues. "
                "Rewrite completely while copying `parameter` verbatim as "
                f"`{param_id}` and keeping all numbers, percentages, chronological dates, "
                "and directions strictly accurate:\n- "
                + "\n- ".join(last_errors)
            )

        response = await _parse_with_semaphore(
            client=client,
            semaphore=semaphore,
            call_label=f"parameter:{param_id}",
            system_prompt=BASE_SUMMARY_INSTRUCTIONS,
            user_content=user_content,
            text_format=LLMNarrativeParameterItem,
            attempt=attempt,
            request_overrides=request_overrides,
            call_records=call_records,
        )
        parsed = getattr(response, "output_parsed", None)
        if parsed is None:
            errs = [f"{param_id}: model returned empty structured output."]
        elif parsed.parameter != param_id:
            errs = [
                f"{param_id}: returned unexpected parameter ID {parsed.parameter!r}; must match {param_id!r} verbatim."
            ]
        else:
            errs = _validate_single_parameter_narrative(parsed, source, param_compact)

        if not errs:
            return parsed, attempt

        last_errors = errs
        if call_records:
            call_records[-1]["validation_errors"] = list(errs)
        logger.warning(
            "HYBRID_SUMMARY_PARAM_RETRY model=%s param=%s attempt=%s errors=%s",
            SUMMARY_MODEL,
            param_id,
            attempt,
            errs,
        )

    raise HTTPException(
        status_code=502,
        detail="Generated summary failed validation: " + "; ".join(last_errors),
    )


async def _generate_overview(
    *,
    client: AsyncOpenAI,
    semaphore: asyncio.Semaphore,
    llm_context: dict[str, Any],
    compact_context: dict[str, Any],
    overview_input_json: str,
    request_overrides: dict[str, Any] | None = None,
    call_records: list[dict[str, Any]] | None = None,
) -> tuple[LLMOverviewNarrativeOutput, int]:
    """Generate and validate headline, overview, combined findings, and questions."""
    last_errors: list[str] = []
    for attempt in range(1, MAX_SUMMARY_ATTEMPTS + 1):
        user_content = (
            "Write the overall overview, combined findings explanations, and practical "
            "doctor questions in natural everyday English using `LLMOverviewNarrativeOutput`:\n\n"
            f"{overview_input_json}"
        )
        if last_errors:
            user_content += (
                "\n\nYour previous draft failed validation with these issues. "
                "Fix every issue while copying each `finding_id` verbatim and keeping "
                "exact calendar dates (with year), report count, date span, and "
                "severity distinctions accurate:\n- "
                + "\n- ".join(last_errors)
            )

        response = await _parse_with_semaphore(
            client=client,
            semaphore=semaphore,
            call_label="overview",
            system_prompt=OVERVIEW_SUMMARY_INSTRUCTIONS,
            user_content=user_content,
            text_format=LLMOverviewNarrativeOutput,
            attempt=attempt,
            request_overrides=request_overrides,
            call_records=call_records,
        )
        parsed = getattr(response, "output_parsed", None)
        if parsed is None:
            errs = ["overview: model returned empty structured output."]
        else:
            errs = _validate_overview_narrative(parsed, llm_context, compact_context)

        if not errs:
            return parsed, attempt

        last_errors = errs
        if call_records:
            call_records[-1]["validation_errors"] = list(errs)
        logger.warning(
            "HYBRID_SUMMARY_OVERVIEW_RETRY model=%s attempt=%s errors=%s",
            SUMMARY_MODEL,
            attempt,
            errs,
        )

    raise HTTPException(
        status_code=502,
        detail="Generated summary failed validation: " + "; ".join(last_errors),
    )


def _prompt_json(data):
    return json.dumps(data, ensure_ascii=False, allow_nan=False, separators=(",", ":"))


async def _generate_parameter_batch(
    entries, sources, inputs, *, client, semaphore, request_overrides, call_records,
):
    """Check every item against its own source. Repair only missing or invalid items."""
    kwargs = {
        "client": client, "semaphore": semaphore, "request_overrides": request_overrides,
        "call_records": call_records,
    }
    ids = [entry["parameter"] for entry in entries]
    if len(ids) == 1:
        pid = ids[0]
        return [await _generate_single_parameter(
            param_id=pid, param_compact=entries[0], source=sources[pid],
            param_input_json=_prompt_json(inputs[pid]), **kwargs,
        )]

    response = await _parse_with_semaphore(
        call_label="parameters:" + ",".join(ids),
        system_prompt=BASE_SUMMARY_INSTRUCTIONS,
        user_content=_prompt_json({"parameters": entries}),
        text_format=LLMParameterBatch, attempt=1, **kwargs,
    )
    batch = getattr(response, "output_parsed", None)
    items = batch.items if batch else []
    results = []
    repairs = []
    for entry in entries:
        pid = entry["parameter"]
        matches = [item for item in items if item.parameter == pid]
        if len(matches) != 1:
            errors = [f"Missing or duplicate parameter. Return only {pid}."]
        else:
            errors = _validate_single_parameter_narrative(matches[0], sources[pid], entry)
        if errors:
            if call_records:
                call_records[-1]["validation_errors"].extend(errors)
            repairs.append(_generate_single_parameter(
                param_id=pid, param_compact=entry, source=sources[pid],
                param_input_json=_prompt_json(inputs[pid]), initial_feedback=errors,
                starting_attempt=2, **kwargs,
            ))
        else:
            results.append((matches[0], 1))
    if repairs:
        results.extend(await _gather_calls(*repairs))
    return results


async def _gather_calls(*calls):
    """Cancel unfinished siblings on failure before closing the shared client."""
    tasks = [asyncio.create_task(call) for call in calls]
    try:
        return await asyncio.gather(*tasks)
    except BaseException:
        for task in tasks:
            if not task.done():
                task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)
        raise


async def _call_summary_llm(*args, **kwargs) -> HybridSummaryContent:
    # Keep the entire retry budget within the app's 180 second timeout.
    try:
        return await asyncio.wait_for(_generate_summary(*args, **kwargs), timeout=150)
    except TimeoutError as exc:
        raise HTTPException(504, "Summary generation timed out. Please try again.") from exc


async def _generate_summary(
    llm_context: dict[str, Any],
    *,
    request_overrides: dict[str, Any] | None = None,
    metrics_out: dict[str, Any] | None = None,
) -> HybridSummaryContent:
    pipeline_started = time.perf_counter()
    compact_context = build_summary_llm_context(llm_context)
    param_entries = compact_context.get("parameters") or []
    param_sources = {
        entry["parameter"]: entry
        for entry in llm_context.get("parameter_analysis") or []
        if isinstance(entry, dict) and entry.get("parameter") and (entry.get("total_readings") or 0) > 0
    }

    param_inputs: dict[str, dict[str, Any]] = {}
    for param_compact in param_entries:
        pid = param_compact["parameter"]
        p_in = build_parameter_llm_input(compact_context, param_compact)
        param_inputs[pid] = p_in


    overview_input = build_overview_llm_input(compact_context)
    overview_input_json = _prompt_json(overview_input)

    logger.info(
        "HYBRID_SUMMARY_STARTED model=%s parameters=%s",
        SUMMARY_MODEL,
        len(param_entries),
    )

    call_records = [] if metrics_out is not None else None
    semaphore = asyncio.Semaphore(MAX_SUMMARY_CONCURRENCY)

    try:
        async with _client() as client:
            param_tasks = [
                _generate_parameter_batch(
                    param_entries[i:i + SUMMARY_BATCH_SIZE], param_sources, param_inputs,
                    client=client, semaphore=semaphore,
                    request_overrides=request_overrides, call_records=call_records,
                )
                for i in range(0, len(param_entries), SUMMARY_BATCH_SIZE)
            ]
            overview_task = _generate_overview(
                client=client,
                semaphore=semaphore,
                llm_context=llm_context,
                compact_context=compact_context,
                overview_input_json=overview_input_json,
                request_overrides=request_overrides,
                call_records=call_records,
            )
            results = await _gather_calls(*param_tasks, overview_task)
            param_results_list = [item for batch in results[:-1] for item in batch]
            overview_result, _overview_attempts = results[-1]

            results_by_param = {item.parameter: item for item, _ in param_results_list}

        ordered_items = [
            results_by_param[p["parameter"]]
            for p in param_entries
            if p["parameter"] in results_by_param
        ]
        # Shared wording is diagnostic only. Never regenerate verified facts for style.
        if metrics_out is not None:
            metrics_out["style_warnings"], _ = _validate_parameter_diversity(
                ordered_items, param_sources
            )
        narrative = LLMNarrativeOutput(
            headline=overview_result.headline,
            overall_overview=overview_result.overall_overview,
            parameter_explanations=ordered_items,
            combined_finding_explanations=overview_result.combined_finding_explanations,
            questions_for_doctor=overview_result.questions_for_doctor,
        )
        merged = _assemble_summary_content(narrative, llm_context, compact_context)
        merged_errors = _validate_summary_content(merged, llm_context)
        if merged_errors:
            raise HTTPException(
                status_code=502,
                detail="Generated summary failed validation: " + "; ".join(merged_errors),
            )
        return merged
    finally:
        total_wall = round(time.perf_counter() - pipeline_started, 3)
        if metrics_out is not None:
            totals = {
                "input_tokens": sum(c["raw_response"]["usage"]["input_tokens"] for c in call_records),
                "cached_tokens": sum(c["raw_response"]["usage"]["cached_tokens"] for c in call_records),
                "output_tokens": sum(c["raw_response"]["usage"]["output_tokens"] for c in call_records),
                "reasoning_tokens": sum(c["raw_response"]["usage"]["reasoning_tokens"] for c in call_records),
                "total_tokens": sum(c["raw_response"]["usage"]["total_tokens"] for c in call_records),
            }
            metrics_out.update(
                {
                    "model": SUMMARY_MODEL,
                    "request_overrides": dict(request_overrides or {}),
                    "total_wall_clock_seconds": total_wall,
                    "total_calls": len(call_records),
                    "retries": sum(1 for c in call_records if c["attempt"] > 1),
                    "usage_totals": totals,
                    "compact_context": compact_context,
                    "parameter_inputs": param_inputs,
                    "overview_input": overview_input,
                    "calls": call_records,
                }
            )


def get_configured_summary_output_path(
    filename: str = "final_summary_report.json",
) -> Path:
    """Resolve the summary output file path using engine/config/settings.yaml."""
    settings = load_yaml(data_loader.SETTINGS_PATH)
    output_dir = data_loader.ROOT / settings["output"]["directory"]
    return output_dir / filename


def save_summary_output(
    summary_response: HybridSummaryResponse,
    destination: Path | None = None,
) -> Path:
    """Validate and write a HybridSummaryResponse JSON file in strict UTF-8."""
    target = destination or get_configured_summary_output_path()
    serialized = json.dumps(
        summary_response.model_dump(mode="json"),
        ensure_ascii=False,
        indent=2,
        allow_nan=False,
    ) + "\n"
    HybridSummaryResponse.model_validate_json(serialized)
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(serialized, encoding="utf-8")
    return target


async def summarize_llm_context(
    llm_context: dict[str, Any],
    *,
    request_overrides: dict[str, Any] | None = None,
    metrics_out: dict[str, Any] | None = None,
) -> HybridSummaryResponse:
    """Summarize a pre-built llm_context object directly when its gates allow it."""
    if not isinstance(llm_context, dict) or not llm_context:
        raise HTTPException(
            status_code=422,
            detail="A non-empty llm_context JSON object is required.",
        )

    ready_synthetic = llm_context.get("ready_for_synthetic_llm_test") is True
    ready_patient = llm_context.get("ready_for_patient_facing_llm") is True
    is_synthetic = llm_context.get("is_synthetic")

    if not (ready_synthetic or ready_patient):
        return _build_summary_response(
            summary_status="blocked",
            analysis_status="blocked",
            analysis_mode="synthetic_poc" if is_synthetic is True else "standard",
            is_synthetic=is_synthetic if isinstance(is_synthetic, bool) else None,
            ready_synthetic=ready_synthetic,
            ready_patient=ready_patient,
            model_used=None,
            warnings=list(llm_context.get("warnings") or []),
            limitations=list(llm_context.get("limitations") or []),
            blocked_reason=(
                "Analytical findings are not verified/ready for LLM summarization."
            ),
            summary=None,
        )

    merged_summary = await _call_summary_llm(
        llm_context,
        request_overrides=request_overrides,
        metrics_out=metrics_out,
    )
    summary_status = (
        "completed"
        if ready_patient and is_synthetic is not True
        else "synthetic_test_only"
    )
    return _build_summary_response(
        summary_status=summary_status,
        analysis_status="completed",
        analysis_mode="synthetic_poc" if is_synthetic is True else "standard",
        is_synthetic=is_synthetic if isinstance(is_synthetic, bool) else None,
        ready_synthetic=ready_synthetic,
        ready_patient=ready_patient,
        model_used=SUMMARY_MODEL,
        warnings=list(llm_context.get("warnings") or []),
        limitations=list(llm_context.get("limitations") or []),
        blocked_reason=None,
        summary=merged_summary,
    )


async def generate_hybrid_summary(
    analysis_report: dict[str, Any],
    *,
    request_overrides: dict[str, Any] | None = None,
    metrics_out: dict[str, Any] | None = None,
) -> HybridSummaryResponse:
    """Summarize an analytical engine output strictly from its gated llm_context."""
    analysis_status = analysis_report.get("analysis_status", "blocked")
    if analysis_status == "not_configured":
        return _blocked_summary_response(
            analysis_report,
            summary_status="not_configured",
            reason="Requested analysis type is not configured.",
        )

    llm_context = analysis_report.get("llm_context") or {}
    ready_synthetic = llm_context.get("ready_for_synthetic_llm_test") is True
    ready_patient = llm_context.get("ready_for_patient_facing_llm") is True

    if analysis_status in ("blocked", "invalid") or not (
        ready_synthetic or ready_patient
    ):
        return _blocked_summary_response(
            analysis_report,
            summary_status="blocked",
            reason=(
                "Analytical findings are not verified/ready for LLM summarization."
            ),
        )

    merged_summary = await _call_summary_llm(
        llm_context,
        request_overrides=request_overrides,
        metrics_out=metrics_out,
    )
    summary_status = (
        "completed"
        if ready_patient and analysis_report.get("is_synthetic") is not True
        else "synthetic_test_only"
    )
    return _build_summary_response(
        summary_status=summary_status,
        analysis_status=analysis_status,
        analysis_mode=analysis_report.get("analysis_mode"),
        is_synthetic=analysis_report.get("is_synthetic"),
        ready_synthetic=ready_synthetic,
        ready_patient=ready_patient,
        model_used=SUMMARY_MODEL,
        warnings=list(llm_context.get("warnings") or []),
        limitations=list(llm_context.get("limitations") or []),
        blocked_reason=None,
        summary=merged_summary,
    )


# Process-local, bounded reuse only after fresh ownership and engine checks.
_summary_cache = OrderedDict()
_pending_summaries = {}


async def _patient_summary(report, scope):
    context = report.get("llm_context") or {}
    if report.get("analysis_status") not in ("completed", "partial") or not (
        context.get("ready_for_synthetic_llm_test") is True
        or context.get("ready_for_patient_facing_llm") is True
    ):
        return await generate_hybrid_summary(report)

    digest = hashlib.sha256(json.dumps(
        report, sort_keys=True, separators=(",", ":"), allow_nan=False,
    ).encode()).digest()
    key = (scope, SUMMARY_MODEL, digest)
    cached = _summary_cache.get(key)
    if cached and cached[0] > time.monotonic():
        return cached[1]
    loop = asyncio.get_running_loop()
    pending_key = (loop, key)

    def expire():
        cached = _summary_cache.get(key)
        if cached and cached[0] <= time.monotonic():
            _summary_cache.pop(key, None)

    async def generate():
        try:
            result = await generate_hybrid_summary(report)
            if result.summary is not None:
                _summary_cache[key] = (time.monotonic() + 300, result)
                loop.call_later(300, expire)
                _summary_cache.move_to_end(key)
                if len(_summary_cache) > 64:
                    _summary_cache.popitem(last=False)
            return result
        finally:
            _pending_summaries.pop(pending_key, None)

    if pending_key not in _pending_summaries:
        _pending_summaries[pending_key] = asyncio.create_task(generate())
    return await asyncio.shield(_pending_summaries[pending_key])


async def summarize_patient_history(
    db: Session,
    current_user_id: int,
    patient_profile_id: UUID,
    start_date: date | None = None,
    end_date: date | None = None,
    analysis_type: str | None = None,
    poc: bool = False,
    include_analysis: bool = False,
) -> HybridSummaryResponse:
    """Run hybrid analysis on DB-backed patient history and summarize via LLM."""
    analysis_report = await run_in_threadpool(
        run_patient_hybrid_analysis,
        db=db,
        current_user_id=current_user_id,
        patient_profile_id=patient_profile_id,
        start_date=start_date,
        end_date=end_date,
        analysis_type=analysis_type,
        poc=poc,
    )
    if db is not None:
        await run_in_threadpool(db.close)
    scope = (current_user_id, patient_profile_id, start_date, end_date, analysis_type, poc)
    result = await _patient_summary(analysis_report, scope)
    if not include_analysis:
        return result
    fields = ("analysis_status", "analysis_mode", "is_synthetic", "analysis_context",
              "overall_summary", "parameter_analysis", "data_quality")
    return HybridSummaryWithAnalysis(
        **result.model_dump(), analysis={k: analysis_report[k] for k in fields if k in analysis_report},
    )


async def summarize_consolidated_payload(
    payload: dict[str, Any],
    *,
    analysis_type: str | None = None,
    poc: bool = False,
    request_overrides: dict[str, Any] | None = None,
    metrics_out: dict[str, Any] | None = None,
) -> HybridSummaryResponse:
    """Run hybrid analysis on consolidated AWS JSON and summarize via LLM."""
    analysis_report = await run_in_threadpool(
        analyze_consolidated_payload,
        payload,
        analysis_type=analysis_type,
        poc=poc,
    )
    return await generate_hybrid_summary(
        analysis_report,
        request_overrides=request_overrides,
        metrics_out=metrics_out,
    )
