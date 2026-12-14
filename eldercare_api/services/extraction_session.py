import asyncio
import hashlib
import hmac
import json
from collections import OrderedDict
from threading import Lock
from time import monotonic
from uuid import UUID, uuid4

from fastapi import HTTPException
from redis.asyncio import Redis
from redis.exceptions import RedisError

from core.config import settings

EXTRACTION_TTL_SECONDS = 1800
KEY_PREFIX = "eldercare:lab_extraction:"


def calculate_file_hash(content: bytes) -> str:
    return hashlib.sha256(content).hexdigest()


# Unconfirmed files stay in bounded process memory. Redis holds only digests.
# Another worker (or a restart) can always request the original from the client.
_pending = OrderedDict()
_pending_lock = Lock()
_MAX_PENDING_BYTES = 64 * 1024 * 1024


def discard_upload(extraction_id: UUID):
    with _pending_lock:
        _pending.pop(extraction_id, None)


def remember_upload(extraction_id, content, content_type, filename):
    with _pending_lock:
        _pending[extraction_id] = (monotonic() + EXTRACTION_TTL_SECONDS, content, content_type, filename)
        size = sum(len(item[1]) for item in _pending.values())
        while size > _MAX_PENDING_BYTES or len(_pending) > 128:
            _, old = _pending.popitem(last=False)
            size -= len(old[1])
    asyncio.get_running_loop().call_later(EXTRACTION_TTL_SECONDS, discard_upload, extraction_id)


def pending_upload(extraction_id: UUID) -> tuple[bytes, str, str]:
    with _pending_lock:
        item = _pending.get(extraction_id)
        if item is None or item[0] <= monotonic():
            raise HTTPException(status_code=428, detail="Original file required for confirmation.")
        return item[1:]


def _immutable_report(data):
    """Exclude only editable fields, retaining nested list order and provenance."""
    def exclude(row, fields):
        return {key: value for key, value in row.items() if key not in fields}

    def result(row, name):
        fixed = exclude(row, {name, "value_numeric", "value_text", "unit"})
        fixed["reference_ranges"] = [
            exclude(r, {"text", "comparator", "low", "high", "unit"})
            for r in row.get("reference_ranges", [])
        ]
        if "components" in row:
            fixed["components"] = [result(c, "name") for c in row["components"]]
        return fixed

    fixed = exclude(data, {"report_name", "report_type", "report_date", "laboratory_name", "specimen"})
    fixed["parameters"] = [result(p, "test_name") for p in data["parameters"]]
    return fixed


def _digest(data):
    return calculate_file_hash(json.dumps(
        data, sort_keys=True, separators=(",", ":"), ensure_ascii=False,
    ).encode("utf-8"))


def calculate_report_hash(report) -> str:
    return _digest(report.model_dump(mode="json"))


async def create_extraction_session(
    user_id: int,
    patient_profile_id: UUID,
    file_hash: str,
    report,
    mapping_method: str = "ai_catalog_mapping",
) -> UUID:

    extraction_id = uuid4()

    session_data = {
        "user_id": user_id,
        "patient_profile_id": str(patient_profile_id),
        "file_sha256": file_hash,
        "mapping_method": mapping_method,
        "immutable_sha256": _digest(_immutable_report(report.model_dump(mode="json"))),
    }

    try:
        async with Redis.from_url(
            settings.redis_url,
            decode_responses=True,
            socket_connect_timeout=5,
            socket_timeout=5,
        ) as client:

            await client.set(
                KEY_PREFIX + str(extraction_id),
                json.dumps(session_data),
                ex=EXTRACTION_TTL_SECONDS,
            )

    except RedisError as exc:
        raise HTTPException(
            status_code=503,
            detail="Extraction session service unavailable.",
        ) from exc

    return extraction_id


async def validate_extraction_session(
    extraction_id: UUID,
    user_id: int,
    patient_profile_id: UUID,
    file_hash: str,
    report,
) -> dict | None:

    try:
        async with Redis.from_url(
            settings.redis_url,
            decode_responses=True,
            socket_connect_timeout=5,
            socket_timeout=5,
        ) as client:

            raw = await client.get(
                KEY_PREFIX + str(extraction_id)
            )

    except RedisError as exc:
        raise HTTPException(
            status_code=503,
            detail="Extraction session service unavailable.",
        ) from exc

    if raw is None:
        raise HTTPException(
            status_code=410,
            detail="Extraction session expired. Extract the PDF again.",
        )

    session_data = json.loads(raw)

    if (
        session_data["user_id"] != user_id
        or session_data["patient_profile_id"]
        != str(patient_profile_id)
    ):
        raise HTTPException(
            status_code=404,
            detail="Extraction session not found.",
        )

    if not hmac.compare_digest(
        session_data["file_sha256"],
        file_hash,
    ):
        raise HTTPException(
            status_code=422,
            detail="Uploaded PDF does not match the extracted PDF.",
        )

    original = session_data.get("original_report")
    expected = session_data.get("immutable_sha256")
    if original is not None and hmac.compare_digest(_digest(original), session_data["report_sha256"]):
        expected = _digest(_immutable_report(original))
    if expected:
        valid = hmac.compare_digest(expected, _digest(_immutable_report(report.model_dump(mode="json"))))
    else:
        # Older sessions without a field-level digest still require an exact match.
        valid = hmac.compare_digest(session_data["report_sha256"], calculate_report_hash(report))
    if not valid:
        raise HTTPException(status_code=422, detail="Report source data does not match the extraction session.")
    return original if original is not None else session_data


async def delete_extraction_session(
    extraction_id: UUID,
) -> None:
    discard_upload(extraction_id)
    try:
        async with Redis.from_url(
            settings.redis_url,
            decode_responses=True,
            socket_connect_timeout=5,
            socket_timeout=5,
        ) as client:

            await client.delete(
                KEY_PREFIX + str(extraction_id)
            )

    except RedisError:
        # Database uniqueness still prevents a duplicate save.
        pass
