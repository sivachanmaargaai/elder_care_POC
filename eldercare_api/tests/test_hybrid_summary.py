import asyncio
import json
from datetime import UTC, datetime
from pathlib import Path
from types import SimpleNamespace
from uuid import uuid4

from fastapi.testclient import TestClient

from core.dependencies import get_current_user
from database import get_db
from engine.hybrid_analysis import analyze_reports
from main import app
from schemas.hybrid_summary import (
    CombinedFindingsSummary,
    HybridSummaryContent,
    HybridSummaryResponse,
    LLMCombinedFindingExplanation,
    LLMNarrativeOutput,
    LLMNarrativeParameterItem,
    LLMOverviewNarrativeOutput,
    LLMParameterBatch,
    ParameterSummaryPoint,
)
from services import hybrid_analysis as hybrid_analysis_service
from services import hybrid_summary as hybrid_summary_service

FIXTURE_PATH = (
    Path(__file__).resolve().parents[1]
    / "engine"
    / "data"
    / "input"
    / "aws_output2_json.json"
)
FINAL_REPORT_PATH = (
    Path(__file__).resolve().parents[1]
    / "engine"
    / "data"
    / "output"
    / "final_analytical_report.json"
)
AUDIT_SAMPLE_REPORT_PATH = (
    Path(__file__).resolve().parents[2]
    / "audit_output"
    / "engine_output_sample.json"
)


def _load_synthetic_analytical_report() -> dict:
    if FINAL_REPORT_PATH.is_file():
        return json.loads(FINAL_REPORT_PATH.read_text(encoding="utf-8"))
    if AUDIT_SAMPLE_REPORT_PATH.is_file():
        return json.loads(AUDIT_SAMPLE_REPORT_PATH.read_text(encoding="utf-8"))
    payload = json.loads(FIXTURE_PATH.read_text(encoding="utf-8"))
    return analyze_reports(payload, poc=True)


def _fake_user():
    return SimpleNamespace(
        id=1,
        full_name="Test User",
        email="test@example.com",
        phone_number="+919000000001",
        is_active=True,
        created_at=datetime.now(UTC),
    )


def _override_auth_and_db():
    app.dependency_overrides[get_current_user] = _fake_user
    app.dependency_overrides[get_db] = lambda: None


def _extract_json_from_user_msg(content: str) -> dict:
    idx = content.find("{")
    if idx < 0:
        return {}
    end = content.rfind("}")
    if end < idx:
        return {}
    return json.loads(content[idx : end + 1])


def _point(
    parameter: str,
    display_name: str,
    latest_value: str,
    previous_value: str | None,
    first_value: str | None,
    reference_range: str | None,
    current_classification: str,
    change_summary: str,
    overall_change_summary: str | None,
    point: str,
    ratio_context_note: str | None = None,
) -> ParameterSummaryPoint:
    return ParameterSummaryPoint(
        parameter=parameter,
        display_name=display_name,
        latest_report_date="2026-12-02",
        latest_value=latest_value,
        previous_value=previous_value,
        first_value=first_value,
        change_summary=change_summary,
        overall_change_summary=overall_change_summary,
        reference_range=reference_range,
        current_classification=current_classification,
        point=point,
        ratio_context_note=ratio_context_note,
    )


def _diverse_param_items() -> list[LLMNarrativeParameterItem]:
    """Return 7 varied, naturally written parameter narratives passing every validator."""
    return [
        LLMNarrativeParameterItem(
            parameter="total_cholesterol",
            point=(
                "Total cholesterol looks at all the cholesterol moving through your bloodstream, "
                "and it is now in a healthier place at 190 mg/dL below the 200 mg/dL cutoff. "
                "After fluctuating from 252 mg/dL on October 5 to 218 mg/dL on November 20, "
                "that December 2 figure marks a 12.84% recent decline and a 24.60% overall drop."
            ),
        ),
        LLMNarrativeParameterItem(
            parameter="ldl_cholesterol",
            point=(
                "Bad cholesterol (LDL) sits at 112 mg/dL now, meaning it still needs focus because "
                "it tops the 100 mg/dL cutoff even though it is no longer in the high tier. "
                "The trajectory bounced around after starting at 177 mg/dL, yet stepping down "
                "from 143 mg/dL by 21.68% lately gives you a 36.72% overall reduction."
            ),
        ),
        LLMNarrativeParameterItem(
            parameter="hdl_cholesterol",
            point=(
                "Good news on protective HDL cholesterol: climbing to 55 mg/dL puts it safely at "
                "or above the 40 mg/dL target floor. Back on October 5 it began at 36 mg/dL, dipped "
                "a bit along the road, and rose from 48 mg/dL on November 20—up 14.58% recently and 52.78% overall."
            ),
        ),
        LLMNarrativeParameterItem(
            parameter="triglycerides",
            point=(
                "Triglycerides, a common fat carried in blood, settled at 115 mg/dL, clearing "
                "the under-150 mg/dL boundary. Although intermediate values swung higher and lower "
                "between 210 mg/dL initially and 135 mg/dL on the prior check, recent numbers eased "
                "14.81% for a 45.24% cumulative decrease."
            ),
        ),
        LLMNarrativeParameterItem(
            parameter="non_hdl_cholesterol",
            point=(
                "Because non-HDL combines every atherogenic lipoprotein aside from HDL, keeping watch "
                "on 135 mg/dL matters while it rests above the 130 mg/dL limit. Still, moving down 20.59% "
                "after the 170 mg/dL test and 37.5% below the initial 216 mg/dL check shows meaningful progress."
            ),
        ),
        LLMNarrativeParameterItem(
            parameter="total_cholesterol_hdl_ratio",
            point=(
                "Dividing total cholesterol by HDL yields a ratio of 3.5 today, meeting the under-5 "
                "benchmark after shifting unevenly over earlier panels. Compared with 4.5 last time "
                "and 7.0 at baseline, the latest figure represents a 22.22% dip and an overall 50% fall."
            ),
            ratio_context_note=(
                "This dimensionless ratio reflects only its laboratory category and cannot "
                "determine overall heart health on its own."
            ),
        ),
        LLMNarrativeParameterItem(
            parameter="ldl_hdl_ratio",
            point=(
                "Comparing bad to good cholesterol puts the LDL-to-HDL ratio comfortably beneath 2.28 "
                "at 2.0 on December 2. Earlier swings aside, falling from 4.9 originally and 3.0 previously "
                "works out to a 33.33% recent drop and a 59.18% overall reduction."
            ),
            ratio_context_note=(
                "A favorable LDL-to-HDL ratio describes just this measurement pair and does not "
                "evaluate overall cardiovascular risk by itself."
            ),
        ),
    ]


