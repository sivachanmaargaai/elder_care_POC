import json
from datetime import UTC, datetime
from pathlib import Path
from types import SimpleNamespace
from uuid import uuid4

from fastapi.testclient import TestClient

from core.dependencies import get_current_user
from database import get_db
from engine.hybrid_analysis.schemas import FinalAnalyticalReport
from main import app
from services import hybrid_analysis as hybrid_analysis_service

FIXTURE_PATH = (
    Path(__file__).resolve().parents[1]
    / "engine"
    / "data"
    / "input"
    / "aws_output2_json.json"
)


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


def test_hybrid_analysis_requires_auth():
    app.dependency_overrides.clear()
    client = TestClient(app)
    res = client.get(
        "/api/v1/patient-report-history/hybrid-analysis",
        params={"patient_profile_id": str(uuid4())},
    )
    assert res.status_code == 401


def test_post_hybrid_analysis_poc_and_standard():
    _override_auth_and_db()
    try:
        client = TestClient(app)
        payload = json.loads(FIXTURE_PATH.read_text(encoding="utf-8"))

        poc_res = client.post(
            "/api/v1/patient-report-history/hybrid-analysis",
            params={"poc": "true"},
            json=payload,
        )
        assert poc_res.status_code == 200
        poc_body = poc_res.json()
        FinalAnalyticalReport.model_validate(poc_body)
        assert poc_body["analysis_status"] == "completed"
        assert poc_body["analysis_mode"] == "synthetic_poc"
        assert poc_body["data_quality"]["analytical_validation_status"] == "validated_for_poc"
        assert poc_body["analysis_context"]["total_reports"] == 6
        assert poc_body["analysis_context"]["eligible_observations"] == 42

        std_res = client.post(
            "/api/v1/patient-report-history/hybrid-analysis",
            params={"poc": "false"},
            json=payload,
        )
        assert std_res.status_code == 200
        std_body = std_res.json()
        assert std_body["analysis_status"] == "blocked"
        assert std_body["analysis_context"]["eligible_observations"] == 0
    finally:
        app.dependency_overrides.clear()


def test_post_hybrid_analysis_rejects_invalid_payload():
    _override_auth_and_db()
    try:
        client = TestClient(app)
        res = client.post(
            "/api/v1/patient-report-history/hybrid-analysis",
            json={"schema_version": "2.0"},
        )
        assert res.status_code == 422
    finally:
        app.dependency_overrides.clear()


def test_get_hybrid_analysis_handles_empty_history(monkeypatch):
    _override_auth_and_db()
    patient_id = uuid4()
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
            "/api/v1/patient-report-history/hybrid-analysis",
            params={"patient_profile_id": str(patient_id)},
        )
        assert res.status_code == 200
        body = res.json()
        FinalAnalyticalReport.model_validate(body)
        assert body["analysis_status"] == "blocked"
        assert body["data_quality"]["upstream_analysis_status"] == "no_data"
        assert body["analysis_context"]["total_reports"] == 0

        unconfigured_res = client.get(
            "/api/v1/patient-report-history/hybrid-analysis",
            params={
                "patient_profile_id": str(patient_id),
                "analysis_type": "thyroid_panel",
            },
        )
        assert unconfigured_res.status_code == 200
        assert unconfigured_res.json()["analysis_status"] == "not_configured"
    finally:
        app.dependency_overrides.clear()


