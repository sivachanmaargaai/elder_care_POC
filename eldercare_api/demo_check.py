r"""Windows USB demo startup. Run with env\Scripts\python.exe demo_check.py."""

import json
import os
import shutil
import socket
import subprocess
import sys
import time
from pathlib import Path
from tempfile import TemporaryFile
from urllib.parse import urlparse
from urllib.request import ProxyHandler, build_opener

from dotenv import load_dotenv
from redis import Redis

ROOT = Path(__file__).resolve().parent
HOST = "127.0.0.1"


def start_if_down(port, command, cwd):
    try:
        with socket.create_connection((HOST, port), timeout=2):
            return
    except (ConnectionRefusedError, TimeoutError):
        pass
    print(f"Starting local service on port {port}...")
    process = subprocess.Popen(
        command, cwd=cwd, creationflags=subprocess.CREATE_NO_WINDOW,
        stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    deadline = time.monotonic() + 60
    while time.monotonic() < deadline:
        if process.poll() is not None:
            raise SystemExit(f"Startup failed on port {port}. Check the service configuration.")
        try:
            with socket.create_connection((HOST, port), timeout=1):
                return
        except (ConnectionRefusedError, TimeoutError):
            time.sleep(0.5)
    raise SystemExit(f"Service on port {port} is still starting. Run this check again.")


def main():
    os.chdir(ROOT)
    load_dotenv(ROOT / ".env")
    from core.config import settings
    from database import engine

    if settings.app_env != "development" or engine.url.host not in (HOST, "localhost", "::1"):
        raise SystemExit("This check is for the local development database only.")
    if not settings.allow_dynamic_synthetic_poc:
        raise SystemExit("Synthetic demo analysis is disabled in the backend configuration.")
    if not os.getenv("OPENAI_API_KEY"):
        raise SystemExit("OpenAI API key is missing.")
    engine.echo = False
    print("Checking local PostgreSQL and file storage...")
    with engine.connect() as db:
        count = db.exec_driver_sql("SELECT count(*) FROM lab_test_catalog WHERE is_active").scalar()
        db.exec_driver_sql("SELECT id FROM lab_reports LIMIT 0")
    if not count:
        raise SystemExit("No active lab catalog entries.")
    folder = Path(settings.lab_report_storage_dir) / "lab-reports"
    folder.mkdir(parents=True, exist_ok=True)
    with TemporaryFile(dir=folder):
        pass
    print(f"PostgreSQL and file storage OK. {count} active catalog entries.")

    url = urlparse(settings.redis_url)
    if url.hostname != HOST or (url.port or 6379) != 6379:
        raise SystemExit("Expected the demo Redis instance on 127.0.0.1 port 6379.")
    redis_dir = ROOT / "Redis-x64-5.0.14.1"
    print("Checking Redis...")
    start_if_down(6379, [redis_dir / "redis-server.exe", "--bind", HOST], redis_dir)
    with Redis.from_url(settings.redis_url, socket_timeout=3, protocol=2) as redis:
        redis.ping()
    print("Redis OK.")
    print("Checking local API...")
    start_if_down(8000, [sys.executable, "-B", "-m", "uvicorn", "main:app",
                         "--host", HOST, "--port", "8000"], ROOT)
    with build_opener(ProxyHandler({})).open("http://127.0.0.1:8000/health", timeout=5) as response:
        health = json.load(response)
    if health != {"status": "healthy", "service": settings.app_name}:
        raise SystemExit("Port 8000 did not return the expected Elder Care health check.")
    print("Local API OK.")

    print("Checking Android USB connection...")
    adb = shutil.which("adb")
    if not adb:
        raise SystemExit("Android platform-tools must be on PATH.")
    device = subprocess.run([adb, "-d", "get-state"], text=True, capture_output=True, timeout=12)
    if device.stdout.strip() != "device":
        raise SystemExit("Connect one USB phone, unlock it and allow USB debugging.")
    for port in (8000, 8001):
        subprocess.run([adb, "-d", "reverse", f"tcp:{port}", "tcp:8000"], check=True, timeout=10)
    probe = ('(printf "GET /health HTTP/1.1\\r\\nHost: localhost\\r\\nConnection: close\\r\\n\\r\\n"; '
             'sleep 1) | toybox nc -w 4 -W 5 127.0.0.1 8001')
    phone = subprocess.check_output([adb, "-d", "shell", probe], text=True, timeout=12)
    if "200 OK" not in phone or settings.app_name not in phone:
        raise SystemExit("USB check failed. Reconnect the phone and run this check again.")
    print("Android to API OK. Checking OpenAI network access...")
    with socket.create_connection(("api.openai.com", 443), timeout=6):
        print("OpenAI network reachable. This check does not submit a report or verify quota.")
    print("Open Elder Care on the phone.")


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        sys.exit(f"Demo check failed ({type(error).__name__}). Check the service named above.")