def _sample_overview_narrative() -> LLMOverviewNarrativeOutput:
    return LLMOverviewNarrativeOutput(
        headline="Cholesterol results improved across six reports, though LDL and non-HDL remain above desired cutoffs.",
        overall_overview=(
            "Across the six reports collected between October 5 and December 2, 2026, most cholesterol "
            "markers shifted in a favorable direction. Total cholesterol, HDL cholesterol, triglycerides, "
            "and both lipid ratios now sit within their expected laboratory ranges. Only LDL cholesterol "
            "and non-HDL cholesterol remain outside their desirable cutoffs, even after substantial improvement."
        ),
        combined_finding_explanations=[
            LLMCombinedFindingExplanation(
                finding_id="LIPID_COMBINED_001",
                historical_explanation=(
                    "On October 5, 2026, November 2, 2026, and November 10, 2026, total cholesterol "
                    "and LDL were both high together before total cholesterol entered its desirable band."
                ),
            ),
            LLMCombinedFindingExplanation(
                finding_id="LIPID_COMBINED_002",
                historical_explanation=(
                    "LDL and triglycerides were both high on October 5, 2026 and November 2, 2026, "
                    "and on November 10, 2026 LDL remained high while triglycerides were borderline high; "
                    "triglycerides have since returned to normal."
                ),
            ),
            LLMCombinedFindingExplanation(
                finding_id="LIPID_COMBINED_003",
                historical_explanation=(
                    "Low HDL occurred alongside high triglycerides on October 5, 2026 and November 2, 2026, "
                    "and both markers were within expected ranges on December 2, 2026."
                ),
            ),
            LLMCombinedFindingExplanation(
                finding_id="LIPID_COMBINED_004",
                historical_explanation=(
                    "Non-HDL was high while the TC/HDL ratio exceeded its reference range on October 5, "
                    "October 19, November 2, and November 10, 2026; by December 2, 2026 the ratio entered normal range."
                ),
            ),
            LLMCombinedFindingExplanation(
                finding_id="LIPID_COMBINED_005",
                latest_explanation=(
                    "On December 2, 2026, both LDL cholesterol (112 mg/dL) and non-HDL cholesterol (135 mg/dL) "
                    "are in the Above Desirable tier above their cutoffs."
                ),
                historical_explanation=(
                    "LDL and non-HDL were both flagged together on October 5, 2026 (both high), October 19, 2026 "
                    "(borderline high LDL and high non-HDL), November 2, 2026 (both high), November 10, 2026 "
                    "(both high), November 20, 2026 (both borderline high), and remain above desirable limits on December 2, 2026."
                ),
            ),
        ],
        questions_for_doctor=[
            "What personal targets make the most sense for my LDL and non-HDL levels given my overall health?",
            "When should I plan my next follow-up lipid panel?",
        ],
    )


def _sample_llm_narrative() -> LLMNarrativeOutput:
    ov = _sample_overview_narrative()
    return LLMNarrativeOutput(
        headline=ov.headline,
        overall_overview=ov.overall_overview,
        parameter_explanations=_diverse_param_items(),
        combined_finding_explanations=ov.combined_finding_explanations,
        questions_for_doctor=ov.questions_for_doctor,
    )


def _sample_summary_content() -> HybridSummaryContent:
    nar = _sample_llm_narrative()
    by_p = {item.parameter: item for item in nar.parameter_explanations}
    return HybridSummaryContent(
        latest_report_date="2026-12-02",
        headline=nar.headline,
        overall_overview=nar.overall_overview,
        normal=[
            _point(
                "total_cholesterol",
                "Total Cholesterol",
                "190 mg/dL",
                "218 mg/dL",
                "252 mg/dL",
                "<200 mg/dL",
                "Desirable",
                "-28 mg/dL (-12.84%) since the previous report",
                "-62 mg/dL (-24.6%) from the first reading",
                by_p["total_cholesterol"].point,
            ),
            _point(
                "hdl_cholesterol",
                "HDL Cholesterol",
                "55 mg/dL",
                "48 mg/dL",
                "36 mg/dL",
                ">=40 mg/dL",
                "Acceptable",
                "+7 mg/dL (+14.58%) since the previous report",
                "+19 mg/dL (+52.78%) from the first reading",
                by_p["hdl_cholesterol"].point,
            ),
            _point(
                "triglycerides",
                "Triglycerides",
                "115 mg/dL",
                "135 mg/dL",
                "210 mg/dL",
                "<150 mg/dL",
                "Normal",
                "-20 mg/dL (-14.81%) since the previous report",
                "-95 mg/dL (-45.24%) from the first reading",
                by_p["triglycerides"].point,
            ),
            _point(
                "total_cholesterol_hdl_ratio",
                "TC/HDL Ratio",
                "3.5",
                "4.5",
                "7.0",
                "<5 Ratio",
                "Within Reference Range",
                "-1.0 (-22.22%) since the previous report",
                "-3.5 (-50%) from the first reading",
                by_p["total_cholesterol_hdl_ratio"].point,
                ratio_context_note=by_p["total_cholesterol_hdl_ratio"].ratio_context_note,
            ),
            _point(
                "ldl_hdl_ratio",
                "LDL/HDL Ratio",
                "2.0",
                "3.0",
                "4.9",
                "<2.28 Ratio",
                "Below Average Risk",
                "-1.0 (-33.33%) since the previous report",
                "-2.9 (-59.18%) from the first reading",
                by_p["ldl_hdl_ratio"].point,
                ratio_context_note=by_p["ldl_hdl_ratio"].ratio_context_note,
            ),
        ],
        need_focus=[
            _point(
                "ldl_cholesterol",
                "LDL Cholesterol",
                "112 mg/dL",
                "143 mg/dL",
                "177 mg/dL",
                "<100 mg/dL",
                "Above Desirable",
                "-31 mg/dL (-21.68%) since the previous report",
                "-65 mg/dL (-36.72%) from the first reading",
                by_p["ldl_cholesterol"].point,
            ),
            _point(
                "non_hdl_cholesterol",
                "Non-HDL Cholesterol",
                "135 mg/dL",
                "170 mg/dL",
                "216 mg/dL",
                "<130 mg/dL",
                "Above Desirable",
                "-35 mg/dL (-20.59%) since the previous report",
                "-81 mg/dL (-37.5%) from the first reading",
                by_p["non_hdl_cholesterol"].point,
            ),
        ],
        combined_findings=CombinedFindingsSummary(
            latest_report_findings=[nar.combined_finding_explanations[4].latest_explanation or ""],
            earlier_resolved_findings=[
                c.historical_explanation or "" for c in nar.combined_finding_explanations[:4]
            ],
            persistent_findings=[nar.combined_finding_explanations[4].historical_explanation or ""],
        ),
        data_gaps_and_limitations=["All configured parameters had readings available; none were missing."],
        questions_for_doctor=nar.questions_for_doctor,
        reference_sources=[
            "Mayo Clinic Laboratories: https://www.mayocliniclabs.com/api/sitecore/testcatalog/TestCatalogSetupPDF?testid=616696",
            "Quest Diagnostics: https://testdirectory.questdiagnostics.com/test/test-detail/19543/lipid-panel-with-ratios?cc=MASTER&p=r",
            "Alternate Listing: https://testdirectory.questdiagnostics.com/test/test-detail/19543/?cc=TMP",
        ],
        disclaimer="Informational summary only.",
    )


class _SplitFakeClient:
    """AsyncOpenAI fake routing split per-parameter and overview calls while tracking concurrency."""

    def __init__(self, handler):
        self.handler = handler
        self.calls: list[dict] = []
        self.active = 0
        self.max_active = 0
        self.responses = self

    async def __aenter__(self):
        return self

    async def __aexit__(self, *_):
        pass

    async def parse(self, **kwargs):
        self.active += 1
        self.max_active = max(self.max_active, self.active)
        try:
            await asyncio.sleep(0.01)
            payload = _extract_json_from_user_msg(kwargs["input"][1]["content"])
            call_info = {
                "text_format": kwargs["text_format"],
                "system": kwargs["input"][0]["content"],
                "user": kwargs["input"][1]["content"],
                "payload": payload,
                "kwargs": kwargs,
            }
            self.calls.append(call_info)
            if kwargs["text_format"] is LLMParameterBatch:
                parsed = LLMParameterBatch(items=[
                    self.handler({**call_info, "text_format": LLMNarrativeParameterItem,
                                  "payload": entry}, len(self.calls))
                    for entry in reversed(payload["parameters"])
                ])
            else:
                parsed = self.handler(call_info, len(self.calls))
            return SimpleNamespace(
                id=f"resp_fake_{len(self.calls)}",
                model=kwargs.get("model"),
                status="completed",
                output_text=parsed.model_dump_json() if hasattr(parsed, "model_dump_json") else None,
                output_parsed=parsed,
                usage=SimpleNamespace(
                    input_tokens=100,
                    output_tokens=50,
                    total_tokens=150,
                    input_tokens_details=SimpleNamespace(cached_tokens=0),
                    output_tokens_details=SimpleNamespace(reasoning_tokens=10),
                ),
            )
        finally:
            self.active -= 1


