"""Share prices read from EFE Securities' public price sheet.

Run from backend/:  python -m unittest tests.test_prices -v
"""
import os
import sys
import unittest
from datetime import date, datetime, timedelta, timezone

os.environ.setdefault("DATABASE_URL", "sqlite://")
os.environ.setdefault("SECRET_KEY", "test-secret")
os.environ.setdefault("MINIMAX_API_KEY", "unused")
HERE = os.path.dirname(__file__)
sys.path.insert(0, os.path.abspath(os.path.join(HERE, "..")))

from fastapi import FastAPI  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402
from passlib.context import CryptContext  # noqa: E402
from sqlalchemy import create_engine  # noqa: E402
from sqlalchemy.orm import sessionmaker  # noqa: E402
from sqlalchemy.pool import StaticPool  # noqa: E402

from app.core import security  # noqa: E402

security.pwd_context = CryptContext(schemes=["pbkdf2_sha256"])
from app.core.database import Base, get_db  # noqa: E402
from app.api.v1.endpoints import auth, prices  # noqa: E402
from app.models.user import User  # noqa: E402
from app.models.share_price import SharePrice, PriceFetch  # noqa: E402
from app.prices import service  # noqa: E402
from app.prices.efe import parse_pricesheet  # noqa: E402

with open(os.path.join(HERE, "fixtures", "efe_pricesheet.html"), encoding="utf-8") as f:
    SHEET = f.read()

NOW = datetime(2026, 12, 27, 9, 0, tzinfo=timezone.utc)


class ParserTest(unittest.TestCase):
    def setUp(self):
        self.rows, self.dates = parse_pricesheet(SHEET)
        self.by = {(r["exchange"], r["symbol"]): r for r in self.rows}

    def test_parses_zse_and_vfex_rows(self):
        dlta = self.by[("ZSE", "DLTA")]
        self.assertEqual((dlta["close_cents"], dlta["change_cents"], dlta["change_bp"]), (326995, -58, -2))
        self.assertEqual(dlta["name"], "Delta Corporation Limited")
        self.assertEqual(self.by[("ZSE", "CBZ")]["close_cents"], 480000)
        self.assertEqual(self.by[("ZSE", "SEED")]["close_cents"], 42500, ".ZW suffix is still ZSE")
        cmc = self.by[("VFEX", "CMC")]
        self.assertEqual((cmc["close_cents"], cmc["change_cents"], cmc["change_bp"]), (2419, -38, -153))
        self.assertEqual(self.by[("VFEX", "AXIA")]["close_cents"], 17)
        self.assertEqual({r["exchange"] for r in self.rows}, {"ZSE", "VFEX"}, "FINSEC is left out")

    def test_board_dates(self):
        self.assertEqual(self.dates, {"ZSE": date(2026, 12, 24), "VFEX": date(2026, 12, 24)})

    def test_summary_widgets_ignored(self):
        self.assertFalse(any("ARIANA" in r["symbol"] for r in self.rows))

    def test_blank_rows_skipped(self):
        self.assertNotIn(("ZSE", "AFDS"), self.by)


