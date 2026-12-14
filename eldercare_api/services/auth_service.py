from datetime import datetime, timedelta, timezone
from uuid import UUID, uuid4

from sqlalchemy import func, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from core.config import settings
from core.security import (
    create_access_token,
    generate_refresh_token,
    hash_password,
    hash_refresh_token,
    verify_password,
)
from models import AuthSession, CareGroup, PatientProfile, User
from schemas.auth import (
    AuthResponse,
    OnboardingProfileResponse,
    RegisterRequest,
    RegisterResponse,
    TokenResponse,
    UserResponse,
)


class AuthError(Exception):
    def __init__(self, message: str, status_code: int = 400):
        self.message = message
        self.status_code = status_code
        super().__init__(message)


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


def create_session(
    user_id: int,
    family_id: UUID | None = None,
    absolute_expires_at: datetime | None = None,
) -> tuple[AuthSession, str]:
    now = utc_now()
    family_id = family_id or uuid4()
    absolute_expires_at = absolute_expires_at or (
        now + timedelta(days=settings.refresh_token_absolute_days)
    )

    raw_refresh_token = generate_refresh_token()
    session = AuthSession(
        user_id=user_id,
        family_id=family_id,
        refresh_token_hash=hash_refresh_token(raw_refresh_token),
        last_used_at=now,
        idle_expires_at=min(
            now + timedelta(days=settings.refresh_token_idle_days),
            absolute_expires_at,
        ),
        absolute_expires_at=absolute_expires_at,
    )
    return session, raw_refresh_token


def build_token_response(
    user: User,
    session: AuthSession,
    raw_refresh_token: str,
) -> TokenResponse:
    return TokenResponse(
        access_token=create_access_token(user.id, session.id),
        refresh_token=raw_refresh_token,
        expires_in=settings.access_token_expire_minutes * 60,
    )


def register_user(
    db: Session,
    request: RegisterRequest,
) -> RegisterResponse:
    """
    Create the login account, care group, onboarding patient profiles,
    and the first auth session atomically. Allergies and medical conditions
    are stored directly on each patient profile as JSONB string arrays.

    The supplied verification_id must be a valid, unused phone OTP verification
    with purpose='registration'.
    """
    from services.otp_service import consume_phone_verification

    normalized_email = str(request.email).strip().lower()
    normalized_phone = request.phone_number

    try:
        existing = db.scalar(
            select(User).where(
                (User.email == normalized_email)
                | (User.phone_number == normalized_phone)
            )
        )
        if existing is not None:
            raise AuthError(
                "An account with this email or phone number already exists.",
                409,
            )

        # Validate and consume the single-use phone verification.
        if not consume_phone_verification(
            verification_id=request.verification_id,
            phone_number=normalized_phone,
            purpose="registration",
        ):
            raise AuthError(
                "Phone number verification is missing, expired, or already used. Please verify again.",
                400,
            )

        user = User(
            full_name=" ".join(request.full_name.split()),
            email=normalized_email,
            phone_number=normalized_phone,
            hashed_password=hash_password(request.password),
            is_active=True,
        )
        db.add(user)
        db.flush()

        care_group = CareGroup(
            owner_user_id=user.id,
            care_type=request.care_type.value,
            onboarding_completed_at=utc_now(),
        )
        db.add(care_group)
        db.flush()

        created_profiles: list[PatientProfile] = []

        for profile_data in request.patient_profiles:
            relationship_type = profile_data.relationship.value
            patient_profile = PatientProfile(
                care_group_id=care_group.id,
                linked_user_id=(
                    user.id if relationship_type == "self" else None
                ),
                relationship_type=relationship_type,
                full_name=profile_data.full_name,
                date_of_birth=profile_data.date_of_birth,
                gender=(
                    profile_data.gender.value
                    if profile_data.gender is not None
                    else None
                ),
                blood_group=profile_data.blood_group,
                allergies=profile_data.allergies,
                medical_conditions=profile_data.medical_conditions,
                abha_number=profile_data.abha_number,
                # A user-entered ABHA number is not proof of verification.
                abha_verified=False,
            )
            db.add(patient_profile)
            db.flush()
            created_profiles.append(patient_profile)

        auth_session, raw_refresh_token = create_session(user.id)
        db.add(auth_session)
        db.flush()

        tokens = build_token_response(user, auth_session, raw_refresh_token)

        # Commit all account and onboarding records together.
        db.commit()
        db.refresh(user)

        return RegisterResponse(
            user=UserResponse.model_validate(user),
            care_group_id=care_group.id,
            patient_profiles=[
                OnboardingProfileResponse(
                    id=profile.id,
                    relationship=profile.relationship_type,
                    full_name=profile.full_name,
                )
                for profile in created_profiles
            ],
            onboarding_completed=True,
            tokens=tokens,
        )

    except AuthError:
        db.rollback()
        raise
    except IntegrityError as exc:
        db.rollback()
        raise AuthError(
            "Unable to create the account. The email, phone number, or profile may already exist.",
            409,
        ) from exc
    except Exception:
        db.rollback()
        raise


