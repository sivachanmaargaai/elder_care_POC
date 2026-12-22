"""Chatbot contract, grounding, patient isolation and conversation persistence."""

import asyncio
import json
from contextlib import asynccontextmanager
from pathlib import Path
from types import SimpleNamespace
from uuid import uuid4

import pytest
from fastapi import HTTPException
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, event, text
from sqlalchemy.orm import Session
from sqlalchemy.pool import StaticPool

from core.dependencies import get_current_user
from database import get_db
from engine.hybrid_analysis import analyze_reports
from main import create_app
from models.chatbot import ChatConversation, ChatMessage
from schemas.chatbot import ChatbotDraft, ChatbotReview, ChatMessageRequest
from services import chatbot, chatbot_context
from services.chatbot_context import build_chatbot_context, json_text
from services.chatbot_validation import validate_draft


@pytest.fixture(scope="module")
def analytical_report():
    path = Path(__file__).resolve().parents[1] / "engine/data/input/aws_output2_json.json"
    return analyze_reports(json.loads(path.read_text(encoding="utf-8")), poc=True)


def _draft(context):
    parameter = context["parameter_analysis"][0]
    value = parameter["historical_readings"][0]["value"]
    return ChatbotDraft(
        answer=f"The first cited synthetic test reading was {value} {parameter['unit']}.",
        answer_kind="report_answer",
        evidence_paths=["/parameter_analysis/0/historical_readings/0/value", "/parameter_analysis/0/unit"],
    )


def test_context_preserves_analysis_and_removes_source_identifiers(analytical_report):
    context = build_chatbot_context(analytical_report, poc=True)
    assert len(context["parameter_analysis"]) == 7
    for original, prepared in zip(analytical_report["parameter_analysis"], context["parameter_analysis"]):
        assert prepared["descriptive_statistics"] == original["descriptive_statistics"]
        assert prepared["regression_slope_per_day"] == original["regression_slope_per_day"]
        assert [row["value"] for row in prepared["historical_readings"]] == [row["value"] for row in original["historical_readings"]]
    assert context["combined_abnormalities"]["evaluations"]
    serialized = json_text(context)
    assert "patient_profile_id" not in serialized
    assert '"source_report_id"' not in serialized
    assert '"file_name"' not in serialized
    assert '"date_of_birth":' not in serialized
    assert "source_report_label" in serialized
    assert analytical_report["llm_context"]["parameter_analysis"]
    assert "parameter_analysis" not in context["llm_context"]


def test_readiness_blocks_invalid_real_and_wrong_mode(analytical_report):
    with pytest.raises(HTTPException, match="authorized"):
        build_chatbot_context(analytical_report, poc=False)
    with pytest.raises(HTTPException, match="validated"):
        build_chatbot_context({**analytical_report, "analysis_status": "invalid"}, poc=True)
    report = {**analytical_report, "data_quality": {**analytical_report["data_quality"], "calculation_validation_status": "invalid"}}
    with pytest.raises(HTTPException, match="authorized"):
        build_chatbot_context(report, poc=True)


def test_evidence_paths_and_numbers(analytical_report):
    context = build_chatbot_context(analytical_report, poc=True)
    draft = _draft(context)
    evidence, issues = validate_draft(draft, context)
    assert len(evidence) == 2 and not issues
    invalid = draft.model_copy(update={"answer": "The reading was 987654321 mg/dL."})
    assert validate_draft(invalid, context)[1]
    invalid = draft.model_copy(update={"evidence_paths": ["/parameter_analysis/-1/value"]})
    assert validate_draft(invalid, context)[1]
    invalid = draft.model_copy(update={"evidence_paths": []})
    assert validate_draft(invalid, context)[1]
    invalid = invalid.model_copy(update={"answer_kind": "out_of_scope", "answer": "Your result was 987654321."})
    assert validate_draft(invalid, context)[1]


def test_chatbot_requires_authentication():
    conversation_id = uuid4()
    with TestClient(create_app()) as client:
        assert client.get("/api/v1/chatbot/conversations").status_code == 401
        assert client.post("/api/v1/chatbot/conversations", json={"patient_profile_id": str(uuid4())}).status_code == 401
        assert client.get(f"/api/v1/chatbot/conversations/{conversation_id}/messages").status_code == 401
        assert client.delete(f"/api/v1/chatbot/conversations/{conversation_id}").status_code == 401
        assert client.post("/api/v1/chatbot/message", json=_request(str(uuid4()), str(conversation_id))).status_code == 401