def test_get_hybrid_analysis_runs_pipeline_on_patient_history(monkeypatch):
    _override_auth_and_db()
    patient_id = uuid4()
    report_id = str(uuid4())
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
            "data_quality_summary": {"status": "blocked"},
            "total_reports": 1,
            "reports": [
                {
                    "report_id": report_id,
                    "file_name": "lipid.pdf",
                    "report": {
                        "report_name": "Lipid Panel",
                        "report_type": "blood",
                        "laboratory_name": "Test Lab",
                        "patient_context": {
                            "date_of_birth": "1960-01-01",
                            "age_years": 66,
                            "sex": "male",
                        },
                        "demographic_validation": {"status": "matched"},
                        "report_date": "2026-10-05",
                        "sample_collection_date": "2026-10-05",
                        "sample_collection_time": "08:00:00",
                        "duplicate_validation": {"status": "unique"},
                        "verification_context": {
                            "verification_status": "pending",
                            "source_verified": False,
                            "date_verified": False,
                            "patient_identity_verified": False,
                            "is_synthetic": False,
                            "data_classification": "non_synthetic",
                        },
                        "analysis_readiness": {
                            "blocking_issues": ["report_source_not_verified"],
                            "warnings": [],
                        },
                        "specimen": "Serum",
                        "fasting_status": "fasting",
                        "fasting_duration_hours": 12,
                        "parameters": [
                            {
                                "standard_test_name": "total_cholesterol",
                                "value_numeric": 210,
                                "unit": "mg/dL",
                                "method": "Enzymatic",
                                "status": "high",
                                "standardization_status": "matched",
                                "standardization_review_status": "pending",
                                "review_status": "needs_review",
                                "standardization_validation": {
                                    "technical_validation_passed": True,
                                    "standardization_approved": False,
                                },
                                "reference_range_context": {
                                    "laboratory_reference_verified": False,
                                },
                                "_hybrid_source": {
                                    "test_date": "2026-10-05",
                                    "reference_ranges": [
                                        {"text": "<200", "high": 200, "comparator": "<", "unit": "mg/dL"}
                                    ],
                                    "result_origin": "reported_value",
                                },
                            }
                        ],
                    },
                    "_hybrid_source": {
                        "extraction_id": None,
                        "confirmed_extraction_snapshot": None,
                        "historical_extraction_evidence": None,
                    },
                }
            ],
        },
    )
    try:
        client = TestClient(app)
        res = client.get(
            "/api/v1/patient-report-history/hybrid-analysis",
            params={"patient_profile_id": str(patient_id)},
        )
        assert res.status_code == 200
        body = res.json()
        FinalAnalyticalReport.model_validate(body)
        assert body["analysis_status"] == "blocked"
        assert body["analysis_context"]["total_reports"] == 1
        assert len(body["parameter_analysis"]) == 7
    finally:
        app.dependency_overrides.clear()


def test_dev_cors_allows_localhost_flutter_web_port():
    client = TestClient(app)
    res = client.options(
        "/api/v1/auth/login",
        headers={
            "Origin": "http://localhost:54321",
            "Access-Control-Request-Method": "POST",
        },
    )
    assert res.status_code == 200
    assert res.headers.get("access-control-allow-origin") == "http://localhost:54321"


