import json

from uuid import uuid4
from sqlalchemy import text


def record_verification_event(
    db,
    report_id,
    reviewer_user_id,
    action,
    fingerprint,
    details,
):

    db.execute(
        text("""
            INSERT INTO lab_verification_audit (
                id,
                lab_report_id,
                reviewer_user_id,
                action,
                fingerprint,
                details
            )
            VALUES (
                :id,
                :report_id,
                :reviewer_user_id,
                :action,
                :fingerprint,
                CAST(:details AS jsonb)
            )
        """),
        {
            "id": uuid4(),
            "report_id": report_id,
            "reviewer_user_id": reviewer_user_id,
            "action": action,
            "fingerprint": fingerprint,
            "details": json.dumps(
                details,
                default=str,
                ensure_ascii=False,
            ),
        },
    )