class ServiceAndApiTest(unittest.TestCase):
    def setUp(self):
        engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
        Base.metadata.create_all(engine, tables=[User.__table__, SharePrice.__table__, PriceFetch.__table__])
        self.Session = sessionmaker(bind=engine)
        self.fetches = 0

        def db():
            s = self.Session()
            try:
                yield s
            finally:
                s.close()

        app = FastAPI()
        app.include_router(auth.router, prefix="/api/v1/auth")
        app.include_router(prices.router, prefix="/api/v1/prices")
        app.dependency_overrides[get_db] = db
        self.client = TestClient(app)
        self.page = SHEET
        prices.fetch_page = self.fake_fetch
        prices.now = lambda: NOW

    def fake_fetch(self):
        self.fetches += 1
        return self.page

    def token(self):
        self.client.post("/api/v1/auth/register", json={"email": "tk@example.com", "password": "secret123", "name": "Tk"})
        r = self.client.post("/api/v1/auth/login", data={"username": "tk@example.com", "password": "secret123"})
        return {"Authorization": f"Bearer {r.json()['access_token']}"}

    def test_empty_page_is_a_failure(self):
        db = self.Session()
        self.assertTrue(service.refresh_if_stale(db, NOW, self.fake_fetch))
        self.page = "<html></html>"
        self.assertFalse(service.refresh_if_stale(db, NOW + timedelta(hours=7), self.fake_fetch))
        last = db.query(PriceFetch).order_by(PriceFetch.at.desc()).first()
        self.assertFalse(last.ok)
        self.assertEqual(db.query(SharePrice).count(), 6, "old prices kept")

    def test_refresh_at_most_every_six_hours(self):
        db = self.Session()
        service.refresh_if_stale(db, NOW, self.fake_fetch)
        service.refresh_if_stale(db, NOW + timedelta(hours=1), self.fake_fetch)
        self.assertEqual(self.fetches, 1)
        service.refresh_if_stale(db, NOW + timedelta(hours=6, minutes=1), self.fake_fetch)
        self.assertEqual(self.fetches, 2)

    def test_failed_fetch_also_waits(self):
        db = self.Session()

        def boom():
            self.fetches += 1
            raise OSError("down")

        self.assertFalse(service.refresh_if_stale(db, NOW, boom))
        self.assertFalse(service.refresh_if_stale(db, NOW + timedelta(hours=1), boom))
        self.assertEqual(self.fetches, 1, "don't hammer a site that is down")

    def test_long_symbols_fit(self):
        # VFEX lists ARIANA-RESOURCES-PLC (20 characters); Postgres enforces the length, SQLite doesn't.
        self.assertGreaterEqual(SharePrice.__table__.c.symbol.type.length, 40)

    def test_storage_error_is_recorded_as_failure(self):
        db = self.Session()
        real_commit = db.commit
        calls = {"n": 0}

        def flaky():
            calls["n"] += 1
            if calls["n"] == 1:
                raise RuntimeError("value too long")
            real_commit()

        db.commit = flaky
        self.assertFalse(service.refresh_if_stale(db, NOW, self.fake_fetch))
        db.commit = real_commit
        last = db.query(PriceFetch).one()
        self.assertFalse(last.ok)
        self.assertIn("value too long", last.error)
        self.assertEqual(db.query(SharePrice).count(), 0)

    def test_latest_and_history_endpoints(self):
        self.assertEqual(self.client.get("/api/v1/prices/latest").status_code, 401)
        h = self.token()
        db = self.Session()
        db.add(SharePrice(exchange="ZSE", symbol="DLTA", board_date=date(2026, 12, 23), name="Delta",
                          close_cents=320000, change_cents=0, change_bp=0))
        db.commit()
        r = self.client.get("/api/v1/prices/latest", headers=h)
        self.assertEqual(r.status_code, 200, r.text)
        body = r.json()
        self.assertEqual(body["boards"], {"ZSE": "2026-12-24", "VFEX": "2026-12-24"})
        dlta = [p for p in body["prices"] if p["symbol"] == "DLTA"]
        self.assertEqual(len(dlta), 1)
        self.assertEqual(dlta[0]["close_cents"], 326995)
        self.assertEqual(dlta[0]["board_date"], "2026-12-24")
        hist = self.client.get("/api/v1/prices/history?exchange=ZSE&symbol=DLTA&days=30", headers=h).json()
        self.assertEqual([x["board_date"] for x in hist], ["2026-12-23", "2026-12-24"])
        self.assertEqual(self.client.get("/api/v1/prices/history?exchange=ZSE&symbol=DLTA").status_code, 401)


if __name__ == "__main__":
    unittest.main()
