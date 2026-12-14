from pathlib import Path
from uuid import uuid4

from core.config import settings


def save_lab_report_file(content: bytes, content_type: str) -> str:
    """Save a confirmed original locally; returns a relative storage key.

    This is a local-disk adapter for the current backend. Use a private object
    storage adapter before deploying multiple API instances or ephemeral hosts.
    """
    extension = {
        "application/pdf": ".pdf",
        "image/jpeg": ".jpg",
        "image/png": ".png",
    }[content_type]
    key = f"lab-reports/{uuid4().hex}{extension}"
    root = Path(settings.lab_report_storage_dir).resolve()
    destination = (root / key).resolve()
    if root not in destination.parents:
        raise ValueError("Invalid laboratory report storage path.")
    destination.parent.mkdir(parents=True, exist_ok=True)
    file_handle = destination.open("xb")
    try:
        with file_handle:
            file_handle.write(content)
    except OSError:
        delete_lab_report_file(key)
        raise
    return key


def delete_lab_report_file(storage_key: str) -> None:
    root = Path(settings.lab_report_storage_dir).resolve()
    destination = (root / storage_key).resolve()
    if root not in destination.parents:
        return
    try:
        destination.unlink(missing_ok=True)
    except OSError:
        # Preserve the original database exception; orphan cleanup can be retried.
        pass