@pytest.fixture
def api(monkeypatch, analytical_report):
    # Create only the authorization tables' required columns plus the actual
    # chatbot ORM tables, allowing the API tests to run without PostgreSQL.
    engine = create_engine("sqlite://", poolclass=StaticPool,
                           connect_args={"check_same_thread": False})

    @event.listens_for(engine, "connect")
    def enable_foreign_keys(connection, _):
        connection.execute("PRAGMA foreign_keys=ON")

    patient, other_patient = uuid4(), uuid4()
    group, other_group = uuid4(), uuid4()
    with engine.begin() as conn:
        conn.execute(text("CREATE TABLE users (id INTEGER PRIMARY KEY)"))
        conn.execute(text("CREATE TABLE care_groups (id CHAR(32) PRIMARY KEY, owner_user_id INTEGER)"))
        conn.execute(text("CREATE TABLE patient_profiles (id CHAR(32) PRIMARY KEY, care_group_id CHAR(32))"))
        conn.execute(text("INSERT INTO users VALUES (1), (2)"))
        for user, gid, pid in [(1, group, patient), (2, other_group, other_patient)]:
            conn.execute(text("INSERT INTO care_groups VALUES (:id, :owner)"), {"id": gid.hex, "owner": user})
            conn.execute(text("INSERT INTO patient_profiles VALUES (:id, :gid)"), {"id": pid.hex, "gid": gid.hex})
    ChatConversation.__table__.create(engine)
    ChatMessage.__table__.create(engine)

    calls = []
    state = {"user": 1, "reject_review": False}

    def get_test_db():
        with Session(engine, expire_on_commit=False) as db:
            yield db

    def run_analysis(**kwargs):
        assert kwargs["current_user_id"] == 1
        assert kwargs["patient_profile_id"] == patient
        assert kwargs["poc"] is True
        return analytical_report

    @asynccontextmanager
    async def fake_client():
        yield object()

    async def fake_parse(client, *, prompt, payload, response_type, max_output_tokens):
        calls.append((response_type, payload))
        if response_type is ChatbotDraft:
            return _draft(payload["analytical_report"])
        return ChatbotReview(approved=not state["reject_review"],
                             issues=["Unsupported claim."] if state["reject_review"] else [])

    monkeypatch.setattr(chatbot_context, "run_patient_hybrid_analysis", run_analysis)
    monkeypatch.setattr(chatbot, "_client", fake_client)
    monkeypatch.setattr(chatbot, "_parse", fake_parse)
    app = create_app()
    app.dependency_overrides[get_db] = get_test_db
    app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(id=state["user"])
    with TestClient(app) as client:
        yield client, str(patient), str(other_patient), state, calls, engine
    engine.dispose()


def _create(client, patient):
    response = client.post("/api/v1/chatbot/conversations", json={"patient_profile_id": patient, "poc": True})
    assert response.status_code == 201, response.text
    return response.json()["id"]


def _request(patient, conversation, message="What was my first reading?"):
    return {"patient_profile_id": patient, "conversation_id": conversation, "message": message}


def test_chatbot_end_to_end_and_streaming(api):
    client, patient, _, _, calls, _ = api
    conversation = _create(client, patient)
    request = _request(patient, conversation)
    response = client.post("/api/v1/chatbot/message", json=request)
    assert response.status_code == 200, response.text
    turn = response.json()
    assert turn["synthetic_test_only"] is True
    assert turn["assistant_message"]["evidence"]
    assert calls[0][1]["conversation_history"] == []
    response = client.post("/api/v1/chatbot/message?stream=true", json={**request, "message": "What about that result?"})
    assert response.status_code == 200, response.text
    assert response.headers["content-type"].startswith("text/event-stream")
    assert "event: delta" in response.text and "event: done" in response.text
    assert calls[2][1]["conversation_history"][0]["content"] == request["message"]
    assert calls[2][1]["conversation_history"][1]["content"] == turn["assistant_message"]["content"]
    messages = client.get(f"/api/v1/chatbot/conversations/{conversation}/messages").json()
    assert [item["sequence"] for item in messages] == [1, 2, 3, 4]
    assert client.get("/api/v1/chatbot/conversations").json()[0]["turn_count"] == 2
    assert client.delete(f"/api/v1/chatbot/conversations/{conversation}").status_code == 204
    assert client.get(f"/api/v1/chatbot/conversations/{conversation}/messages").status_code == 404


def test_patient_isolation_and_unverified_response_not_stored(api):
    client, patient, other_patient, state, calls, _ = api
    assert client.post("/api/v1/chatbot/conversations", json={"patient_profile_id": other_patient}).status_code == 404
    conversation = _create(client, patient)
    assert client.post("/api/v1/chatbot/message", json=_request(other_patient, conversation)).status_code == 404
    state["user"] = 2
    assert client.get("/api/v1/chatbot/conversations").json() == []
    assert client.get(f"/api/v1/chatbot/conversations/{conversation}/messages").status_code == 404
    assert client.delete(f"/api/v1/chatbot/conversations/{conversation}").status_code == 404
    assert client.post("/api/v1/chatbot/message", json=_request(patient, conversation)).status_code == 404
    assert not calls
    state.update(user=1, reject_review=True)
    assert client.post("/api/v1/chatbot/message", json=_request(patient, conversation)).status_code == 502
    assert len(calls) == 4  # generation and review, followed by one repair attempt
    assert client.get(f"/api/v1/chatbot/conversations/{conversation}/messages").json() == []


def test_concurrent_turn_rejected_without_partial_messages(api):
    client, patient, _, _, _, engine = api
    conversation = _create(client, patient)
    request = ChatMessageRequest.model_validate(_request(patient, conversation))
    with Session(engine, expire_on_commit=False) as db:
        poc, version, _, context = chatbot._prepare_turn(db, 1, request)
        draft = _draft(context)
        evidence, _ = validate_draft(draft, context)
        chatbot._save_turn(db, 1, request, version, poc, draft, evidence)
        with pytest.raises(HTTPException, match="changed"):
            chatbot._save_turn(db, 1, request, version, poc, draft, evidence)
    assert len(client.get(f"/api/v1/chatbot/conversations/{conversation}/messages").json()) == 2


def test_model_request_configuration(monkeypatch):
    seen = {}

    async def capture(client, **kwargs):
        seen.update(kwargs)
        return SimpleNamespace(output_parsed=ChatbotDraft(answer="Please clarify.", answer_kind="clarification", evidence_paths=[]))

    monkeypatch.setattr(chatbot, "parse_with_retry", capture)
    asyncio.run(chatbot._parse(object(), prompt="rules", payload={"question": "Hello"},
                              response_type=ChatbotDraft, max_output_tokens=1000))
    assert seen["model"] == chatbot.settings.openai_chatbot_model
    assert seen["store"] is False
    assert seen["input"][0]["role"] == "developer"
    assert seen["input"][1]["role"] == "user"
