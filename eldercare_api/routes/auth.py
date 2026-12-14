from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from core.dependencies import get_current_user
from database import get_db
from models.user import User
from schemas.auth import (
    AuthResponse,
    LoginRequest,
    LogoutRequest,
    MessageResponse,
    RefreshRequest,
    RegisterRequest,
    RegisterResponse,
    TokenResponse,
    UserResponse,
)
from schemas.otp import (
    SendOTPRequest,
    SendOTPResponse,
    VerifyOTPRequest,
    VerifyOTPResponse,
)
from services.auth_service import (
    AuthError,
    login_user,
    logout_user,
    refresh_tokens,
    register_user,
)
from services.otp_service import OTPError, send_otp, verify_otp


router = APIRouter(prefix="/auth", tags=["Authentication"])
DbSession = Annotated[Session, Depends(get_db)]


def raise_auth_http_error(exc: AuthError):
    raise HTTPException(status_code=exc.status_code, detail=exc.message)


def raise_otp_http_error(exc: OTPError):
    raise HTTPException(status_code=exc.status_code, detail=exc.message)


@router.post(
    "/register",
    response_model=RegisterResponse,
    status_code=status.HTTP_201_CREATED,
)
def register(request: RegisterRequest, db: DbSession):
    try:
        return register_user(db=db, request=request)
    except AuthError as exc:
        raise_auth_http_error(exc)
    except OTPError as exc:
        raise_otp_http_error(exc)


@router.post("/login", response_model=AuthResponse)
def login(request: LoginRequest, db: DbSession):
    try:
        return login_user(
            db=db,
            identifier=request.identifier,
            password=request.password,
        )
    except AuthError as exc:
        raise_auth_http_error(exc)


@router.post("/refresh", response_model=TokenResponse)
def refresh(request: RefreshRequest, db: DbSession):
    try:
        return refresh_tokens(db, request.refresh_token)
    except AuthError as exc:
        raise_auth_http_error(exc)


@router.post("/logout", response_model=MessageResponse)
def logout(request: LogoutRequest, db: DbSession):
    try:
        session_revoked = logout_user(db, request.refresh_token)
        if session_revoked:
            return MessageResponse(message="Logged out successfully.")

        return MessageResponse(message="Already logged out.")
    except AuthError as exc:
        raise_auth_http_error(exc)


@router.get("/me", response_model=UserResponse)
def get_me(
    current_user: Annotated[User, Depends(get_current_user)],
):
    return current_user


@router.post("/send-otp", response_model=SendOTPResponse)
def send_otp_route(request: SendOTPRequest):
    try:
        result = send_otp(
            phone_number=request.phone_number,
            purpose=request.purpose.value,
        )
        return SendOTPResponse(**result)
    except OTPError as exc:
        raise_otp_http_error(exc)


@router.post("/verify-otp", response_model=VerifyOTPResponse)
def verify_otp_route(request: VerifyOTPRequest):
    try:
        result = verify_otp(
            phone_number=request.phone_number,
            otp=request.otp,
            purpose=request.purpose.value,
        )
        return VerifyOTPResponse(**result)
    except OTPError as exc:
        raise_otp_http_error(exc)