def test_get_hybrid_analysis_allows_dynamic_synthetic_db_reports_only_in_local_dev(
    monkeypatch,
):
    _override_auth_and_db()
    patient_id = uuid4()
    report_id = str(uuid4())
    monkeypatch.setattr(
        hybrid_analysis_service,
        "get_patient_report_history",
        lambda **_kwargs: {
            "patient_profile_id": patient_id,
            "patient_context": {
                "date_of_birth": "1961-06-15",
                "age_years": 65,
                "sex": "male",
            },
            "data_quality_summary": {"status": "blocked"},
            "total_reports": 1,
            "reports": [
                {
                    "report_id": report_id,
                    "file_name": "synthetic_upload_1.pdf",
                    "report": {
                        "report_name": "LIPID PROFILE",
                        "report_type": "blood",
                        "laboratory_name": "Sample Lab",
                        "patient_context": {
                            "date_of_birth": "1961-06-15",
                            "age_years": 65,
                            "sex": "male",
                        },
                        "demographic_validation": {"status": "matched"},
                        "report_date": "2026-11-10",
                        "sample_collection_date": "2026-11-10",
                        "sample_collection_time": "08:30:00+00:00",
                        "duplicate_validation": {"status": "unique"},
                        "verification_context": {
                            "verification_status": "pending",
                            "source_verified": False,
                            "date_verified": False,
                            "patient_identity_verified": False,
                            "is_synthetic": True,
                            "data_classification": "synthetic",
                        },
                        "analysis_readiness": {
                            "blocking_issues": ["synthetic_report_not_for_clinical_use"],
                            "warnings": [],
                        },
                        "specimen": "Serum",
                        "fasting_status": "fasting",
                        "fasting_duration_hours": 12,
                        "parameters": [
                            {
                                "standard_test_name": name,
                                "value_numeric": val,
                                "unit": unit,
                                "method": "Enzymatic",
                                "status": "unknown",
                                "standardization_status": "matched",
                                "standardization_review_status": "pending",
                                "review_status": "needs_review",
                                "standardization_validation": {
                                    "technical_validation_passed": True,
                                    "standardization_approved": False,
                                },
                                "reference_range_context": {
                                    "laboratory_reference_verified": False,
                                },
                                "_hybrid_source": {
                                    "test_date": "2026-11-10",
                                    "reference_ranges": [
                                        {
                                            "text": ref_text,
                                            "low": low,
                                            "high": high,
                                            "comparator": comp,
                                            "unit": unit,
                                        }
                                    ],
                                    "result_origin": "reported_value",
                                },
                            }
                            for name, val, unit, ref_text, low, high, comp in (
                                ("total_cholesterol", 240, "mg/dL", "<200", None, 200, "<"),
                                ("ldl_cholesterol", 162, "mg/dL", "<100", None, 100, "<"),
                                ("hdl_cholesterol", 42, "mg/dL", ">=40", 40, None, ">="),
                                ("triglycerides", 180, "mg/dL", "<150", None, 150, "<"),
                                ("non_hdl_cholesterol", 198, "mg/dL", "<130", None, 130, "<"),
                                ("total_cholesterol_hdl_ratio", 5.7, "Ratio", "<5.0", None, 5.0, "<"),
                                ("ldl_hdl_ratio", 3.9, "Ratio", "<2.28", None, 2.28, "<"),
                            )
                        ],
                    },
                    "_hybrid_source": {
                        "extraction_id": None,
                        "confirmed_extraction_snapshot": None,
                        "historical_extraction_evidence": None,
                    },
                }
            ],
        },
    )
    try:
        client = TestClient(app)

        monkeypatch.setattr(hybrid_analysis_service.app_settings, "app_env", "production")
        monkeypatch.setattr(
            hybrid_analysis_service.app_settings, "allow_dynamic_synthetic_poc", True
        )
        prod_res = client.get(
            "/api/v1/patient-report-history/hybrid-analysis",
            params={"patient_profile_id": str(patient_id), "poc": "true"},
        )
        assert prod_res.status_code == 200
        assert prod_res.json()["analysis_status"] == "blocked"
        assert prod_res.json()["analysis_context"]["eligible_observations"] == 0

        monkeypatch.setattr(hybrid_analysis_service.app_settings, "app_env", "development")
        monkeypatch.setattr(
            hybrid_analysis_service.app_settings, "allow_dynamic_synthetic_poc", False
        )
        off_res = client.get(
            "/api/v1/patient-report-history/hybrid-analysis",
            params={"patient_profile_id": str(patient_id), "poc": "true"},
        )
        assert off_res.status_code == 200
        assert off_res.json()["analysis_status"] == "blocked"

        monkeypatch.setattr(
            hybrid_analysis_service.app_settings, "allow_dynamic_synthetic_poc", True
        )
        dev_res = client.get(
            "/api/v1/patient-report-history/hybrid-analysis",
            params={"patient_profile_id": str(patient_id), "poc": "true"},
        )
        assert dev_res.status_code == 200
        dev_body = dev_res.json()
        FinalAnalyticalReport.model_validate(dev_body)
        assert dev_body["analysis_status"] == "completed"
        assert dev_body["analysis_mode"] == "synthetic_poc"
        assert dev_body["data_quality"]["analytical_validation_status"] == "validated_for_poc"
        assert dev_body["data_quality"]["clinical_analysis_allowed"] is False
        assert dev_body["llm_context"]["ready_for_synthetic_llm_test"] is True
        assert dev_body["llm_context"]["ready_for_patient_facing_llm"] is False
        assert dev_body["analysis_context"]["observations_analyzed_for_poc"] == 7

        history = hybrid_analysis_service.get_patient_report_history()
        history["reports"].append({
            "report_id": str(uuid4()),
            "report": {"verification_context": {"is_synthetic": None}},
        })
        monkeypatch.setattr(
            hybrid_analysis_service, "get_patient_report_history", lambda **_: history
        )
        mixed = client.get(
            "/api/v1/patient-report-history/hybrid-analysis",
            params={"patient_profile_id": str(patient_id), "poc": "true"},
        )
        assert mixed.status_code == 200
        mixed_body = mixed.json()
        assert mixed_body["analysis_context"]["total_reports"] == 1
        assert mixed_body["llm_context"]["ready_for_synthetic_llm_test"] is True
        assert "POC Mode excluded 1" in mixed_body["data_quality"]["warnings"][0]
    finally:
        app.dependency_overrides.clear()


def test_duplicate_groups_preserve_all_pairwise_conflicts(monkeypatch):
    from itertools import combinations

    from services import duplicate_validator as duplicates

    def report(i, digest, value, lab):
        return SimpleNamespace(
            id=i, file_sha256=digest, laboratory_name=lab,
            report_date=i, specimen_collection_date=None,
            results=[SimpleNamespace(standard_test_name=name, unit="u", value_numeric=value)
                     for name in ("a", "b", "c")],
        )

    reports = [
        report(1, "same", 1, "lab"),
        report(2, "same", 1, "lab"),
        report(3, "same", 2, "other"),
        report(4, "different", 2, "lab"),
        report(5, "unique", 3, "lab"),
        report(6, "missing", None, "lab"),
    ]
    grouped = duplicates.validate_duplicate_reports(reports)
    monkeypatch.setattr(duplicates, "_matching_pairs", lambda rows, *_: combinations(rows, 2))
    assert grouped == duplicates.validate_duplicate_reports(reports)
    assert grouped[3]["status"] == "association_conflict"
    assert grouped[4]["status"] == "possible_duplicate"
    assert grouped[5]["status"] == "unique"
    assert grouped[6]["status"] == "insufficient_data"
