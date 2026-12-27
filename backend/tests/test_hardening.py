"""Production hardening: rate limits, session revocation, email case, config.

Run from backend/:  python -m unittest tests.test_hardening -v
"""
import inspect
import os
import sys
import unittest

os.environ.setdefault("DATABASE_URL", "sqlite://")
os.environ.setdefault("SECRET_KEY", "test-secret")
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))

from fastapi import FastAPI  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402
from passlib.context import CryptContext  # noqa: E402
from sqlalchemy import create_engine  # noqa: E402
from sqlalchemy.orm import sessionmaker  # noqa: E402
from sqlalchemy.pool import StaticPool  # noqa: E402

from app.core import mailer, security  # noqa: E402

security.pwd_context = CryptContext(schemes=["pbkdf2_sha256"])
from app.core import ratelimit  # noqa: E402
from app.core.config import Settings  # noqa: E402
from app.core.database import Base, get_db  # noqa: E402
from app.api.v1 import router as v1  # noqa: E402
from app.api.v1.endpoints import auth, prices, sync, tariffs  # noqa: E402
from app.models.user import User  # noqa: E402
from app.models.account_data import PasswordResetCode, UserSnapshot  # noqa: E402


class HardeningTest(unittest.TestCase):
    def setUp(self):
        engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
        Base.metadata.create_all(engine, tables=[User.__table__, PasswordResetCode.__table__, UserSnapshot.__table__])
        Session = sessionmaker(bind=engine)

        def db():
            s = Session()
            try:
                yield s
            finally:
                s.close()

        app = FastAPI()
        app.include_router(auth.router, prefix="/api/v1/auth")
        app.dependency_overrides[get_db] = db
        self.client = TestClient(app)
        ratelimit.reset()
        self.sent = []
        self._orig = mailer.send_reset_code
        mailer.send_reset_code = lambda email, code: self.sent.append((email, code))

    def tearDown(self):
        mailer.send_reset_code = self._orig
        ratelimit.reset()

    def register(self, email="tk@example.com", password="secret123"):
        return self.client.post("/api/v1/auth/register", json={"email": email, "password": password, "name": "Tk"})

    def login(self, email="tk@example.com", password="secret123"):
        return self.client.post("/api/v1/auth/login", data={"username": email, "password": password})

    def me(self, access):
        return self.client.get("/api/v1/auth/me", headers={"Authorization": f"Bearer {access}"})

    def test_login_locks_after_repeated_failures(self):
        self.register()
        for _ in range(ratelimit.LOGIN_FAILURES):
            self.assertEqual(self.login(password="wrong-one").status_code, 401)
        self.assertEqual(self.login().status_code, 429, "even the right password waits after many wrong ones")

    def test_reset_requests_capped_per_hour(self):
        self.register()
        for _ in range(ratelimit.RESET_REQUESTS + 2):
            self.assertEqual(self.client.post("/api/v1/auth/forgot-password", json={"email": "tk@example.com"}).status_code, 202)
        self.assertEqual(len(self.sent), ratelimit.RESET_REQUESTS, "no endless fresh codes to guess against")

    def test_password_change_ends_other_sessions(self):
        self.register()
        old = self.login().json()
        r = self.client.post("/api/v1/auth/change-password", json={"current_password": "secret123", "new_password": "newsecret123"},
                             headers={"Authorization": f"Bearer {old['access_token']}"})
        self.assertEqual(r.status_code, 200, r.text)
        self.assertEqual(self.me(old["access_token"]).status_code, 401)
        self.assertEqual(self.client.post("/api/v1/auth/refresh", json={"refresh_token": old["refresh_token"]}).status_code, 401)
        mine = r.json()  # the phone that changed it gets a new session and stays signed in
        self.assertEqual(self.me(mine["access_token"]).status_code, 200)
        self.assertEqual(self.client.post("/api/v1/auth/refresh", json={"refresh_token": mine["refresh_token"]}).status_code, 200)

    def test_password_reset_ends_sessions(self):
        self.register()
        old = self.login().json()
        self.client.post("/api/v1/auth/forgot-password", json={"email": "tk@example.com"})
        code = self.sent[-1][1]
        r = self.client.post("/api/v1/auth/reset-password", json={"email": "tk@example.com", "code": code, "new_password": "brandnew123"})
        self.assertEqual(r.status_code, 200)
        self.assertEqual(self.client.post("/api/v1/auth/refresh", json={"refresh_token": old["refresh_token"]}).status_code, 401)

    def test_email_ignores_letter_case(self):
        self.assertEqual(self.register(email="TK@Example.com").status_code, 201)
        self.assertEqual(self.register(email="tk@example.com").status_code, 400)
        self.assertEqual(self.login(email="tk@EXAMPLE.com").status_code, 200)
        self.assertEqual(self.me(self.login().json()["access_token"]).json()["email"], "tk@example.com")


class ConfigAndRoutesTest(unittest.TestCase):
    def test_unused_minimax_key_is_optional(self):
        self.assertFalse(Settings.model_fields["MINIMAX_API_KEY"].is_required())

    def test_short_secret_refused_in_production(self):
        with self.assertRaises(ValueError):
            Settings(DATABASE_URL="sqlite://", SECRET_KEY="short", ENVIRONMENT="production")
        Settings(DATABASE_URL="sqlite://", SECRET_KEY="x" * 40, ENVIRONMENT="production")

    def test_only_routes_the_app_uses(self):
        paths = {r.path for r in v1.api_router.routes}
        self.assertFalse(any(p.startswith("/upload") for p in paths), "anonymous public uploads are gone")
        self.assertIn("/sync/snapshot", paths)

    def test_endpoints_run_off_the_event_loop(self):
        for module in (auth, sync, prices, tariffs):
            for r in module.router.routes:
                self.assertFalse(inspect.iscoroutinefunction(r.endpoint), f"{module.__name__}.{r.endpoint.__name__}")


if __name__ == "__main__":
    unittest.main()
