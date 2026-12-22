import asyncio
import json
from decimal import Decimal
from uuid import uuid4

import pytest
from fastapi import HTTPException

from schemas.ai_features import LabReportData
from services import extraction_session as sessions


def _report():
    return LabReportData.model_validate({
        "report_name": "Lipid profile",
        "report_type": "blood",
        "report_date": "2026-11-20",
        "parameters": [{
            "test_name": "LDL-C",
            "standard_test_name": "ldl_cholesterol",
            "standardization_status": "matched",
            "value_numeric": "143",
            "unit": "mg/dL",
            "original_text": "LDL-C 143 mg/dL",
            "reference_ranges": [{"text": "<100", "high": "100", "comparator": "<"}],
        }],
    })


def test_reviewed_values_keep_source_provenance():
    original = _report().model_dump(mode="json")
    edited = json.loads(json.dumps(original))
    edited["report_name"] = "Reviewed lipid profile"
    edited["report_date"] = "2026-11-21"
    edited["parameters"][0]["value_numeric"] = "140"
    edited["parameters"][0]["reference_ranges"][0]["text"] = "<110"
    assert sessions._immutable_report(original) == sessions._immutable_report(edited)

    edited["parameters"][0]["original_text"] = "fabricated source"
    assert sessions._immutable_report(original) != sessions._immutable_report(edited)


def test_result_structure_and_catalog_mapping_stay_bound():
    original = _report().model_dump(mode="json")
    edited = json.loads(json.dumps(original))
    edited["parameters"].append(json.loads(json.dumps(original["parameters"][0])))
    assert sessions._immutable_report(original) != sessions._immutable_report(edited)
    edited = json.loads(json.dumps(original))
    edited["parameters"][0]["standard_test_name"] = "total_cholesterol"
    assert sessions._immutable_report(original) != sessions._immutable_report(edited)


def test_session_accepts_reviewed_values_but_rejects_source_changes(monkeypatch):
    original = _report()
    patient_id = uuid4()
    extraction_id = uuid4()
    file_hash = sessions.calculate_file_hash(b"%PDF-test")
    data = {
        "user_id": 1,
        "patient_profile_id": str(patient_id),
        "file_sha256": file_hash,
        "report_sha256": sessions.calculate_report_hash(original),
        "original_report": original.model_dump(mode="json"),
    }

    class FakeRedis:
        async def __aenter__(self):
            return self

        async def __aexit__(self, *_):
            pass

        async def get(self, _):
            return json.dumps(data)

    monkeypatch.setattr(sessions.Redis, "from_url", lambda *a, **kw: FakeRedis())
    reviewed = original.model_copy(deep=True)
    reviewed.parameters[0].value_numeric = Decimal(140)
    assert asyncio.run(sessions.validate_extraction_session(
        extraction_id, 1, patient_id, file_hash, reviewed,
    )) == data["original_report"]

    reviewed.parameters[0].original_text = "fabricated"
    with pytest.raises(HTTPException) as exc:
        asyncio.run(sessions.validate_extraction_session(
            extraction_id, 1, patient_id, file_hash, reviewed,
        ))
    assert exc.value.status_code == 422


def test_single_upload_confirmation_and_recovery(monkeypatch, tmp_path):
    from io import BytesIO
    from types import SimpleNamespace

    from fastapi.testclient import TestClient

    from core.dependencies import get_current_user
    from database import get_db
    from main import app
    from services import ai_features as service

    records = []
    redis_data = {}
    patient_id = uuid4()

    class Redis:
        async def __aenter__(self):
            return self

        async def __aexit__(self, *_):
            pass

        async def set(self, key, value, ex):
            redis_data[key] = value

        async def get(self, key):
            return redis_data.get(key)

        async def delete(self, key):
            redis_data.pop(key)

    class Database:
        def query(self, *args):
            return self

        def filter(self, *args):
            return self

        def all(self):
            return []

        def add(self, row):
            row.id = uuid4()
            records.append(row)

        def flush(self):
            pass

        def commit(self):
            pass

    async def extract(*args):
        return _report()

    monkeypatch.setattr(sessions.settings, "lab_report_storage_dir", str(tmp_path))
    monkeypatch.setattr(sessions.Redis, "from_url", lambda *a, **kw: Redis())
    monkeypatch.setattr(service, "_check_patient_ownership", lambda *a: None)
    monkeypatch.setattr(service, "_check_duplicate_report", lambda *a: None)
    monkeypatch.setattr(service, "_load_catalog", lambda *a: [{"standard_test_name": "ldl_cholesterol"}])
    monkeypatch.setattr(service, "run_lab_report_extraction", extract)
    monkeypatch.setitem(app.dependency_overrides, get_db, Database)
    monkeypatch.setitem(app.dependency_overrides, get_current_user, lambda: SimpleNamespace(id=7))
    base = "/api/v1/lab-reports/"
    with TestClient(app) as client:
        for evict in (False, True):
            content = b"%PDF-test" + bytes([evict])
            form = {"patient_profile_id": str(patient_id)}
            response = client.post(base + "extract", data=form, files={
                "file": ("test.pdf", BytesIO(content), "application/pdf"),
            })
            assert response.status_code == 200
            data = response.json()
            assert data["can_confirm_without_file"]
            data["report"]["parameters"][0]["value_numeric"] = "140"
            form.update(extraction_id=data["extraction_id"], report=json.dumps(data["report"]))
            confirm = base + "confirm"
            wrong = {**form, "patient_profile_id": str(uuid4())}
            assert client.post(confirm, data=wrong).status_code == 404
            assert client.post(confirm, data={**form, "report": form["report"].replace("LDL-C 143", "altered")}).status_code == 422
            if evict:
                from uuid import UUID
                sessions.discard_upload(UUID(data["extraction_id"]))
                assert client.post(confirm, data=form).status_code == 428
                bad = {"file": ("test.pdf", b"%PDF-wrong", "application/pdf")}
                assert client.post(confirm, data=form, files=bad).status_code == 422
                files = {"file": ("test.pdf", content, "application/pdf")}
                result = client.post(confirm, data=form, files=files)
            else:
                result = client.post(confirm, data=form)
            assert result.status_code == 200
            assert records[-1].results[0].value_numeric == Decimal(140)
            assert records[-1].source_verified is False
            assert (tmp_path / records[-1].storage_key).read_bytes() == content
            assert not redis_data
            assert client.post(confirm, data=form).status_code == 428
        assert len(records) == 2
