import asyncio
from types import SimpleNamespace
from unittest.mock import AsyncMock
from uuid import uuid4

import pytest

from schemas.ai_features import LabReportData, LabResult
from services import ai_features
from services.model_request import parse_with_retry


def test_stalled_parse_retries_same_document_once_and_cancels_first():
    calls = []
    cancelled = []

    async def parse(**kwargs):
        calls.append(kwargs)
        if len(calls) == 1:
            try:
                await asyncio.Event().wait()
            finally:
                cancelled.append(True)
        assert cancelled
        return "done"

    client = SimpleNamespace(responses=SimpleNamespace(parse=parse))
    result = asyncio.run(parse_with_retry(
        client, budget=6, first_timeout=0.01, text_format=LabReportData, input=["pdf"],
    ))
    assert result == "done"
    assert len(calls) == 2 and calls[0] == calls[1]


@pytest.mark.parametrize("error, expected", [(TimeoutError, 2), (ValueError, 1)])
def test_model_retries_are_bounded_and_skip_invalid_data(error, expected):
    parse = AsyncMock(side_effect=error)
    client = SimpleNamespace(responses=SimpleNamespace(parse=parse))
    with pytest.raises(error):
        asyncio.run(parse_with_retry(
            client, budget=6, first_timeout=1, text_format=LabReportData,
        ))
    assert parse.await_count == expected


def test_model_retry_respects_total_budget():
    async def stall(**kwargs):
        await asyncio.Event().wait()

    parse = AsyncMock(side_effect=stall)
    with pytest.raises(TimeoutError):
        asyncio.run(parse_with_retry(
            SimpleNamespace(responses=SimpleNamespace(parse=parse)),
            budget=0.02, first_timeout=5, text_format=LabReportData,
        ))
    assert parse.await_count == 1


def test_retry_is_scoped_to_one_patient_and_does_not_share_edits(monkeypatch):
    calls = []

    async def extract(*args):
        calls.append(args)
        await asyncio.sleep(0)
        return LabReportData(parameters=[LabResult(test_name="Example")])

    monkeypatch.setattr(ai_features, "run_lab_report_extraction", extract)

    async def run():
        patient = uuid4()

        async def get(pid=patient, digest="file1"):
            report, method = await ai_features._extract_once(
                (1, pid, digest), b"%PDF-example", "grid-table.pdf", "application/pdf", "unknown", [],
            )
            assert method == "ai_catalog_mapping"
            return report

        first, second = await asyncio.gather(get(), get())
        first.parameters[0].test_name = "Edited"
        assert second.parameters[0].test_name == "Example"
        assert (await get()).parameters[0].test_name == "Example"
        assert len(calls) == 1
        await get(uuid4())
        await get(digest="file2")
        assert len(calls) == 3
        assert all(call[:3] == (b"%PDF-example", "grid-table.pdf", "application/pdf") for call in calls)

    asyncio.run(run())
