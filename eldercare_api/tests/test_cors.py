import pytest
from fastapi.testclient import TestClient

from core.config import Settings, parse_cors_origins
from main import create_app


def _make_settings(**overrides) -> Settings:
    base = {
        "database_url": "postgresql://user:pass@localhost:5432/elder_care",
        "secret_key": "x" * 32,
        "app_env": "production",
        "cors_origins": "",
    }
    base.update(overrides)
    return Settings(**base)


def test_parse_cors_origins_formats_and_deduplicates():
    assert parse_cors_origins("") == []
    assert parse_cors_origins("  ") == []
    assert parse_cors_origins(
        "https://app.vercel.app/, https://app.vercel.app, http://localhost:8080"
    ) == ["https://app.vercel.app", "http://localhost:8080"]
    assert parse_cors_origins('["https://one.vercel.app/", "https://two.com"]') == [
        "https://one.vercel.app",
        "https://two.com",
    ]


@pytest.mark.parametrize(
    "bad_origin",
    [
        "*",
        "https://*.vercel.app",
        "https://app.vercel.app/path",
        "ftp://app.vercel.app",
        "app.vercel.app",
    ],
)
def test_parse_cors_origins_rejects_wildcards_and_invalid_values(bad_origin):
    with pytest.raises(ValueError):
        parse_cors_origins(bad_origin)


def test_production_cors_disabled_when_unconfigured():
    client = TestClient(create_app(_make_settings(app_env="production", cors_origins="")))
    res = client.options(
        "/health",
        headers={
            "Origin": "https://elder-care-poc.vercel.app",
            "Access-Control-Request-Method": "GET",
        },
    )
    assert "access-control-allow-origin" not in res.headers


def test_production_cors_allows_configured_origins_and_blocks_others():
    app = create_app(
        _make_settings(
            app_env="production",
            cors_origins="https://elder-care-poc.vercel.app, https://custom.example.com/",
        )
    )
    client = TestClient(app)

    allowed = client.options(
        "/api/v1/auth/login",
        headers={
            "Origin": "https://elder-care-poc.vercel.app",
            "Access-Control-Request-Method": "POST",
            "Access-Control-Request-Headers": "Authorization, Content-Type",
        },
    )
    assert allowed.status_code == 200
    assert allowed.headers.get("access-control-allow-origin") == "https://elder-care-poc.vercel.app"

    actual = client.get(
        "/health",
        headers={"Origin": "https://elder-care-poc.vercel.app"},
    )
    assert actual.status_code == 200
    assert actual.headers.get("access-control-allow-origin") == "https://elder-care-poc.vercel.app"
    assert "Retry-After" in actual.headers.get("access-control-expose-headers", "")

    blocked = client.options(
        "/api/v1/auth/login",
        headers={
            "Origin": "https://evil.example.com",
            "Access-Control-Request-Method": "POST",
        },
    )
    assert "access-control-allow-origin" not in blocked.headers


def test_development_cors_retains_localhost_regex_and_configured_origins():
    app = create_app(
        _make_settings(
            app_env="development",
            cors_origins="https://elder-care-poc.vercel.app",
        )
    )
    client = TestClient(app)

    local_res = client.get("/health", headers={"Origin": "http://127.0.0.1:9000"})
    assert local_res.status_code == 200
    assert local_res.headers.get("access-control-allow-origin") == "http://127.0.0.1:9000"

    vercel_res = client.get(
        "/health", headers={"Origin": "https://elder-care-poc.vercel.app"}
    )
    assert vercel_res.status_code == 200
    assert vercel_res.headers.get("access-control-allow-origin") == "https://elder-care-poc.vercel.app"