def test_hybrid_summary_requires_auth():
    app.dependency_overrides.clear()
    client = TestClient(app)
    res = client.get(
        "/api/v1/patient-report-history/hybrid-summary",
        params={"patient_profile_id": str(uuid4())},
    )
    assert res.status_code == 401


def test_hybrid_summary_blocks_unready_analysis_without_calling_llm(monkeypatch):
    _override_auth_and_db()
    patient_id = uuid4()
    called = False

    def fail_if_called():
        nonlocal called
        called = True
        raise AssertionError("LLM client should not be called when blocked")

    monkeypatch.setattr(hybrid_summary_service, "_client", fail_if_called)
    monkeypatch.setattr(
        hybrid_analysis_service,
        "get_patient_report_history",
        lambda **_kwargs: {
            "patient_profile_id": patient_id,
            "patient_context": {
                "date_of_birth": "1960-01-01",
                "age_years": 66,
                "sex": "male",
            },
            "data_quality_summary": {"status": "no_data"},
            "total_reports": 0,
            "reports": [],
        },
    )
    try:
        client = TestClient(app)
        res = client.get(
            "/api/v1/patient-report-history/hybrid-summary",
            params={"patient_profile_id": str(patient_id)},
        )
        assert res.status_code == 200
        body = res.json()
        assert body["summary_status"] == "blocked"
        assert body["summary"] is None
        assert not called

        not_cfg = client.get(
            "/api/v1/patient-report-history/hybrid-summary",
            params={
                "patient_profile_id": str(patient_id),
                "analysis_type": "thyroid_panel",
            },
        )
        assert not_cfg.status_code == 200
        assert not_cfg.json()["summary_status"] == "not_configured"
        assert not called
    finally:
        app.dependency_overrides.clear()


def test_derive_story_focus_all_enums_and_higher_is_better():
    d = hybrid_summary_service.derive_story_focus
    assert d({"parameter": "total_cholesterol", "total_readings": 1, "previous_reading": None}) == "insufficient_history"
    assert d({"parameter": "total_cholesterol", "total_readings": 2, "previous_reading": None}) == "insufficient_history"
    assert d({"parameter": "total_cholesterol_hdl_ratio", "total_readings": 6, "previous_reading": 4.5}) == "ratio_summary"
    assert d({"parameter": "ldl_hdl_ratio", "total_readings": 3, "previous_reading": 3.0}) == "ratio_summary"
    assert (
        d(
            {
                "parameter": "hdl_cholesterol",
                "total_readings": 4,
                "previous_reading": 44,
                "requires_attention": False,
                "overall_direction": "Increasing",
                "direction_toward_preferred_range": "Increasing",
                "trend_interpretation": "Moved into the configured preferred range",
            }
        )
        == "protective_rise"
    )
    assert (
        d(
            {
                "parameter": "total_cholesterol",
                "total_readings": 6,
                "previous_reading": 218,
                "requires_attention": False,
                "first_classification": "High",
                "current_classification": "Desirable",
                "trend_interpretation": "Moved into the configured preferred range",
            }
        )
        == "moved_into_range"
    )
    assert (
        d(
            {
                "parameter": "ldl_cholesterol",
                "total_readings": 6,
                "previous_reading": 143,
                "requires_attention": True,
                "overall_direction": "Decreasing",
                "direction_toward_preferred_range": "Decreasing",
                "trend_interpretation": "Moved toward the configured preferred range and remains outside it",
            }
        )
        == "improved_still_outside_range"
    )
    assert (
        d(
            {
                "parameter": "ldl_cholesterol",
                "total_readings": 2,
                "previous_reading": 95,
                "requires_attention": True,
                "overall_direction": "Increasing",
                "direction_toward_preferred_range": "Decreasing",
                "trend_interpretation": "Moved outside the configured preferred range",
            }
        )
        == "worsened_outside_range"
    )
    assert (
        d(
            {
                "parameter": "total_cholesterol",
                "total_readings": 2,
                "previous_reading": 150,
                "requires_attention": False,
                "overall_direction": "Increasing",
                "direction_toward_preferred_range": "Decreasing",
                "trend_interpretation": "Increased and remains within the configured preferred range",
            }
        )
        == "worsened_toward_outside"
    )
    assert (
        d(
            {
                "parameter": "triglycerides",
                "total_readings": 3,
                "previous_reading": 110,
                "requires_attention": False,
                "overall_direction": "Stable",
                "direction_toward_preferred_range": "Decreasing",
                "trend_interpretation": "Remains in the same configured reference grouping",
            }
        )
        == "stable_within_range"
    )
    assert (
        d(
            {
                "parameter": "non_hdl_cholesterol",
                "total_readings": 3,
                "previous_reading": 160,
                "requires_attention": True,
                "overall_direction": "Stable",
                "direction_toward_preferred_range": "Decreasing",
                "trend_interpretation": "Remains in the same configured reference grouping",
            }
        )
        == "stable_outside_range"
    )
    assert (
        d(
            {
                "parameter": "custom_marker",
                "total_readings": 2,
                "previous_reading": 50,
                "requires_attention": None,
                "overall_direction": "Unavailable",
                "trend_interpretation": "Interpretation unavailable",
            }
        )
        == "neutral"
    )


def test_post_hybrid_summary_poc_splits_calls_merges_and_never_alters_text(monkeypatch):
    _override_auth_and_db()
    by_param = {item.parameter: item for item in _diverse_param_items()}
    overview = _sample_overview_narrative()

    def handler(call_info, _idx):
        if call_info["text_format"] is LLMNarrativeParameterItem:
            return by_param[call_info["payload"]["parameter"]]
        return overview

    fake_client = _SplitFakeClient(handler)
    monkeypatch.setattr(hybrid_summary_service, "_client", lambda: fake_client)
    try:
        client = TestClient(app)
        payload = json.loads(FIXTURE_PATH.read_text(encoding="utf-8"))
        res = client.post(
            "/api/v1/patient-report-history/hybrid-summary",
            params={"poc": "true"},
            json=payload,
        )
        assert res.status_code == 200
        body = res.json()
        assert body["summary_status"] == "synthetic_test_only"
        assert body["analysis_status"] == "completed"
        assert body["ready_for_synthetic_llm_test"] is True
        assert body["ready_for_patient_facing_llm"] is False
        assert body["model_used"] == hybrid_summary_service.SUMMARY_MODEL
        assert len(body["summary"]["normal"]) == 5
        assert len(body["summary"]["need_focus"]) == 2
        assert len(fake_client.calls) == 4  # 3 parameter batches + 1 overview
        assert 1 <= fake_client.max_active <= hybrid_summary_service.MAX_SUMMARY_CONCURRENCY

        param_calls = [c for c in fake_client.calls if c["text_format"] in (LLMParameterBatch, LLMNarrativeParameterItem)]
        overview_calls = [c for c in fake_client.calls if c["text_format"] is LLMOverviewNarrativeOutput]
        assert len(param_calls) == 3
        assert len(overview_calls) == 1
        entries = [(c, p) for c in param_calls for p in c["payload"].get("parameters", [c["payload"]])]
        assert sorted(p["parameter"] for c, p in entries) == sorted(by_param)
        for c, p in entries:
            assert "is_synthetic" not in c["user"]
            assert "ready_for_patient_facing_llm" not in c["user"]
            assert "story_focus" in p and "story_focus_meaning" in p
            assert "higher_is_better" in p
            assert p["higher_is_better"] is (p["parameter"] == "hdl_cholesterol")
            keys = list(p.keys())
            assert keys.index("first") < keys.index("previous") < keys.index("latest")
            dates = [row["date"] for row in p["history_timeline"]]
            assert dates == sorted(dates)
            assert payload["patient_profile_id"] not in c["user"]
            assert payload["reports"][0]["report_id"] not in c["user"]

        ov_payload = overview_calls[0]["payload"]
        assert ov_payload["analysis_period"]["total_reports"] == 6
        assert ov_payload["analysis_period"]["first_report_date"] == "2026-10-05"
        assert ov_payload["analysis_period"]["latest_report_date"] == "2026-12-02"
        assert len(ov_payload["parameter_statuses"]) == 7
        assert "is_synthetic" not in overview_calls[0]["user"]

        # Verify Python never altered any raw LLM text field.
        merged_items = {
            item["parameter"]: item
            for item in body["summary"]["normal"] + body["summary"]["need_focus"]
        }
        for pid, raw_item in by_param.items():
            assert merged_items[pid]["point"] == raw_item.point
            assert merged_items[pid]["ratio_context_note"] == raw_item.ratio_context_note
        assert body["summary"]["headline"] == overview.headline
        assert body["summary"]["overall_overview"] == overview.overall_overview
        assert body["summary"]["questions_for_doctor"] == overview.questions_for_doctor
    finally:
        app.dependency_overrides.clear()


