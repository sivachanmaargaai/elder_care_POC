from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from core.config import settings
from routes.auth import router as auth_router
from routes.ai_features import router as ai_features_router
from routes.lab_test_catalog import router as lab_test_catalog_router
from routes.patient_profiles import router as patient_profiles_router
from routes.lab_reports import router as lab_reports_router
from routes.patient_report_history import router as patient_report_history_router
from routes.lab_verification import router as lab_verification_router


app = FastAPI(
    title=settings.app_name,
    description=settings.app_description,
    version=settings.app_version,
    debug=settings.debug,
)

# Configure exact Flutter/web origins through CORS_ORIGINS before deployment.
# Wildcard origins are deliberately not enabled here.
if settings.app_env == "development":
    app.add_middleware(
        CORSMiddleware,
        allow_origins=["http://localhost:3000", "http://localhost:5173"],
        allow_origin_regex=r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$",
        allow_credentials=False,
        allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type"],
    )

app.include_router(auth_router, prefix="/api/v1")
app.include_router(ai_features_router, prefix="/api/v1")
app.include_router(lab_test_catalog_router, prefix="/api/v1")
app.include_router(patient_profiles_router, prefix="/api/v1")
app.include_router(lab_reports_router, prefix="/api/v1")
app.include_router(patient_report_history_router, prefix="/api/v1")
app.include_router(lab_verification_router, prefix="/api/v1")


@app.get("/", tags=["Health"])
def root():
    return {
        "message": f"Welcome to {settings.app_name}",
        "environment": settings.app_env,
        "status": "running",
    }


@app.get("/health", tags=["Health"])
def health_check():
    return {"status": "healthy", "service": settings.app_name}
