"""The bill catalog (Netflix, Spotify, DStv… with plans and prices) and its /bills endpoint.

Run from backend/:  python -m unittest tests.test_bills -v
"""
import inspect
import os
import sys
import unittest

os.environ.setdefault("DATABASE_URL", "sqlite://")
os.environ.setdefault("SECRET_KEY", "test-secret")
os.environ.setdefault("MINIMAX_API_KEY", "unused")
HERE = os.path.dirname(__file__)
sys.path.insert(0, os.path.abspath(os.path.join(HERE, "..")))

from fastapi import FastAPI  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from app.api.v1.endpoints import bills  # noqa: E402
from app.api.v1.router import api_router  # noqa: E402
from app.bills import BILLS_DIR, load_catalog  # noqa: E402

# The phone's categories (expenseCategories in log_spend_screen.dart).
CATEGORIES = {
    "Food & Dining", "Groceries", "Transport", "Airtime & Data", "Bills & Utilities", "Rent", "School fees",
    "Family support", "Gifts & Birthdays", "Entertainment", "Shopping", "Health & Fitness", "Other",
}


def service(service_id):
    return next(s for s in load_catalog()["services"] if s["id"] == service_id)


def prices(service_id):
    return [(p["id"], p["price_cents"]) for p in service(service_id)["plans"]]


class BillsTest(unittest.TestCase):
    def client(self):
        app = FastAPI()
        app.include_router(api_router, prefix="/api/v1")
        return TestClient(app)

    def test_bills_served_with_etag(self):
        r = self.client().get("/api/v1/bills")
        self.assertEqual(r.status_code, 200)
        self.assertEqual(r.json(), load_catalog())
        self.assertEqual(r.headers["etag"], '"2"')
        self.assertEqual(r.headers["cache-control"], "public, max-age=3600")

    def test_bills_304_when_unchanged(self):
        r = self.client().get("/api/v1/bills", headers={"If-None-Match": '"2"'})
        self.assertEqual(r.status_code, 304)
        self.assertEqual(r.content, b"")

    def test_version_and_date(self):
        self.assertEqual((load_catalog()["version"], load_catalog()["checked_on"]), (2, "2026-12-31"))

    def test_spotify_plans_and_prices(self):
        self.assertEqual(prices("spotify"), [("student", 169), ("individual", 329), ("duo", 449), ("family", 579)])

    def test_netflix_prices(self):
        self.assertEqual([c for _, c in prices("netflix")], [299, 399, 799, 999])

    def test_dstv_starlink_icloud_prices(self):
        self.assertEqual([c for _, c in prices("dstv")], [900, 2000, 3000, 3200, 6000])
        self.assertEqual([c for _, c in prices("starlink")], [3000, 5000])
        self.assertEqual([c for _, c in prices("icloud")], [99, 349, 1199])

    def test_chess_and_starlink_priority_prices(self):
        self.assertEqual(prices("chess_com"), [("gold", 699), ("platinum", 1099), ("diamond", 1699)])
        self.assertEqual(prices("starlink_priority"),
                         [("40_gb_telone", 11500), ("40_gb_aura", 12000), ("1_tb_direct", 10100)])

    def test_unconfirmed_prices_are_null_and_have_no_source(self):
        for s in load_catalog()["services"]:
            priced = {p["price_cents"] is not None for p in s["plans"]}
            self.assertEqual(len(priced), 1, f"{s['id']}: all plans priced, or none")
            self.assertEqual(s["source"] is not None, priced == {True}, s["id"])

    def test_every_service_has_a_plan_and_a_known_category(self):
        services = load_catalog()["services"]
        self.assertEqual(len({s["id"] for s in services}), len(services))
        for s in services:
            self.assertTrue(s["plans"], s["id"])
            self.assertEqual(len({p["id"] for p in s["plans"]}), len(s["plans"]), s["id"])
            self.assertIn(s["category"], CATEGORIES, s["id"])
            self.assertEqual(s["currency"], "USD", s["id"])

    def test_phone_copy_matches(self):
        phone = os.path.abspath(os.path.join(HERE, "..", "..", "mobile", "assets", "bills", "catalog.json"))
        if not os.path.exists(os.path.dirname(os.path.dirname(phone))):
            self.skipTest("phone copy not present")
        with open(os.path.join(BILLS_DIR, "catalog.json"), "rb") as a, open(phone, "rb") as b:
            self.assertEqual(a.read().replace(b"\r\n", b"\n"), b.read().replace(b"\r\n", b"\n"))

    def test_endpoint_runs_off_the_event_loop(self):
        for r in bills.router.routes:
            self.assertFalse(inspect.iscoroutinefunction(r.endpoint))


if __name__ == "__main__":
    unittest.main()