def test_bounded_retry_repairs_only_invalid_parameter_and_rejects_persistent_errors(monkeypatch):
    _override_auth_and_db()
    llm_context = _load_synthetic_analytical_report()["llm_context"]
    by_param = {item.parameter: item for item in _diverse_param_items()}
    overview = _sample_overview_narrative()

    tc_attempts = 0
    ldl_attempts = 0
    seen_tc_retry_prompts: list[str] = []

    def recover_handler(call_info, _idx):
        nonlocal tc_attempts, ldl_attempts
        if call_info["text_format"] is LLMOverviewNarrativeOutput:
            return overview
        pid = call_info["payload"]["parameter"]
        if pid == "total_cholesterol":
            tc_attempts += 1
            seen_tc_retry_prompts.append(call_info["user"])
            if tc_attempts == 1:
                return LLMNarrativeParameterItem(
                    parameter="total_cholesterol",
                    point="**Total cholesterol** improved from 252 mg/dL without listing percentages.",
                )
            return by_param["total_cholesterol"]
        if pid == "ldl_cholesterol":
            ldl_attempts += 1
        return by_param[pid]

    fake_client = _SplitFakeClient(recover_handler)
    monkeypatch.setattr(hybrid_summary_service, "_client", lambda: fake_client)
    try:
        client = TestClient(app)
        res = client.post(
            "/api/v1/patient-report-history/hybrid-summary/from-context",
            json=llm_context,
        )
        assert res.status_code == 200
        assert tc_attempts == 2
        assert ldl_attempts == 1
        # Other clean parameters ran only once!
        assert len(fake_client.calls) == 5
        assert "12.84%" in seen_tc_retry_prompts[1]

        # Persistent failure across MAX_SUMMARY_ATTEMPTS fails with 502.
        def always_bad_handler(call_info, _idx):
            if call_info["text_format"] is LLMOverviewNarrativeOutput:
                return overview
            pid = call_info["payload"]["parameter"]
            if pid == "total_cholesterol":
                return LLMNarrativeParameterItem(
                    parameter="total_cholesterol",
                    point="Invalid text without numbers or percentages.",
                )
            return by_param[pid]

        monkeypatch.setattr(
            hybrid_summary_service, "_client", lambda: _SplitFakeClient(always_bad_handler)
        )
        fail_res = client.post(
            "/api/v1/patient-report-history/hybrid-summary/from-context",
            json=llm_context,
        )
        assert fail_res.status_code == 502
        assert "failed validation" in fail_res.json()["detail"]

        # Wrong/unexpected parameter identifier returned by parameter call triggers retry/502.
        def unexpected_id_handler(call_info, _idx):
            if call_info["text_format"] is LLMOverviewNarrativeOutput:
                return overview
            pid = call_info["payload"]["parameter"]
            if pid == "hdl_cholesterol":
                return LLMNarrativeParameterItem(
                    parameter="wrong_parameter_id",
                    point=by_param["hdl_cholesterol"].point,
                )
            return by_param[pid]

        monkeypatch.setattr(
            hybrid_summary_service, "_client", lambda: _SplitFakeClient(unexpected_id_handler)
        )
        wrong_id_res = client.post(
            "/api/v1/patient-report-history/hybrid-summary/from-context",
            json=llm_context,
        )
        assert wrong_id_res.status_code == 502
        assert "unexpected parameter" in wrong_id_res.json()["detail"].casefold()
    finally:
        app.dependency_overrides.clear()


def test_partial_single_report_history_validation_and_save_output(tmp_path):
    partial_input = {
        "schema_version": "1.0",
        "analysis_type": "lipid_profile",
        "patient_profile_id": "partial-test",
        "patient_context": {"date_of_birth": "1980-04-06", "age_years": 46, "sex": "female"},
        "total_reports": 1,
        "is_synthetic": False,
        "data_quality": {"status": "ready", "clinical_analysis_allowed": True},
        "reports": [
            {
                "report_id": "r-1",
                "sample_collection_date": "2026-11-15",
                "specimen": "Serum",
                "fasting_status": "fasting",
                "quality": {
                    "clinical_analysis_allowed": True,
                    "source_verified": True,
                    "date_verified": True,
                    "patient_identity_verified": True,
                    "trend_analysis_allowed": True,
                },
                "parameters": [
                    {
                        "parameter": "total_cholesterol",
                        "value": 185,
                        "unit": "mg/dL",
                        "technical_validation_passed": True,
                        "standardization_review_status": "approved",
                        "review_status": "approved",
                    },
                    {
                        "parameter": "ldl_cholesterol",
                        "value": 120,
                        "unit": "mg/dL",
                        "technical_validation_passed": True,
                        "standardization_review_status": "approved",
                        "review_status": "approved",
                    },
                ],
            }
        ],
    }
    analysis = analyze_reports(partial_input)
    partial_ctx = {
        "purpose": "future_patient_friendly_summary_testing",
        "is_synthetic": False,
        "ready_for_synthetic_llm_test": False,
        "ready_for_patient_facing_llm": True,
        "analysis_period": {**analysis["analysis_context"], "latest_report_date": "2026-11-15"},
        "parameter_analysis": analysis["parameter_analysis"],
        "combined_abnormalities": analysis["combined_abnormalities"],
        "reference_sources": analysis["reference_sources"],
    }
    partial_summary = HybridSummaryContent(
        latest_report_date="2026-11-15",
        headline="Partial lipid summary for November 15, 2026",
        overall_overview="One report on November 15, 2026 with two available parameters was reviewed.",
        normal=[
            _point(
                "total_cholesterol",
                "Total Cholesterol",
                "185 mg/dL",
                None,
                "185 mg/dL",
                "<200 mg/dL",
                "Desirable",
                "Only one reading available; no previous reading to compare.",
                None,
                "Total cholesterol checks overall blood cholesterol and sits at 185 mg/dL on November 15, below the 200 mg/dL limit.",
            )
        ],
        need_focus=[
            _point(
                "ldl_cholesterol",
                "LDL Cholesterol",
                "120 mg/dL",
                None,
                "120 mg/dL",
                "<100 mg/dL",
                "Above Desirable",
                "Only one reading available; no previous reading to compare.",
                None,
                "At 120 mg/dL on November 15, bad LDL cholesterol stays above the 100 mg/dL cutoff.",
            )
        ],
        combined_findings=CombinedFindingsSummary(),
        data_gaps_and_limitations=["Five lipid parameters were missing from this report."],
        questions_for_doctor=["Should a full lipid panel be repeated later?"],
        reference_sources=[
            "Mayo Clinic Laboratories: https://www.mayocliniclabs.com/api/sitecore/testcatalog/TestCatalogSetupPDF?testid=616696",
            "Quest Diagnostics: https://testdirectory.questdiagnostics.com/test/test-detail/19543/lipid-panel-with-ratios?cc=MASTER&p=r",
            "Alternate: https://testdirectory.questdiagnostics.com/test/test-detail/19543/?cc=TMP",
        ],
        disclaimer="Informational summary only.",
    )
    assert hybrid_summary_service._validate_summary_content(partial_summary, partial_ctx) == []

    wrapped = HybridSummaryResponse(
        summary_status="completed",
        analysis_status="partial",
        analysis_mode="standard",
        is_synthetic=False,
        ready_for_synthetic_llm_test=False,
        ready_for_patient_facing_llm=True,
        model_used=hybrid_summary_service.SUMMARY_MODEL,
        summary=partial_summary,
    )
    out_file = hybrid_summary_service.save_summary_output(
        wrapped, destination=tmp_path / "final_summary_report.json"
    )
    assert out_file.is_file()
    reloaded = HybridSummaryResponse.model_validate_json(out_file.read_text(encoding="utf-8"))
    assert reloaded.summary.latest_report_date == "2026-11-15"


