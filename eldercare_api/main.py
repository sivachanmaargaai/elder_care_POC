from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from core.config import Settings, settings
from routes.auth import router as auth_router
from routes.ai_features import router as ai_features_router
from routes.lab_test_catalog import router as lab_test_catalog_router
from routes.patient_profiles import router as patient_profiles_router
from routes.lab_reports import router as lab_reports_router
from routes.patient_report_history import router as patient_report_history_router
from routes.lab_verification import router as lab_verification_router
from routes.report_chat import router as report_chat_router
from routes.chatbot import router as chatbot_router


_DEV_CORS_ORIGINS = ["http://localhost:3000", "http://localhost:5173"]
_DEV_CORS_ORIGIN_REGEX = r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$"


def configure_cors(target_app: FastAPI, app_settings: Settings) -> None:
    """Register CORS middleware for local dev or explicitly configured web origins."""
    configured = app_settings.parsed_cors_origins
    is_dev = app_settings.app_env.strip().lower() == "development"
    if is_dev:
        allow_origins = list(dict.fromkeys(_DEV_CORS_ORIGINS + configured))
        origin_regex = _DEV_CORS_ORIGIN_REGEX
    elif configured:
        allow_origins = configured
        origin_regex = None
    else:
        return

    target_app.add_middleware(
        CORSMiddleware,
        allow_origins=allow_origins,
        allow_origin_regex=origin_regex,
        allow_credentials=False,
        allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type"],
        expose_headers=["Retry-After"],
    )


def create_app(app_settings: Settings = settings) -> FastAPI:
    application = FastAPI(
        title=app_settings.app_name,
        description=app_settings.app_description,
        version=app_settings.app_version,
        debug=app_settings.debug,
    )
    configure_cors(application, app_settings)

    application.include_router(auth_router, prefix="/api/v1")
    application.include_router(ai_features_router, prefix="/api/v1")
    application.include_router(lab_test_catalog_router, prefix="/api/v1")
    application.include_router(patient_profiles_router, prefix="/api/v1")
    application.include_router(lab_reports_router, prefix="/api/v1")
    application.include_router(patient_report_history_router, prefix="/api/v1")
    application.include_router(lab_verification_router, prefix="/api/v1")
    application.include_router(report_chat_router, prefix="/api/v1")
    application.include_router(chatbot_router, prefix="/api/v1")

    @application.get("/", tags=["Health"])
    def root():
        return {
            "message": f"Welcome to {app_settings.app_name}",
            "environment": app_settings.app_env,
            "status": "running",
        }

    @application.get("/health", tags=["Health"])
    def health_check():
        return {"status": "healthy", "service": app_settings.app_name}

    return application


app = create_app()
