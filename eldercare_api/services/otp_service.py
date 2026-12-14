import hashlib
import hmac
import json
import secrets

from redis import Redis
from redis.exceptions import RedisError

from core.config import settings
from core.phone import normalize_phone_number


redis_client = Redis.from_url(
    settings.redis_url,
    decode_responses=True,
    socket_connect_timeout=3,
    socket_timeout=3,
)


class OTPError(Exception):
    def __init__(self, message: str, status_code: int = 400):
        self.message = message
        self.status_code = status_code
        super().__init__(message)


def _otp_key(phone_number: str, purpose: str) -> str:
    return f"otp:{purpose}:{phone_number}"


def _cooldown_key(phone_number: str, purpose: str) -> str:
    return f"otp:cooldown:{purpose}:{phone_number}"


def _verification_key(verification_id: str) -> str:
    return f"phone-verification:{verification_id}"


def _hash_otp(otp: str) -> str:
    # HMAC prevents a Redis dump from enabling trivial offline guessing of 6-digit OTPs.
    return hmac.new(
        settings.secret_key.encode("utf-8"),
        otp.encode("utf-8"),
        hashlib.sha256,
    ).hexdigest()


def _send_sms(phone_number: str, otp: str) -> None:
    """
    SMS provider integration placeholder.

    Configure a real provider before setting OTP_BYPASS_ENABLED=false.
    Do not return success unless the provider confirms the send request.
    """
    raise OTPError("SMS provider is not configured.", 503)


_SEND_OTP_SCRIPT = """
local cooldown_ttl = tonumber(ARGV[1])
local otp_ttl = tonumber(ARGV[2])
local otp_hash = ARGV[3]

local cooldown_set = redis.call('SET', KEYS[1], '1', 'EX', cooldown_ttl, 'NX')
if not cooldown_set then
    return redis.call('TTL', KEYS[1])
end

redis.call('HSET', KEYS[2], 'otp_hash', otp_hash, 'attempts', '0')
redis.call('EXPIRE', KEYS[2], otp_ttl)
return 0
"""


def send_otp(phone_number: str, purpose: str) -> dict:
    phone_number = normalize_phone_number(phone_number)
    otp = f"{secrets.randbelow(10 ** 6):06d}"

    cooldown_key = _cooldown_key(phone_number, purpose)
    otp_key = _otp_key(phone_number, purpose)

    try:
        result = redis_client.eval(
            _SEND_OTP_SCRIPT,
            2,
            cooldown_key,
            otp_key,
            settings.otp_resend_cooldown_seconds,
            settings.otp_expiry_seconds,
            _hash_otp(otp),
        )

        if result > 0:
            raise OTPError(
                f"Please wait {max(int(result), 1)} seconds before requesting another OTP.",
                429,
            )

        if not settings.otp_bypass_enabled:
            try:
                _send_sms(phone_number, otp)
            except Exception:
                redis_client.delete(otp_key, cooldown_key)
                raise

        response = {
            "success": True,
            "message": (
                "OTP generated successfully."
                if settings.otp_bypass_enabled
                else "OTP sent successfully."
            ),
            "expires_in": settings.otp_expiry_seconds,
            "retry_after": settings.otp_resend_cooldown_seconds,
        }

        if settings.otp_bypass_enabled:
            response["debug_otp"] = otp

        return response

    except OTPError:
        raise
    except RedisError as exc:
        raise OTPError(
            "OTP service is temporarily unavailable.",
            503,
        ) from exc


_VERIFY_OTP_SCRIPT = """
local stored_hash = redis.call('HGET', KEYS[1], 'otp_hash')

if not stored_hash then
    return -1
end

local attempts = tonumber(redis.call('HGET', KEYS[1], 'attempts') or '0')
local max_attempts = tonumber(ARGV[2])

if attempts >= max_attempts then
    redis.call('DEL', KEYS[1])
    return -2
end

if stored_hash ~= ARGV[1] then
    attempts = redis.call('HINCRBY', KEYS[1], 'attempts', 1)
    if attempts >= max_attempts then
        redis.call('DEL', KEYS[1])
        return -2
    end
    return 0
end

-- Create the short-lived verification record and consume the OTP atomically.
redis.call('SET', KEYS[2], ARGV[3], 'EX', tonumber(ARGV[4]))
redis.call('DEL', KEYS[1])
return 1
"""


def verify_otp(phone_number: str, otp: str, purpose: str) -> dict:
    phone_number = normalize_phone_number(phone_number)
    verification_id = secrets.token_urlsafe(32)
    verification_data = json.dumps(
        {
            "phone_number": phone_number,
            "purpose": purpose,
        },
        separators=(",", ":"),
    )

    try:
        result = redis_client.eval(
            _VERIFY_OTP_SCRIPT,
            2,
            _otp_key(phone_number, purpose),
            _verification_key(verification_id),
            _hash_otp(otp),
            settings.otp_max_attempts,
            verification_data,
            settings.otp_verification_ttl_seconds,
        )

        if result == -1:
            raise OTPError("OTP has expired or does not exist.", 400)
        if result == -2:
            raise OTPError(
                "Maximum OTP verification attempts exceeded. Request a new OTP.",
                429,
            )
        if result == 0:
            raise OTPError("Invalid OTP.", 400)

        return {
            "success": True,
            "verified": True,
            "message": "Phone number verified successfully.",
            "verification_id": verification_id,
        }

    except OTPError:
        raise
    except RedisError as exc:
        raise OTPError(
            "OTP service is temporarily unavailable.",
            503,
        ) from exc


_CONSUME_VERIFICATION_SCRIPT = """
local value = redis.call('GET', KEYS[1])
if not value then
    return 0
end

local data = cjson.decode(value)
if data.phone_number ~= ARGV[1] or data.purpose ~= ARGV[2] then
    return 0
end

redis.call('DEL', KEYS[1])
return 1
"""


def consume_phone_verification(
    verification_id: str,
    phone_number: str,
    purpose: str,
) -> bool:
    """Atomically validate and consume a single-use phone verification."""
    phone_number = normalize_phone_number(phone_number)

    try:
        result = redis_client.eval(
            _CONSUME_VERIFICATION_SCRIPT,
            1,
            _verification_key(verification_id),
            phone_number,
            purpose,
        )
        return bool(result)
    except RedisError as exc:
        raise OTPError(
            "OTP service is temporarily unavailable.",
            503,
        ) from exc