def test_post_hybrid_summary_handles_missing_api_key_and_timeout(monkeypatch):
    _override_auth_and_db()
    payload = json.loads(FIXTURE_PATH.read_text(encoding="utf-8"))

    monkeypatch.delenv("OPENAI_API_KEY", raising=False)
    try:
        client = TestClient(app)
        no_key_res = client.post(
            "/api/v1/patient-report-history/hybrid-summary",
            params={"poc": "true"},
            json=payload,
        )
        assert no_key_res.status_code == 503

        class TimeoutResponses:
            async def parse(self, **_kwargs):
                raise TimeoutError()

        class TimeoutClient:
            def __init__(self):
                self.responses = TimeoutResponses()

            async def __aenter__(self):
                return self

            async def __aexit__(self, *_):
                pass

        monkeypatch.setattr(hybrid_summary_service, "_client", lambda: TimeoutClient())
        timeout_res = client.post(
            "/api/v1/patient-report-history/hybrid-summary",
            params={"poc": "true"},
            json=payload,
        )
        assert timeout_res.status_code == 504
    finally:
        app.dependency_overrides.clear()


def test_compact_context_chronological_no_synthetic_flags_and_grouped_findings():
    llm_context = json.loads(json.dumps(_load_synthetic_analytical_report()["llm_context"]))
    # Reverse input readings order to verify build_summary_llm_context re-orders chronologically.
    llm_context["parameter_analysis"][0]["historical_readings"] = list(
        reversed(llm_context["parameter_analysis"][0]["historical_readings"])
    )
    compact = hybrid_summary_service.build_summary_llm_context(llm_context)

    raw_size = len(json.dumps(llm_context))
    compact_size = len(json.dumps(compact))
    assert compact_size < raw_size * 0.4
    for forbidden in ("is_synthetic", "ready_for_patient_facing_llm", "purpose", "warnings", "limitations"):
        assert forbidden not in compact

    assert compact["analysis_period"]["first_report_date"] == "2026-10-05"
    assert compact["analysis_period"]["latest_report_date"] == "2026-12-02"
    tc = next(p for p in compact["parameters"] if p["parameter"] == "total_cholesterol")
    assert tc["first"]["date"] == "2026-10-05"
    assert tc["previous"]["date"] == "2026-11-20"
    assert tc["latest"]["date"] == "2026-12-02"
    assert [r["date"] for r in tc["history_timeline"]] == sorted(
        r["date"] for r in tc["history_timeline"]
    )

    findings = {item["finding_id"]: item for item in compact["combined_findings"]}
    assert set(findings.keys()) == {
        "LIPID_COMBINED_001",
        "LIPID_COMBINED_002",
        "LIPID_COMBINED_003",
        "LIPID_COMBINED_004",
        "LIPID_COMBINED_005",
    }
    assert findings["LIPID_COMBINED_005"]["finding_category"] == "persistent"
    assert findings["LIPID_COMBINED_001"]["historical_matched_dates"] == [
        "2026-10-05",
        "2026-11-02",
        "2026-11-10",
    ]
    assert findings["LIPID_COMBINED_005"]["historical_matched_dates"] == [
        "2026-10-05",
        "2026-10-19",
        "2026-11-02",
        "2026-11-10",
        "2026-11-20",
    ]

    uncertain_ctx = json.loads(json.dumps(llm_context))
    uncertain_ctx["combined_abnormalities"]["latest_report"] = [
        {
            "rule_id": "LIPID_COMBINED_001",
            "status": "not_evaluable",
            "parameters": ["total_cholesterol", "ldl_cholesterol"],
        }
    ]
    uncertain_compact = hybrid_summary_service.build_summary_llm_context(uncertain_ctx)
    uncertain_by_id = {
        item["finding_id"]: item for item in uncertain_compact["combined_findings"]
    }
    assert (
        uncertain_by_id["LIPID_COMBINED_001"]["finding_category"]
        == "uncertain_not_evaluable"
    )


