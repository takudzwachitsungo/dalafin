"""Fee engine v2: golden cases shared with the phone, and the /tariffs endpoint.

Run from backend/:  python -m unittest tests.test_fee_engine -v
"""
import json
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

from app.fees.engine import load_rules, quote, FEES_DIR  # noqa: E402
from app.api.v1.endpoints import tariffs  # noqa: E402

KEYS = ("fee_cents", "tax_cents", "total_cents", "over_limit", "rule_found")


def table(*rules):
    return {"version": 1, "rules": list(rules)}


class FeeEngineTest(unittest.TestCase):
    def test_golden_cases(self):
        with open(os.path.join(FEES_DIR, "fee_cases.json"), encoding="utf-8") as f:
            cases = json.load(f)
        self.assertGreaterEqual(len(cases), 12)
        for c in cases:
            got = quote(c["amount_cents"], c["provider"], c["kind"], c["currency"])
            self.assertEqual({k: got[k] for k in KEYS}, {k: c[k] for k in KEYS}, c)

    def test_tiers_min_and_cap(self):
        tiers = table({"provider": "p", "kind": "k", "currency": "*",
                       "fee": {"tiers": [[200, 5], [500, 12]], "percent_bp": 200}})
        self.assertEqual(quote(500, "p", "k", "USD", tiers)["fee_cents"], 12)
        self.assertEqual(quote(501, "p", "k", "USD", tiers)["fee_cents"], 10)
        minimum = table({"provider": "p", "kind": "k", "currency": "*", "fee": {"percent_bp": 100, "min_cents": 50}})
        self.assertEqual(quote(1000, "p", "k", "USD", minimum)["fee_cents"], 50)
        cap = table({"provider": "p", "kind": "k", "currency": "*", "fee": {}, "tax": {"imtt_bp": 200, "cap_cents": 100}})
        self.assertEqual(quote(10000, "p", "k", "USD", cap)["tax_cents"], 100)

    def test_percent_bands_and_cap(self):
        banded = table({"provider": "p", "kind": "k", "currency": "*",
                        "fee": {"bands": [[500, 0], [20000, 200], [100000, 210]], "max_cents": 1500},
                        "tax": {"bands": [[500, 0], [100000, 200]]}})
        q = lambda a: quote(a, "p", "k", "USD", banded)
        self.assertEqual((q(500)["fee_cents"], q(500)["tax_cents"]), (0, 0))
        self.assertEqual((q(501)["fee_cents"], q(501)["tax_cents"]), (10, 10))
        self.assertEqual(q(20000)["fee_cents"], 400)
        self.assertEqual(q(20001)["fee_cents"], 420)
        self.assertEqual(q(100000)["fee_cents"], 1500, "capped")
        self.assertEqual(q(150000)["tax_cents"], 3000, "above the last band, the last rate applies")

    def test_exact_currency_beats_wildcard(self):
        t = table({"provider": "bank", "kind": "transfer", "currency": "*", "fee": {}, "tax": {"imtt_bp": 0}},
                  {"provider": "bank", "kind": "transfer", "currency": "ZWG", "fee": {}, "tax": {"imtt_bp": 300}})
        self.assertEqual(quote(10000, "bank", "transfer", "ZWG", t)["tax_cents"], 300)
        self.assertEqual(quote(10000, "bank", "transfer", "USD", t)["tax_cents"], 0)

    def test_tariffs_endpoint_etag(self):
        app = FastAPI()
        app.include_router(tariffs.router, prefix="/api/v1/tariffs")
        client = TestClient(app)
        r = client.get("/api/v1/tariffs")
        self.assertEqual(r.status_code, 200)
        self.assertEqual(r.json()["version"], 2026122702)
        self.assertEqual(r.headers["etag"], '"2026122702"')
        r2 = client.get("/api/v1/tariffs", headers={"If-None-Match": '"2026122702"'})
        self.assertEqual(r2.status_code, 304)

    def test_phone_copies_match(self):
        mobile = os.path.abspath(os.path.join(HERE, "..", "..", "mobile"))
        pairs = [("tariffs.json", os.path.join(mobile, "assets", "fees", "tariffs.json")),
                 ("fee_cases.json", os.path.join(mobile, "test", "fixtures", "fee_cases.json"))]
        if not all(os.path.exists(p) for _, p in pairs):
            self.skipTest("phone copies not present")
        for name, phone in pairs:
            with open(os.path.join(FEES_DIR, name), "rb") as a, open(phone, "rb") as b:
                self.assertEqual(a.read().replace(b"\r\n", b"\n"), b.read().replace(b"\r\n", b"\n"), name)

    def test_loaded_table_has_version(self):
        self.assertEqual(load_rules()["version"], 2026122702)


if __name__ == "__main__":
    unittest.main()
