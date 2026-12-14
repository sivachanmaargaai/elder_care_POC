"""Uses an isolated in-memory database; never touches the configured database."""
import unittest
from types import SimpleNamespace

from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import Session
from sqlalchemy.pool import StaticPool
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.ext.compiler import compiles

@compiles(JSONB, "sqlite")
def _sqlite_jsonb(element, compiler, **kw):
    return "JSON"


import models
from core.dependencies import get_current_user
from database import Base, get_db
from models.care_group import CareGroup
from models.patient_profile import PatientProfile
from models.user import User
from routes.patient_profiles import router


class PatientProfilesTest(unittest.TestCase):
    def setUp(self):
        self.engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
        Base.metadata.create_all(self.engine)
        self.db = Session(self.engine)
        for user_id in [1, 2]:
            user = User(id=user_id, full_name=f"User {user_id}", email=f"user{user_id}@example.com", hashed_password="unused")
            self.db.add(user)
            self.db.flush()
            group = CareGroup(owner_user_id=user_id, care_type="myself")
            self.db.add(group)
            self.db.flush()
            self.db.add(PatientProfile(care_group_id=group.id, full_name=f"Patient {user_id}", relationship_type="self"))
        self.db.commit()
        app = FastAPI()
        app.include_router(router, prefix="/api/v1")
        app.dependency_overrides[get_db] = lambda: self.db
        app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(id=1)
        self.app = app
        self.client = TestClient(app)

    def tearDown(self):
        self.client.close()
        self.db.close()
        self.engine.dispose()

    def test_only_current_owners_profiles_are_returned(self):
        response = self.client.get("/api/v1/auth/patient-profiles")
        self.assertEqual(response.status_code, 200)
        data = response.json()
        self.assertEqual(len(data), 1)
        self.assertEqual(data[0]["full_name"], "Patient 1")
        self.assertEqual(set(data[0]), {"id", "full_name", "relationship"})

    def test_no_profiles_is_an_empty_list(self):
        self.app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(id=999)
        self.assertEqual(self.client.get("/api/v1/auth/patient-profiles").json(), [])

    def test_authentication_required(self):
        del self.app.dependency_overrides[get_current_user]
        self.assertEqual(self.client.get("/api/v1/auth/patient-profiles").status_code, 401)


if __name__ == "__main__":
    unittest.main()