def test_value_percent_date_reference_severity_and_overview_validators():
    llm_context = _load_synthetic_analytical_report()["llm_context"]
    compact = hybrid_summary_service.build_summary_llm_context(llm_context)
    base = _sample_llm_narrative()

    # Pass: bare 50 / 50.0 / 50% accepted when direction & limit & values match.
    bare50 = base.model_copy(deep=True)
    bare50.parameter_explanations[5].point = (
        "Dividing total cholesterol by HDL fell to 3.5 today under the 5 cutoff, down 22.22 from 4.5 "
        "and down 50.0 from 7.0 after early ups and downs."
    )
    assert hybrid_summary_service._validate_llm_narrative(bare50, llm_context, compact) == []
    bare50_int = base.model_copy(deep=True)
    bare50_int.parameter_explanations[5].point = (
        "Dividing total cholesterol by HDL fell to 3.5 today under the 5 cutoff, down 22.22% from 4.5 "
        "and down 50 from 7.0 after early ups and downs."
    )
    assert hybrid_summary_service._validate_llm_narrative(bare50_int, llm_context, compact) == []

    # Fail: missing, duplicate, and unexpected parameter identifiers rejected.
    missing_param = base.model_copy(deep=True)
    missing_param.parameter_explanations = missing_param.parameter_explanations[:-1]
    assert any(
        "Missing parameters" in err
        for err in hybrid_summary_service._validate_llm_narrative(missing_param, llm_context, compact)
    )
    dup_param = base.model_copy(deep=True)
    dup_param.parameter_explanations.append(dup_param.parameter_explanations[0].model_copy(deep=True))
    assert any(
        "Duplicate parameters" in err
        for err in hybrid_summary_service._validate_llm_narrative(dup_param, llm_context, compact)
    )
    extra_param = base.model_copy(deep=True)
    extra_param.parameter_explanations.append(
        LLMNarrativeParameterItem(parameter="unexpected_marker", point="Some extra marker text.")
    )
    assert any(
        "Unexpected parameters" in err
        for err in hybrid_summary_service._validate_llm_narrative(extra_param, llm_context, compact)
    )

    # Pass: sentence-ending period on limit/value ("below 5.", "of 4.9.", "of 2.28."),
    # "moving up and down" after negative percentages, cross-sentence timeline + prior recap,
    # and explicit contrast ("rather than High").
    real_cases = base.model_copy(deep=True)
    real_cases.parameter_explanations[5].point = (
        "This ratio moved from 7.0 on October 5 to 4.5 on November 20 and 3.5 on December 2; "
        "the reference limit is below 5. Compared with November 20, it has fallen 22.22% recently "
        "and 50% overall, despite moving up and down between checks."
    )
    real_cases.parameter_explanations[6].point = (
        "Comparing LDL to HDL puts it at 2.0, below the reference limit of 2.28. "
        "It fell 33.33% from 3.0 previously and dropped 59.18% from the baseline 4.9."
    )
    real_cases.combined_finding_explanations[4].latest_explanation = (
        "On December 2, 2026, LDL Cholesterol was 112 mg/dL and Non-HDL Cholesterol was 135 mg/dL; "
        "both were classified as Above Desirable, rather than High."
    )
    assert hybrid_summary_service._validate_llm_narrative(real_cases, llm_context, compact) == []

    # Fail: date "December 2" must NOT satisfy reading 2.0 when 2.0 is missing.
    spoof_date = base.model_copy(deep=True)
    spoof_date.parameter_explanations[6].point = (
        "Comparing LDL and HDL on December 2 places the ratio beneath 2.28, falling 33.33% from 3.0 "
        "and 59.18% overall from 4.9."
    )
    spoof_errs = hybrid_summary_service._validate_llm_narrative(spoof_date, llm_context, compact)
    assert any("latest reading (2.0)" in err for err in spoof_errs)

    # Fail: reversed chronological dates in point (Oct 5 -> Dec 2 -> Nov 20).
    rev_dates = base.model_copy(deep=True)
    rev_dates.parameter_explanations[0].point = (
        "Total cholesterol started at 252 mg/dL on October 5, hit 190 mg/dL on December 2 below 200 mg/dL, "
        "and stood at 218 mg/dL on November 20, dropping 12.84% recently and 24.6% overall after ups and downs."
    )
    rev_errs = hybrid_summary_service._validate_llm_narrative(rev_dates, llm_context, compact)
    assert any("chronological order" in err for err in rev_errs)

    # Fail: non-reading fake date in point.
    fake_date = base.model_copy(deep=True)
    fake_date.parameter_explanations[0].point = (
        "Total cholesterol reached 190 mg/dL on October 30 under the 200 mg/dL cutoff, down 12.84% from 218 mg/dL "
        "and 24.6% lower than 252 mg/dL."
    )
    fake_errs = hybrid_summary_service._validate_llm_narrative(fake_date, llm_context, compact)
    assert any("not a reading date" in err for err in fake_errs)

    # Fail: missing reference limit or wrong % direction.
    missing_ref_dir = base.model_copy(deep=True)
    missing_ref_dir.parameter_explanations[1].point = (
        "LDL bad cholesterol climbed by 21.68% from 143 mg/dL to 112 mg/dL and fell 36.72% from 177 mg/dL."
    )
    mrd_errs = hybrid_summary_service._validate_llm_narrative(missing_ref_dir, llm_context, compact)
    assert any("reference limit number (100)" in err for err in mrd_errs)
    assert any("inconsistent decrease direction" in err for err in mrd_errs)

    # Fail: ratio mentions mg/dL.
    ratio_unit = base.model_copy(deep=True)
    ratio_unit.parameter_explanations[5].point += " Note 3.5 mg/dL is unitless."
    assert any(
        "must not include mg/dL" in err
        for err in hybrid_summary_service._validate_llm_narrative(ratio_unit, llm_context, compact)
    )

    # Fail: calling Above Desirable current reading "high" in point or overview.
    sev_point = base.model_copy(deep=True)
    sev_point.parameter_explanations[4].point = (
        "Non-HDL stays high at 135 mg/dL above the 130 mg/dL limit, down 20.59% from 170 mg/dL "
        "and down 37.5% from 216 mg/dL."
    )
    assert any(
        "not 'High'" in err
        for err in hybrid_summary_service._validate_llm_narrative(sev_point, llm_context, compact)
    )

    # Fail: overview leaks synthetic / omits dates / omits report count.
    bad_ov = base.model_copy(deep=True)
    bad_ov.overall_overview = (
        "These synthetic software test data results look better overall across five tests."
    )
    ov_errs = hybrid_summary_service._validate_llm_narrative(bad_ov, llm_context, compact)
    assert any("boilerplate ('synthetic')" in err for err in ov_errs)
    assert any("boilerplate ('software')" in err for err in ov_errs)
    assert any("analyzed reports (6)" in err for err in ov_errs)
    assert any("2026-10-05" in err for err in ov_errs)

    # Fail: combined finding flattens Borderline High into high or omits historical date.
    bad_cf = base.model_copy(deep=True)
    bad_cf.combined_finding_explanations[1].historical_explanation = (
        "LDL cholesterol and triglycerides were both high on October 5, 2026, November 2, 2026, "
        "and November 10, 2026."
    )
    bad_cf.combined_finding_explanations[4].latest_explanation = (
        "On December 2, 2026, both LDL and non-HDL cholesterol are high."
    )
    cf_errs = hybrid_summary_service._validate_llm_narrative(bad_cf, llm_context, compact)
    assert any("LIPID_COMBINED_002" in err and "Borderline High" in err for err in cf_errs)
    assert any("LIPID_COMBINED_005" in err and "exact classifications" in err for err in cf_errs)

    # Fail: reject copied prompt style example sentences & verify zero dataset numbers in examples.
    dataset_numbers = {"190", "218", "252", "112", "143", "177", "115", "135", "210", "170", "216", "200", "100", "150", "130", "12.84", "24.6", "21.68", "36.72"}
    examples_blob = " ".join(s for _, s in hybrid_summary_service.PROMPT_STYLE_EXAMPLES)
    for num in dataset_numbers:
        assert num not in examples_blob
    copied_ex = base.model_copy(deep=True)
    copied_ex.parameter_explanations[3].point = (
        hybrid_summary_service.PROMPT_STYLE_EXAMPLE_SENTENCES[0]
        + " Final triglycerides dropped 14.81% from 135 mg/dL to 115 mg/dL and 45.24% below 210 mg/dL, within 150 mg/dL."
    )
    assert any(
        "prompt style examples" in err
        for err in hybrid_summary_service._validate_llm_narrative(copied_ex, llm_context, compact)
    )


def test_diversity_and_repetition_validator_catches_seven_identical_templates():
    llm_context = _load_synthetic_analytical_report()["llm_context"]
    compact = hybrid_summary_service.build_summary_llm_context(llm_context)
    by_compact = {p["parameter"]: p for p in compact["parameters"]}

    # Simulate S3-style 7-out-of-7 identical 4-sentence template + overused phrases.
    templated = _sample_llm_narrative().model_copy(deep=True)
    templated.parameter_explanations = [
        LLMNarrativeParameterItem(
            parameter="total_cholesterol",
            point=(
                "Total cholesterol was 252 mg/dL on October 5, 190 mg/dL on December 2, and 218 mg/dL on November 20. "
                "The general reference limit is below 200 mg/dL, so the result sits in range. "
                "It decreased 12.84% since the previous reading and 24.6% since the first. "
                "It varied overall."
            ),
        ),
        LLMNarrativeParameterItem(
            parameter="ldl_cholesterol",
            point=(
                "LDL cholesterol was 177 mg/dL on October 5, 112 mg/dL on December 2, and 143 mg/dL on November 20. "
                "The general reference limit is below 100 mg/dL, remaining above cutoff. "
                "It decreased 21.68% since the previous reading and 36.72% since the first. "
                "It varied overall."
            ),
        ),
        LLMNarrativeParameterItem(
            parameter="hdl_cholesterol",
            point=(
                "HDL cholesterol was 36 mg/dL on October 5, 55 mg/dL on December 2, and 48 mg/dL on November 20. "
                "The general reference limit is 40 mg/dL or higher. "
                "It increased 14.58% since the previous reading and 52.78% since the first. "
                "It rose overall."
            ),
        ),
        LLMNarrativeParameterItem(
            parameter="triglycerides",
            point=(
                "Triglycerides were 210 mg/dL on October 5, 115 mg/dL on December 2, and 135 mg/dL on November 20. "
                "The general reference limit is below 150 mg/dL, sitting inside range. "
                "It decreased 14.81% since the previous reading and 45.24% since the first. "
                "It varied overall."
            ),
        ),
        LLMNarrativeParameterItem(
            parameter="non_hdl_cholesterol",
            point=(
                "Non-HDL cholesterol was 216 mg/dL on October 5, 135 mg/dL on December 2, and 170 mg/dL on November 20. "
                "The general reference limit is below 130 mg/dL, still above cutoff. "
                "It decreased 20.59% since the previous reading and 37.5% since the first. "
                "It varied overall."
            ),
        ),
        LLMNarrativeParameterItem(
            parameter="total_cholesterol_hdl_ratio",
            point=(
                "Your cholesterol ratio was 7.0 on October 5, 3.5 on December 2, and 4.5 on November 20. "
                "The general reference limit is below 5. "
                "It decreased 22.22% since the previous reading and 50% since the first. "
                "It varied overall."
            ),
            ratio_context_note="Ratio alone does not determine overall heart health.",
        ),
        LLMNarrativeParameterItem(
            parameter="ldl_hdl_ratio",
            point=(
                "Your cholesterol ratio was 4.9 on October 5, 2.0 on December 2, and 3.0 on November 20. "
                "The general reference limit is below 2.28. "
                "It decreased 33.33% since the previous reading and 59.18% since the first. "
                "It varied overall."
            ),
            ratio_context_note="Ratio alone does not determine overall heart health.",
        ),
    ]
    div_errors, fb = hybrid_summary_service._validate_parameter_diversity(
        templated.parameter_explanations, by_compact
    )
    assert any("Sentence-1 opening skeleton" in e for e in div_errors)
    assert any("since the previous reading" in e for e in div_errors)
    assert any("Opening 4-word collision" in e for e in div_errors)
    assert "ldl_hdl_ratio" in fb
    assert len(fb) >= 3


