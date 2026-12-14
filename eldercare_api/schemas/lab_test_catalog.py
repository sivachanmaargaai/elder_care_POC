from datetime import datetime
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field


class LabTestCatalogCreate(BaseModel):
    standard_test_name: str = Field(min_length=2, max_length=150)
    description: str = Field(min_length=5)
    category: str = Field(default="lipid", min_length=2, max_length=50)
    is_active: bool = True


class LabTestCatalogUpdate(BaseModel):
    standard_test_name: str | None = Field(default=None, min_length=2, max_length=150)
    description: str | None = Field(default=None, min_length=5)
    category: str | None = Field(default=None, min_length=2, max_length=50)
    is_active: bool | None = None


class LabTestCatalogResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    standard_test_name: str
    description: str
    category: str
    is_active: bool
    created_at: datetime
    updated_at: datetime
