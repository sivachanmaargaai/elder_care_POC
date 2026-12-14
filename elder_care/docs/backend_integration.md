# Existing backend API integration

The Flutter app supports the existing FastAPI authentication endpoints only.
No backend routes, migrations, database contents, or environment secrets were changed.

## Run locally in Chrome

Keep the API running on port 8000, then run from the Flutter project:

```powershell
flutter pub get
flutter run -d chrome --web-hostname=localhost --web-port=5173 --dart-define=USE_REAL_AUTH=true --dart-define=API_BASE_URL=http://127.0.0.1:8000
```

The server URL is the origin, without `/api/v1`. The configured Flutter origin
matches the backend's existing development CORS list. Keep the same browser
origin/port when testing session restoration. Web secure storage requires
localhost or HTTPS. Use HTTPS for a deployed API.

For a physical Android device, use the PC's actual LAN IP and the same network.
The debug manifest permits local HTTP; the main manifest includes INTERNET.
The refresh-token store is isolated by API address. Switching API addresses
therefore requires signing in again. Android backup is disabled to avoid
restoring encrypted storage without its device key.

## Connected endpoints

| Endpoint | Usage |
| --- | --- |
| `GET /health` | Development connection check (`API_CHECK=true`) |
| `POST /api/v1/auth/login` | Password login using the entered mobile number |
| `GET /api/v1/auth/me` | Validate the session and load current user details |
| `POST /api/v1/auth/refresh` | Restore/renew sessions; save the rotated refresh token |
| `POST /api/v1/auth/logout` | Revoke the session family, then clear local credentials |
| `POST /api/v1/auth/send-otp` | Request a mobile code with purpose `registration` |
| `POST /api/v1/auth/verify-otp` | Obtain a single-use registration verification ID |
| `POST /api/v1/auth/register` | Submit credentials and all onboarding profiles together |

Only the refresh token is persisted using `flutter_secure_storage`; access
tokens stay in memory. Passwords and registration drafts are not persisted or
logged. Concurrent refresh requests share one operation. Rejected refresh
tokens clear the session and return to sign-in; temporary connection failures
allow retry instead of silently switching to mock authentication.

## Registration

1. Enter name, mobile number, email, a 12–128 character password, and consent.
2. Request/verify the mobile OTP using the backend.
3. Choose care mode and fill/review all selected profiles.
4. Add optional 14-digit ABHA numbers or skip for each profile.
5. Submit `/auth/register`; navigate only after session confirmation.

Registration uses the backend's care types and relationship enums, ISO birth
dates, and arrays for conditions/allergies. Parents mode requires at least one
parent. Custom relationships map to `other_dependent`; the API has no field for
a custom relationship label. ABHA addresses are not accepted in real mode.
ABHA numbers are stored unverified; no ABDM connection is performed.

If verification expires during setup, use **Verify mobile again**, then retry
the final save. Existing entries remain intact. If registration was committed
but session confirmation failed, use **Go to sign in** rather than registering
the same account again.

In local development, if the backend has `OTP_BYPASS_ENABLED=true`, its random
`debug_otp` is shown on the debug OTP screen. It is not always `123456`. No SMS
is sent in bypass mode. Without bypass, the current backend needs a configured
SMS provider; provider errors are shown rather than simulating delivery.

## Not supported by existing endpoints

Email OTP, OTP-based login/session exchange, password reset completion, family
profile fetching/editing, dashboard vitals, document uploads, AI extraction,
and real ABHA verification are not connected. Real registration collects an
email without claiming it has been verified. Health readings, care reminders,
and records remain explicitly identified as sample data.

Omit `USE_REAL_AUTH=true` to run the original mock prototype. Mock login is
never an automatic fallback when real API requests fail.

## Verification

```powershell
flutter analyze
flutter test
```

API tests use an HTTP fake and an in-memory token store, checking request
contracts, rotation, restore/logout, errors, complete registration, and expired
verification retry. Real UI tests cover sign-in, Profile, logout, restart, and
registration. They do not claim to exercise a live PostgreSQL/Redis account or
the device secure-storage plugin. Manually verify real credentials, browser
reload, Profile → Sign out, and a new registration against the running backend.
