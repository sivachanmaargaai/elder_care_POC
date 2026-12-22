# Elder Care API — Complete Postman Testing Suite

Covers **all 36 live FastAPI endpoints** (+ OpenAPI schema and SSE stream variant = **38 requests** across **9 folders**).

## Files
- `eldercare_complete_api.postman_collection.json` — Postman Collection v2.1
- `eldercare_local.postman_environment.json` — Local environment (`http://127.0.0.1:8000`, zero secrets)

## Setup
1. Open **Postman → Import** and import both JSON files.
2. Select the **`Elder Care - Local (127.0.0.1:8000)`** environment.
3. Make sure **PostgreSQL**, **Redis**, and **FastAPI** (`uvicorn main:app --reload --host 0.0.0.0 --port 8000`) are running, and `alembic upgrade head` is applied.

## Recommended Testing Order (Run Requests Manually)
1. **01. Health & OpenAPI** — Confirm server is running and healthy.
2. **02. Authentication & OTP**
   - *Existing account:* Set `identifier` (email/phone) + `password`, run **Login (Password)** (auto-saves `access_token` & `refresh_token`).
   - *New account:* Run **Send OTP** (`debug_otp` auto-captured when `OTP_BYPASS_ENABLED=true`) → **Verify OTP** → **Register New Account**.
   - Run **Get Current User (/me)** and **Refresh Tokens** (rotates refresh token automatically).
   - Run **Logout** **last**.
3. **03. Patient Profiles** — Run **List Owned Patient Profiles** (auto-sets `patient_profile_id`).
4. **04. Lab Reports** — Attach a PDF/JPG/PNG (≤ 10 MB) in **Extract Lab Report**, then attach the **same file** in **Confirm & Save Lab Report**. Run **List Lab Reports** to auto-set `lab_report_id`.
5. **05. Laboratory Verification** — Run **Get Report Verification Status** first (auto-saves `expected_fingerprint`). `POST` verification and `GET` audit require reviewer permission (`403` otherwise).
6. **06. Lab Test Catalog (Admin Only)** — Requires `is_admin = true` (`403` for normal users).
7. **07. Patient Report History & Hybrid AI** — Run **GET Hybrid Analysis** first to auto-capture `llm_context_json`, then test **GET Hybrid Summary** and **POST From Context**.
8. **08. Report Chat (Stateless — Flutter UI)** — Tests `POST /api/v1/chat/report-assistant`.
9. **09. Chatbot AI (Persistent DB — New Branch)** — Run **Create Conversation** (auto-saves `conversation_id`) → **Send Message (JSON)** → **Send Message (SSE Stream)** → **List Messages** → **Delete Conversation**.

## Common Status Codes
| Code | Meaning |
|---|---|
| `200` / `201` / `204` | Success |
| `401` | Missing, invalid, or expired token/credentials |
| `403` | Admin or reviewer role required |
| `404` | Record / profile / conversation not found or not owned |
| `409` | Duplicate catalog entry, stale turn count, or report not eligible for chat |
| `413` | File upload or chat context too large |
| `422` | Validation error or report not verified/ready for chat |
| `429` | OTP resend cooldown active |
| `502` / `504` | OpenAI model failure or timeout |
| `503` | Redis, SMS, or `OPENAI_API_KEY` unavailable |
