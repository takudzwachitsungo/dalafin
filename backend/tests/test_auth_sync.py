"""Auth (refresh, password reset) and snapshot sync, against in-memory SQLite.

Run from backend/:  python -m unittest tests.test_auth_sync -v
"""
import os
import sys
import unittest
from datetime import datetime, timedelta, timezone

os.environ.setdefault("DATABASE_URL", "sqlite://")
os.environ.setdefault("SECRET_KEY", "test-secret")
os.environ.setdefault("MINIMAX_API_KEY", "unused")
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))

from fastapi import FastAPI  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402
from sqlalchemy import create_engine  # noqa: E402
from sqlalchemy.orm import sessionmaker  # noqa: E402
from sqlalchemy.pool import StaticPool  # noqa: E402

from passlib.context import CryptContext  # noqa: E402
from app.core import mailer, ratelimit, security  # noqa: E402

# Hashing scheme doesn't matter here; bcrypt 5 (outside Docker's pinned 4.0.1) breaks passlib.
security.pwd_context = CryptContext(schemes=["pbkdf2_sha256"])
from app.core.database import Base, get_db  # noqa: E402
from app.api.v1.endpoints import auth, sync  # noqa: E402
from app.models.user import User  # noqa: E402
from app.models.account_data import PasswordResetCode, UserSnapshot  # noqa: E402,F401