def test_validator_rejects_robotic_software_wording():
    llm_context = _load_synthetic_analytical_report()["llm_context"]
    robotic = _sample_summary_content().model_copy(deep=True)
    robotic.combined_findings.earlier_resolved_findings = [
        "The earlier combination was not matched in the latest report."
    ]
    errors = hybrid_summary_service._validate_summary_content(robotic, llm_context)
    assert any("robotic/software phrasing" in err for err in errors)


def test_regression_worsening_stable_zero_baseline_and_missing_parameters():
    two_report_input = {
        "schema_version": "1.0",
        "analysis_type": "lipid_profile",
        "patient_profile_id": "regression-test",
        "patient_context": {"date_of_birth": "1958-03-10", "age_years": 68, "sex": "female"},
        "total_reports": 2,
        "is_synthetic": False,
        "data_quality": {"status": "ready", "clinical_analysis_allowed": True},
        "reports": [
            {
                "report_id": "r-1",
                "sample_collection_date": "2026-10-01",
                "specimen": "Serum",
                "fasting_status": "fasting",
                "quality": {
                    "clinical_analysis_allowed": True,
                    "source_verified": True,
                    "date_verified": True,
                    "patient_identity_verified": True,
                    "trend_analysis_allowed": True,
                },
                "parameters": [
                    {
                        "parameter": "total_cholesterol",
                        "value": 180,
                        "unit": "mg/dL",
                        "technical_validation_passed": True,
                        "standardization_review_status": "approved",
                        "review_status": "approved",
                    },
                    {
                        "parameter": "ldl_cholesterol",
                        "value": 95,
                        "unit": "mg/dL",
                        "technical_validation_passed": True,
                        "standardization_review_status": "approved",
                        "review_status": "approved",
                    },
                    {
                        "parameter": "hdl_cholesterol",
                        "value": 50,
                        "unit": "mg/dL",
                        "technical_validation_passed": True,
                        "standardization_review_status": "approved",
                        "review_status": "approved",
                    },
                    {
                        "parameter": "triglycerides",
                        "value": 120,
                        "unit": "mg/dL",
                        "technical_validation_passed": True,
                        "standardization_review_status": "approved",
                        "review_status": "approved",
                    },
                ],
            },
            {
                "report_id": "r-2",
                "sample_collection_date": "2026-11-15",
                "specimen": "Serum",
                "fasting_status": "fasting",
                "quality": {
                    "clinical_analysis_allowed": True,
                    "source_verified": True,
                    "date_verified": True,
                    "patient_identity_verified": True,
                    "trend_analysis_allowed": True,
                },
                "parameters": [
                    {
                        "parameter": "total_cholesterol",
                        "value": 210,
                        "unit": "mg/dL",
                        "technical_validation_passed": True,
                        "standardization_review_status": "approved",
                        "review_status": "approved",
                    },
                    {
                        "parameter": "ldl_cholesterol",
                        "value": 130,
                        "unit": "mg/dL",
                        "technical_validation_passed": True,
                        "standardization_review_status": "approved",
                        "review_status": "approved",
                    },
                    {
                        "parameter": "hdl_cholesterol",
                        "value": 50,
                        "unit": "mg/dL",
                        "technical_validation_passed": True,
                        "standardization_review_status": "approved",
                        "review_status": "approved",
                    },
                    {
                        "parameter": "triglycerides",
                        "value": 110,
                        "unit": "mg/dL",
                        "technical_validation_passed": True,
                        "standardization_review_status": "approved",
                        "review_status": "approved",
                    },
                ],
            },
        ],
    }
    analysis = analyze_reports(two_report_input)
    ctx = {
        **analysis["llm_context"],
        "patient_context": analysis["patient_context"],
        "analysis_period": {
            **analysis["analysis_context"],
            "latest_report_date": "2026-11-15",
        },
        "parameter_analysis": analysis["parameter_analysis"],
        "overall_summary": analysis["overall_summary"],
        "combined_abnormalities": analysis["combined_abnormalities"],
        "reference_sources": analysis["reference_sources"],
    }
    compact = hybrid_summary_service.build_summary_llm_context(ctx)

    by_compact = {item["parameter"]: item for item in compact["parameters"]}
    assert by_compact["ldl_cholesterol"]["recent_change"]["percent"] > 0
    assert by_compact["ldl_cholesterol"]["story_focus"] == "worsened_outside_range"
    assert by_compact["hdl_cholesterol"]["recent_change"]["percent"] == 0
    assert by_compact["hdl_cholesterol"]["story_focus"] == "stable_within_range"
    missing_ids = {item["parameter"] for item in compact["missing_parameters"]}
    assert {"non_hdl_cholesterol", "total_cholesterol_hdl_ratio", "ldl_hdl_ratio"} <= missing_ids

    # Simulate unavailable percentage baseline (previous reading == 0) + missing parameter.
    zero_baseline_ctx = json.loads(json.dumps(ctx))
    for item in zero_baseline_ctx["parameter_analysis"]:
        if item["parameter"] == "triglycerides":
            item["previous_reading"] = 0
            item["first_reading"] = 0
            item["latest_reading"] = 140
            item["absolute_change"] = 140
            item["recent_absolute_change"] = 140
            item["recent_change_percent"] = None
            item["overall_change_percent"] = None
        if item["parameter"] == "ldl_hdl_ratio":
            item["total_readings"] = 0
            item["availability_status"] = "missing"
            item["latest_reading"] = None
            item["previous_reading"] = None
            item["first_reading"] = None
            item["present_in_latest_report"] = False
            item["current_classification"] = None
            item["requires_attention"] = False

    compact_zero = hybrid_summary_service.build_summary_llm_context(zero_baseline_ctx)
    compact_zero_missing_ids = {item["parameter"] for item in compact_zero["missing_parameters"]}
    assert "ldl_hdl_ratio" in compact_zero_missing_ids

    # Craft varied narratives matching every available parameter & reference limit.
    param_narratives = [
        LLMNarrativeParameterItem(
            parameter="total_cholesterol",
            point=(
                "Overall blood cholesterol rose above its 200 mg/dL cutoff to 210 mg/dL, "
                "a 16.67% climb from 180 mg/dL previously."
            ),
        ),
        LLMNarrativeParameterItem(
            parameter="ldl_cholesterol",
            point=(
                "Bad LDL cholesterol moved upward by 36.84% from 95 mg/dL to 130 mg/dL, passing "
                "the 100 mg/dL threshold."
            ),
        ),
        LLMNarrativeParameterItem(
            parameter="hdl_cholesterol",
            point=(
                "At 50 mg/dL, good HDL cholesterol stayed unchanged (0% difference from 50 mg/dL earlier) "
                "and clears the 40 mg/dL floor."
            ),
        ),
        LLMNarrativeParameterItem(
            parameter="triglycerides",
            point=(
                "Blood fats settled inside the 150 mg/dL limit at 140 mg/dL after a 0 mg/dL baseline, "
                "where percentage change is not meaningful."
            ),
        ),
    ]

    combined_narratives = []
    for item in compact_zero["combined_findings"]:
        fid = item["finding_id"]
        dates = list(item.get("historical_matched_dates") or [])
        latest_date = item["latest_date"]
        hist_parts = [*dates]
        if item["finding_category"] == "persistent" and latest_date not in hist_parts:
            hist_parts.append(latest_date)
        latest_text = (
            f"On {latest_date}, {', '.join(item['participating_parameters'])} remained elevated above limits."
            if item["finding_category"] in {"persistent", "latest_only", "uncertain_not_evaluable"}
            else None
        )
        hist_text = (
            f"Observed on {', '.join(hist_parts)}." if hist_parts else None
        )
        combined_narratives.append(
            LLMCombinedFindingExplanation(
                finding_id=fid,
                latest_explanation=latest_text,
                historical_explanation=hist_text,
            )
        )

    narrative = LLMNarrativeOutput(
        headline="Lipid comparison across two reports",
        overall_overview=(
            "Across two reports dated October 1, 2026 and November 15, 2026, "
            "total cholesterol and LDL increased while HDL stayed stable and one ratio was unavailable."
        ),
        parameter_explanations=param_narratives,
        combined_finding_explanations=combined_narratives,
        questions_for_doctor=["Why did my LDL and total cholesterol rise between these tests?"],
    )
    assert hybrid_summary_service._validate_llm_narrative(
        narrative, zero_baseline_ctx, compact_zero
    ) == []
    merged = hybrid_summary_service._assemble_summary_content(
        narrative, zero_baseline_ctx, compact_zero
    )
    assert hybrid_summary_service._validate_summary_content(merged, zero_baseline_ctx) == []
    need_ids = {item.parameter for item in merged.need_focus}
    normal_ids = {item.parameter for item in merged.normal}
    assert "ldl_cholesterol" in need_ids
    assert "hdl_cholesterol" in normal_ids
    assert "ldl_hdl_ratio" not in need_ids | normal_ids
    assert any("ldl_hdl_ratio" in gap or "LDL/HDL Ratio" in gap for gap in merged.data_gaps_and_limitations)