def login_user(db: Session, identifier: str, password: str) -> AuthResponse:
    normalized_identifier = identifier.strip()
    if "@" in normalized_identifier:
        user = db.scalar(
            select(User).where(User.email == normalized_identifier.lower())
        )
    else:
        user = db.scalar(
            select(User).where(User.phone_number == normalized_identifier)
        )

    if (
        user is None
        or not verify_password(password, user.hashed_password)
        or not user.is_active
    ):
        raise AuthError("Invalid email or phone number or password.", 401)

    try:
        auth_session, raw_refresh_token = create_session(user.id)
        db.add(auth_session)
        db.flush()

        tokens = build_token_response(user, auth_session, raw_refresh_token)
        db.commit()

        return AuthResponse(
            user=UserResponse.model_validate(user),
            tokens=tokens,
        )
    except Exception:
        db.rollback()
        raise


def refresh_tokens(db: Session, raw_refresh_token: str) -> TokenResponse:
    token_hash = hash_refresh_token(raw_refresh_token)
    now = utc_now()

    try:
        current_session = db.scalar(
            select(AuthSession)
            .where(AuthSession.refresh_token_hash == token_hash)
            .with_for_update()
        )

        if current_session is None:
            db.rollback()
            raise AuthError("Invalid refresh token.", 401)

        if current_session.revoked_at is not None:
            db.execute(
                update(AuthSession)
                .where(
                    AuthSession.family_id == current_session.family_id,
                    AuthSession.revoked_at.is_(None),
                )
                .values(revoked_at=now)
            )
            db.commit()
            raise AuthError("Session is no longer valid.", 401)

        if (
            current_session.idle_expires_at <= now
            or current_session.absolute_expires_at <= now
        ):
            current_session.revoked_at = now
            db.commit()
            raise AuthError(
                "Session has expired. Please log in again.",
                401,
            )

        user = db.get(User, current_session.user_id)
        if user is None or not user.is_active:
            current_session.revoked_at = now
            db.commit()
            raise AuthError("Account is not active.", 401)

        replacement, new_raw_token = create_session(
            user_id=user.id,
            family_id=current_session.family_id,
            absolute_expires_at=current_session.absolute_expires_at,
        )
        db.add(replacement)
        db.flush()

        current_session.revoked_at = now
        current_session.replaced_by = replacement.id

        tokens = build_token_response(user, replacement, new_raw_token)
        db.commit()
        return tokens

    except AuthError:
        raise
    except Exception:
        db.rollback()
        raise


def logout_user(db: Session, raw_refresh_token: str) -> bool:
    """Revoke the complete session family associated with a known refresh token."""
    token_hash = hash_refresh_token(raw_refresh_token)
    now = utc_now()

    try:
        auth_session = db.scalar(
            select(AuthSession)
            .where(AuthSession.refresh_token_hash == token_hash)
            .with_for_update()
        )

        if auth_session is None:
            db.rollback()
            raise AuthError("Invalid refresh token.", 401)

        result = db.execute(
            update(AuthSession)
            .where(
                AuthSession.family_id == auth_session.family_id,
                AuthSession.revoked_at.is_(None),
            )
            .values(revoked_at=now)
        )
        db.commit()

        return (result.rowcount or 0) > 0
    except AuthError:
        raise
    except Exception:
        db.rollback()
        raise


def get_authenticated_user(
    db: Session,
    user_id: int,
    session_id: UUID,
) -> User:
    now = utc_now()
    auth_session = db.scalar(
        select(AuthSession).where(
            AuthSession.id == session_id,
            AuthSession.user_id == user_id,
            AuthSession.revoked_at.is_(None),
            AuthSession.idle_expires_at > now,
            AuthSession.absolute_expires_at > now,
        )
    )

    if auth_session is None:
        raise AuthError("Session is no longer valid.", 401)

    user = db.get(User, user_id)
    if user is None or not user.is_active:
        raise AuthError("Account is not active.", 401)

    return user
