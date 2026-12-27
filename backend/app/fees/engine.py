"""Fee engine v2: provider fee + IMTT by payment kind, from a versioned rule table.

The same algorithm runs on the phone (lib/core/fees/fee_engine.dart); both are
checked against fee_cases.json so they never drift.
"""
import json
import os
from functools import lru_cache

FEES_DIR = os.path.dirname(__file__)


@lru_cache(maxsize=1)
def load_rules() -> dict:
    with open(os.path.join(FEES_DIR, "tariffs.json"), encoding="utf-8") as f:
        return json.load(f)


def _pct(amount: int, bp: int) -> int:
    """Basis points of an amount in cents, rounded half-up to the cent."""
    return (amount * bp + 5000) // 10000


def _find(rules: dict, provider: str, kind: str, currency: str):
    exact = wild = None
    for r in rules.get("rules", []):
        if r.get("provider") != provider or r.get("kind") != kind:
            continue
        if r.get("currency") == currency:
            exact = exact or r
        elif r.get("currency") == "*":
            wild = wild or r
    return exact or wild


def _fee(amount: int, fee: dict) -> int:
    tiers = fee.get("tiers") or []
    for bound, cents in tiers:
        if amount <= bound:
            return cents
    value = _pct(amount, fee.get("percent_bp", 0)) + fee.get("flat_cents", 0)
    if "min_cents" in fee:
        value = max(value, fee["min_cents"])
    if "max_cents" in fee:
        value = min(value, fee["max_cents"])
    return value


def _tax(amount: int, tax: dict) -> int:
    bp = tax.get("imtt_bp")
    if not bp or amount < tax.get("exempt_below_cents", 0):
        return 0
    value = _pct(amount, bp)
    return min(value, tax["cap_cents"]) if "cap_cents" in tax else value


def quote(amount_cents: int, provider: str, kind: str, currency: str, rules: dict | None = None) -> dict:
    rules = rules if rules is not None else load_rules()
    if amount_cents <= 0:
        return {"fee_cents": 0, "tax_cents": 0, "total_cents": 0, "over_limit": False, "rule_found": True}
    rule = _find(rules, provider, kind, currency)
    if rule is None:
        return {"fee_cents": 0, "tax_cents": 0, "total_cents": amount_cents, "over_limit": False, "rule_found": False}
    fee = _fee(amount_cents, rule.get("fee") or {})
    tax = _tax(amount_cents, rule.get("tax") or {})
    limit = rule.get("limit_cents")
    return {
        "fee_cents": fee,
        "tax_cents": tax,
        "total_cents": amount_cents + fee + tax,
        "over_limit": limit is not None and amount_cents > limit,
        "rule_found": True,
    }