def test_current_reading_is_shown_when_history_cannot_be_ordered():
    service = hybrid_summary_service
    report = analyze_reports(json.loads(FIXTURE_PATH.read_text(encoding="utf-8")), poc=True)
    context = report["llm_context"]
    entry = next(row for row in context["parameter_analysis"] if row["parameter"] == "total_cholesterol")
    entry.update(
        latest_reading=None,
        latest_reading_date=None,
        first_reading=None,
        previous_reading=None,
        chronological_status="unavailable",
    )
    compact = service.build_summary_llm_context(context)
    latest = next(row for row in compact["parameters"] if row["parameter"] == entry["parameter"])["latest"]
    assert latest["value"] == "190"
    assert latest["date"] == context["analysis_period"]["latest_report_date"]

    narrative = LLMNarrativeOutput(
        **_sample_overview_narrative().model_dump(),
        parameter_explanations=_diverse_param_items(),
    )
    merged = service._assemble_summary_content(narrative, context, compact)
    card = next(item for item in merged.normal if item.parameter == entry["parameter"])
    assert card.latest_value == "190 mg/dL"
    assert card.previous_value is None
    assert card.first_value is None
    assert "Multiple readings available" in card.change_summary
    assert card.overall_change_summary is None


def test_repeated_common_phrases_never_block_verified_results_or_trigger_retries(monkeypatch):
    service = hybrid_summary_service
    by_param = {item.parameter: item for item in _diverse_param_items()}
    for item in list(by_param.values())[:4]:
        item.point += " This reading has changed and is now shown above."

    def handler(call, _):
        if call["text_format"] is LLMNarrativeParameterItem:
            return by_param[call["payload"]["parameter"]]
        return _sample_overview_narrative()

    fake = _SplitFakeClient(handler)
    monkeypatch.setattr(service, "_client", lambda: fake)
    metrics = {}
    result = asyncio.run(service.summarize_consolidated_payload(
        json.loads(FIXTURE_PATH.read_text(encoding="utf-8")), poc=True, metrics_out=metrics,
    ))
    assert result.summary_status == "synthetic_test_only"
    assert len(result.summary.normal + result.summary.need_focus) == 7
    assert any("and is now" in warning for warning in metrics["style_warnings"])
    assert metrics["total_calls"] == 4 and metrics["retries"] == 0


def test_combined_summary_rechecks_access_and_reuses_only_unchanged_results(monkeypatch):
    _override_auth_and_db()
    report = analyze_reports(json.loads(FIXTURE_PATH.read_text(encoding="utf-8")), poc=True)
    calls = []
    items = {item.parameter: item for item in _diverse_param_items()}
    fake = _SplitFakeClient(lambda c, i: items[c["payload"]["parameter"]]
                            if c["text_format"] is LLMNarrativeParameterItem else _sample_overview_narrative())

    def analyze(**kwargs):
        calls.append(kwargs)
        return report

    monkeypatch.setattr(hybrid_summary_service, "run_patient_hybrid_analysis", analyze)
    monkeypatch.setattr(hybrid_summary_service, "_client", lambda: fake)
    params = {"patient_profile_id": str(uuid4()), "include_analysis": True, "poc": True}
    try:
        with TestClient(app) as client:
            def get():
                response = client.get("/api/v1/patient-report-history/hybrid-summary", params=params)
                assert response.status_code == 200
                return response.json()

            first = get()
            assert first["analysis"]["parameter_analysis"] == report["parameter_analysis"]
            assert "llm_context" not in first["analysis"]
            assert get() == first
            assert len(calls) == 2 and len(fake.calls) == 4
            params["include_analysis"] = False
            assert "analysis" not in get()
            report["llm_context"]["warnings"].append("Changed input")
            assert "Changed input" in get()["warnings"]
            assert len(fake.calls) == 8
            report["llm_context"]["ready_for_synthetic_llm_test"] = False
            assert get()["summary_status"] == "blocked"
            assert len(fake.calls) == 8
    finally:
        app.dependency_overrides.clear()


def test_simultaneous_summary_requests_share_work_and_failures_can_retry(monkeypatch):
    import pytest
    from fastapi import HTTPException

    service = hybrid_summary_service
    report = {"analysis_status": "partial", "llm_context": {"ready_for_synthetic_llm_test": True}}
    calls = []

    async def generate(_):
        calls.append(1)
        await asyncio.sleep(0)
        if len(calls) == 1:
            raise HTTPException(502, "model unavailable")
        return SimpleNamespace(summary="valid")

    async def run():
        patient = uuid4()
        async def get(user=1):
            return await service._patient_summary(report, (user, patient))

        with pytest.raises(HTTPException):
            await get()
        first, second = await asyncio.gather(get(), get())
        assert first is second
        assert len(calls) == 2
        await get(user=2)
        assert len(calls) == 3

    monkeypatch.setattr(service, "generate_hybrid_summary", generate)
    monkeypatch.setattr(service, "_summary_cache", service.OrderedDict())
    asyncio.run(run())
