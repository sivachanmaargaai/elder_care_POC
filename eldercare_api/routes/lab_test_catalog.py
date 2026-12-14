from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from core.dependencies import get_current_user
from database import get_db
from models.lab_test_catalog import LabTestCatalog
from models.user import User
from schemas.lab_test_catalog import (
    LabTestCatalogCreate,
    LabTestCatalogResponse,
    LabTestCatalogUpdate,
)

router = APIRouter(prefix="/lab-test-catalog", tags=["Lab Test Catalog"])


def require_admin(user: Annotated[User, Depends(get_current_user)]) -> User:
    if not user.is_admin:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Administrator access required.")
    return user


@router.post("/", response_model=LabTestCatalogResponse, status_code=status.HTTP_201_CREATED)
def create_catalog_entry(
    payload: LabTestCatalogCreate,
    _: Annotated[User, Depends(require_admin)],
    db: Annotated[Session, Depends(get_db)],
):
    entry = LabTestCatalog(**payload.model_dump())
    db.add(entry)
    try:
        db.commit()
        db.refresh(entry)
    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(status_code=409, detail="A catalog entry with this standard test name already exists.") from exc
    return entry


@router.get("/", response_model=list[LabTestCatalogResponse])
def list_catalog_entries(
    _: Annotated[User, Depends(require_admin)],
    db: Annotated[Session, Depends(get_db)],
    include_inactive: bool = False,
):
    query = db.query(LabTestCatalog)
    if not include_inactive:
        query = query.filter(LabTestCatalog.is_active.is_(True))
    return query.order_by(LabTestCatalog.standard_test_name.asc()).all()


@router.get("/{catalog_id}", response_model=LabTestCatalogResponse)
def get_catalog_entry(
    catalog_id: UUID,
    _: Annotated[User, Depends(require_admin)],
    db: Annotated[Session, Depends(get_db)],
):
    entry = db.get(LabTestCatalog, catalog_id)
    if entry is None:
        raise HTTPException(status_code=404, detail="Catalog entry not found.")
    return entry


@router.patch("/{catalog_id}", response_model=LabTestCatalogResponse)
def update_catalog_entry(
    catalog_id: UUID,
    payload: LabTestCatalogUpdate,
    _: Annotated[User, Depends(require_admin)],
    db: Annotated[Session, Depends(get_db)],
):
    entry = db.get(LabTestCatalog, catalog_id)
    if entry is None:
        raise HTTPException(status_code=404, detail="Catalog entry not found.")
    for key, value in payload.model_dump(exclude_unset=True).items():
        if value is not None:
            setattr(entry, key, value)
    try:
        db.commit()
        db.refresh(entry)
    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(status_code=409, detail="A catalog entry with this standard test name already exists.") from exc
    return entry
