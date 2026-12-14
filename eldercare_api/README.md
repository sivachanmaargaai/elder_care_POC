# Elder Care API – Backend Server Setup

## 1. Project Overview

Elder Care API is the backend service for the Elder Care Management System.

**Technology Stack**

- Python
- FastAPI
- PostgreSQL
- SQLAlchemy
- Alembic
- JWT Authentication
- Redis – OTP storage

## 2. Prerequisites

Install the following software before setting up the backend:

| Software | Purpose |
|---|---|
| Python 3.10+ | Backend runtime |
| PostgreSQL | Relational database |
| Redis | OTP storage |
| Git | Source code management |
| VS Code / PyCharm | Development environment |

Verify the installations:

```bash
python --version
pip --version
psql --version
redis-server --version
```

## 3. Clone the Repository

Clone the Elder Care backend repository:

```bash
git clone <BACKEND_REPOSITORY_URL>
```

Navigate into the backend directory:

```bash
cd <BACKEND_PROJECT_DIRECTORY>
```

## 4. Create a Python Virtual Environment

Create a virtual environment:

```bash
python -m venv venv
```

Activate it.

**Windows:**

```bash
venv\Scripts\activate
```

**Linux / macOS:**

```bash
source venv/bin/activate
```

Upgrade pip:

```bash
python -m pip install --upgrade pip
```

## 5. Install Backend Dependencies

Install the required Python packages:

```bash
pip install -r requirements.txt
```

Ensure that all dependencies are installed successfully.

## 6. PostgreSQL Database Setup

Make sure PostgreSQL is installed and running.

Open PostgreSQL using pgAdmin or the PostgreSQL command line.

Create the Elder Care database:

```sql
CREATE DATABASE elder_care;
```

Verify that the database has been created successfully.

### Database Connection

The backend uses the following connection format:

```text
postgresql://USERNAME:PASSWORD@HOST:PORT/DATABASE_NAME
```

Example:

```text
postgresql://postgres:YOUR_PASSWORD@localhost:5432/elder_care
```

If your password contains special characters such as `@`, URL-encode them. For example, `@` becomes `%40`.

## 7. Environment Configuration

Create a `.env` file in the backend root directory.

Configure the following environment variables:

```env
# Application
APP_NAME=Elder Care API
APP_DESCRIPTION=API for Elder Care Management System
APP_VERSION=1.0.0
APP_ENV=development
DEBUG=True

# PostgreSQL Database
DATABASE_URL=postgresql://postgres:YOUR_PASSWORD@localhost:5432/elder_care

# Security
SECRET_KEY=GENERATE_A_NEW_SECURE_SECRET_KEY

# Token Configuration
ACCESS_TOKEN_EXPIRE_MINUTES=15
REFRESH_TOKEN_IDLE_DAYS=7
REFRESH_TOKEN_ABSOLUTE_DAYS=30

# JWT Configuration
JWT_ISSUER=elder-care-api
JWT_AUDIENCE=elder-care-mobile

# OTP Configuration
OTP_BYPASS_ENABLED=true
OTP_EXPIRY_MINUTES=5
OTP_MAX_ATTEMPTS=5
OTP_RESEND_COOLDOWN_SECONDS=60
OTP_LENGTH=6
```

### Generate a Secure Secret Key

Generate a new secret key using:

```bash
python -c "import secrets; print(secrets.token_urlsafe(64))"
```

Copy the generated value into `SECRET_KEY`.

**Important:**

- Never share your production secret key.
- Never commit `.env` to the repository.
- Keep `OTP_BYPASS_ENABLED=true` only for local development and testing.
- Disable OTP bypass in production.

### Redis Configuration

OTP records are stored in Redis rather than PostgreSQL.

Make sure Redis is running and configure the Redis connection using the environment variable expected by the backend configuration.

Refer to `core/config.py` for the exact Redis setting name and default value.

## 8. Database Migration

Elder Care uses Alembic for database schema management.

After configuring the database connection, run:

```bash
alembic upgrade head
```

This applies all available database migrations.

To check the current migration version:

```bash
alembic current
```

To view migration history:

```bash
alembic history
```

**Note:** Make sure the PostgreSQL database exists before running migrations.

## 9. Start the Backend Server

Start the FastAPI application using the configured application entry point.

Example:

```bash
uvicorn main:app --reload --host 0.0.0.0 --port 8000
```

If the FastAPI application is located in a different Python module, adjust `main:app` accordingly.

The server will start at:

```text
http://localhost:8000
```

## 10. Verify the Server

After starting the server, open the following URLs.

**API Base URL**

```text
http://localhost:8000
```

**Swagger API Documentation**

```text
http://localhost:8000/docs
```

**OpenAPI JSON Specification**

```text
http://localhost:8000/openapi.json
```

If Swagger UI loads successfully and displays the available endpoints, the API documentation is accessible.

## 11. Authentication Configuration

The backend supports the following authentication configuration:

| Configuration | Value |
|---|---|
| Access token type | JWT |
| JWT algorithm | HS256 |
| Access token expiry | 15 minutes |
| Refresh token idle expiry | 7 days |
| Refresh token absolute expiry | 30 days |
| OTP expiry | 5 minutes |
| OTP length | 6 digits |
| Maximum OTP attempts | 5 |
| OTP resend cooldown | 60 seconds |

Refresh tokens are stored securely as hashes in PostgreSQL. OTP records are stored in Redis.

## 12. Common Issues

| Issue | Possible Solution |
|---|---|
| PostgreSQL connection failed | Verify PostgreSQL is running and check `DATABASE_URL`. |
| Database does not exist | Create the `elder_care` database. |
| Module not found | Activate the virtual environment and install requirements. |
| Alembic migration failed | Verify database credentials and migration configuration. |
| Redis connection failed | Start Redis and verify its connection configuration. |
| JWT authentication failed | Verify `SECRET_KEY`, issuer and audience settings. |
| Port 8000 already in use | Stop the existing process or use another port. |

## 13. Git and Environment File Safety

Ensure the following entries are included in `.gitignore`:

```gitignore
.env
venv/
__pycache__/
*.py[cod]
.pytest_cache/
```

Do not commit:

- Database passwords
- Secret keys
- Access tokens
- Refresh tokens
- OTP values
- Production environment variables

---

## Setup Complete

The Elder Care backend server is ready for local development once the dependencies, PostgreSQL database, Redis service, environment configuration, and migrations have been successfully configured.

**API Documentation:** `http://localhost:8000/docs`

**OpenAPI Specification:** `http://localhost:8000/openapi.json`


## Database Migration Commands

Elder Care uses Alembic to manage database schema changes.

### Initial Database Setup

After creating the PostgreSQL database and configuring `.env`, execute:

```bash
alembic upgrade head
```

This applies all existing migrations to the database.

### Creating a New Migration

Whenever you modify SQLAlchemy models or add new tables or columns, generate a migration:

```bash
alembic revision --autogenerate -m "describe your changes"
```

Review the generated migration file before applying it.

Apply the migration:

```bash
alembic upgrade head
```

### Useful Alembic Commands

Check the current database revision:

```bash
alembic current
```

View migration history:

```bash
alembic history
```

Roll back the latest migration:

```bash
alembic downgrade -1
```

**Important:** Developers setting up the project for the first time should run `alembic upgrade head`. They should not generate a new revision unless they have made database model changes.