class AuthSyncTest(unittest.TestCase):
    def setUp(self):
        engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
        Base.metadata.create_all(engine, tables=[User.__table__, PasswordResetCode.__table__, UserSnapshot.__table__])
        self.Session = sessionmaker(bind=engine)

        def db():
            s = self.Session()
            try:
                yield s
            finally:
                s.close()

        app = FastAPI()
        app.include_router(auth.router, prefix="/api/v1/auth")
        app.include_router(sync.router, prefix="/api/v1/sync")
        app.dependency_overrides[get_db] = db
        self.client = TestClient(app)

        ratelimit.reset()
        self.sent = []
        self._orig_send = mailer.send_reset_code
        mailer.send_reset_code = lambda email, code: self.sent.append((email, code))

    def tearDown(self):
        mailer.send_reset_code = self._orig_send

    # helpers
    def register(self, email="tk@example.com", password="secret123"):
        r = self.client.post("/api/v1/auth/register", json={"email": email, "password": password, "name": "Tk"})
        self.assertEqual(r.status_code, 201, r.text)

    def login(self, email="tk@example.com", password="secret123"):
        return self.client.post("/api/v1/auth/login", data={"username": email, "password": password})

    def bearer(self, token):
        return {"Authorization": f"Bearer {token}"}

    # refresh
    def test_refresh_gives_new_access_token(self):
        self.register()
        tokens = self.login().json()
        r = self.client.post("/api/v1/auth/refresh", json={"refresh_token": tokens["refresh_token"]})
        self.assertEqual(r.status_code, 200, r.text)
        self.assertTrue(r.json()["access_token"])
        self.assertTrue(r.json()["refresh_token"], "sessions slide: each refresh gives a new refresh token")
        me = self.client.get("/api/v1/auth/me", headers=self.bearer(r.json()["access_token"]))
        self.assertEqual(me.status_code, 200)

    def test_access_token_cannot_refresh(self):
        self.register()
        tokens = self.login().json()
        r = self.client.post("/api/v1/auth/refresh", json={"refresh_token": tokens["access_token"]})
        self.assertEqual(r.status_code, 401)

    def test_refresh_token_is_not_an_access_token(self):
        self.register()
        tokens = self.login().json()
        r = self.client.get("/api/v1/auth/me", headers=self.bearer(tokens["refresh_token"]))
        self.assertEqual(r.status_code, 401)

    # password reset
    def test_forgot_password_answers_the_same_for_unknown_email(self):
        self.register()
        known = self.client.post("/api/v1/auth/forgot-password", json={"email": "tk@example.com"})
        unknown = self.client.post("/api/v1/auth/forgot-password", json={"email": "nobody@example.com"})
        self.assertEqual(known.status_code, 202)
        self.assertEqual(unknown.status_code, 202)
        self.assertEqual(known.json(), unknown.json())
        self.assertEqual(len(self.sent), 1)
        self.assertEqual(self.sent[0][0], "tk@example.com")
        self.assertRegex(self.sent[0][1], r"^\d{6}$")

    def test_reset_with_code_changes_password_once(self):
        self.register()
        self.client.post("/api/v1/auth/forgot-password", json={"email": "TK@example.com "})
        code = self.sent[-1][1]
        body = {"email": "tk@example.com", "code": code, "new_password": "brand-new-pass"}
        r = self.client.post("/api/v1/auth/reset-password", json=body)
        self.assertEqual(r.status_code, 200, r.text)
        self.assertEqual(self.login(password="secret123").status_code, 401)
        self.assertEqual(self.login(password="brand-new-pass").status_code, 200)
        again = self.client.post("/api/v1/auth/reset-password", json=body)
        self.assertEqual(again.status_code, 400, "a code works once")

    def test_wrong_code_is_rejected_and_attempts_are_limited(self):
        self.register()
        self.client.post("/api/v1/auth/forgot-password", json={"email": "tk@example.com"})
        code = self.sent[-1][1]
        wrong = "000000" if code != "000000" else "111111"
        for _ in range(5):
            r = self.client.post("/api/v1/auth/reset-password",
                                 json={"email": "tk@example.com", "code": wrong, "new_password": "brand-new-pass"})
            self.assertEqual(r.status_code, 400)
        r = self.client.post("/api/v1/auth/reset-password",
                             json={"email": "tk@example.com", "code": code, "new_password": "brand-new-pass"})
        self.assertEqual(r.status_code, 400, "locked after 5 wrong tries")

    def test_expired_code_is_rejected(self):
        self.register()
        self.client.post("/api/v1/auth/forgot-password", json={"email": "tk@example.com"})
        code = self.sent[-1][1]
        s = self.Session()
        row = s.query(PasswordResetCode).one()
        row.expires_at = datetime.now(timezone.utc) - timedelta(minutes=1)
        s.commit()
        s.close()
        r = self.client.post("/api/v1/auth/reset-password",
                             json={"email": "tk@example.com", "code": code, "new_password": "brand-new-pass"})
        self.assertEqual(r.status_code, 400)

    def test_new_request_replaces_old_code(self):
        self.register()
        self.client.post("/api/v1/auth/forgot-password", json={"email": "tk@example.com"})
        first = self.sent[-1][1]
        self.client.post("/api/v1/auth/forgot-password", json={"email": "tk@example.com"})
        second = self.sent[-1][1]
        if first != second:
            r = self.client.post("/api/v1/auth/reset-password",
                                 json={"email": "tk@example.com", "code": first, "new_password": "brand-new-pass"})
            self.assertEqual(r.status_code, 400)
        r = self.client.post("/api/v1/auth/reset-password",
                             json={"email": "tk@example.com", "code": second, "new_password": "brand-new-pass"})
        self.assertEqual(r.status_code, 200)

    def test_short_new_password_is_rejected(self):
        self.register()
        self.client.post("/api/v1/auth/forgot-password", json={"email": "tk@example.com"})
        r = self.client.post("/api/v1/auth/reset-password",
                             json={"email": "tk@example.com", "code": self.sent[-1][1], "new_password": "short"})
        self.assertEqual(r.status_code, 422)

    # snapshot sync
    def test_snapshot_round_trip_per_user(self):
        self.register()
        self.register(email="other@example.com")
        tk = self.login().json()["access_token"]
        other = self.login(email="other@example.com").json()["access_token"]

        empty = self.client.get("/api/v1/sync/snapshot", headers=self.bearer(tk))
        self.assertEqual(empty.status_code, 404)

        put = self.client.put("/api/v1/sync/snapshot", headers=self.bearer(tk),
                              json={"data": '{"version":1,"accounts":[]}'})
        self.assertEqual(put.status_code, 200, put.text)
        self.assertIn("updated_at", put.json())

        got = self.client.get("/api/v1/sync/snapshot", headers=self.bearer(tk))
        self.assertEqual(got.status_code, 200)
        self.assertEqual(got.json()["data"], '{"version":1,"accounts":[]}')
        self.assertEqual(self.client.get("/api/v1/sync/snapshot", headers=self.bearer(other)).status_code, 404)

        self.client.put("/api/v1/sync/snapshot", headers=self.bearer(tk), json={"data": '{"version":2}'})
        self.assertEqual(self.client.get("/api/v1/sync/snapshot", headers=self.bearer(tk)).json()["data"], '{"version":2}')

    def test_snapshot_needs_auth(self):
        self.assertEqual(self.client.get("/api/v1/sync/snapshot").status_code, 401)

    def test_snapshot_size_is_capped(self):
        self.register()
        tk = self.login().json()["access_token"]
        r = self.client.put("/api/v1/sync/snapshot", headers=self.bearer(tk), json={"data": "x" * (5 * 1024 * 1024 + 1)})
        self.assertEqual(r.status_code, 413)

    # change password / delete account
    def test_change_password_needs_the_current_one(self):
        self.register()
        tk = self.login().json()["access_token"]
        bad = self.client.post("/api/v1/auth/change-password", headers=self.bearer(tk),
                               json={"current_password": "wrong-one", "new_password": "newsecret9"})
        self.assertEqual(bad.status_code, 400)
        short = self.client.post("/api/v1/auth/change-password", headers=self.bearer(tk),
                                 json={"current_password": "secret123", "new_password": "short"})
        self.assertEqual(short.status_code, 422)
        ok = self.client.post("/api/v1/auth/change-password", headers=self.bearer(tk),
                              json={"current_password": "secret123", "new_password": "newsecret9"})
        self.assertEqual(ok.status_code, 200, ok.text)
        self.assertEqual(self.login(password="secret123").status_code, 401)
        self.assertEqual(self.login(password="newsecret9").status_code, 200)

    def test_change_password_needs_auth(self):
        r = self.client.post("/api/v1/auth/change-password", json={"current_password": "a", "new_password": "newsecret9"})
        self.assertEqual(r.status_code, 401)

    def test_delete_account_removes_user_and_data(self):
        self.register()
        self.register(email="other@example.com")
        tk = self.login().json()["access_token"]
        self.client.put("/api/v1/sync/snapshot", headers=self.bearer(tk), json={"data": "{}"})
        wrong = self.client.request("DELETE", "/api/v1/auth/me", headers=self.bearer(tk), json={"password": "nope-nope"})
        self.assertEqual(wrong.status_code, 400)
        r = self.client.request("DELETE", "/api/v1/auth/me", headers=self.bearer(tk), json={"password": "secret123"})
        self.assertEqual(r.status_code, 204, r.text)
        self.assertEqual(self.login().status_code, 401)
        self.assertEqual(self.login(email="other@example.com").status_code, 200, "others untouched")
        self.assertEqual(self.client.get("/api/v1/sync/snapshot", headers=self.bearer(tk)).status_code, 401)


if __name__ == "__main__":
    unittest.main()
