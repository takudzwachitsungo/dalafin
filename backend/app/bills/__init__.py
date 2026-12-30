"""Bills people pay every month, with their plans and prices.

Kept by hand in catalog.json: raise "version" and set "checked_on" when prices change.
A null price means none could be confirmed for Zimbabwe, so the person types their own.
"""
import json
import os
from functools import lru_cache

BILLS_DIR = os.path.dirname(__file__)


@lru_cache(maxsize=1)
def load_catalog() -> dict:
    with open(os.path.join(BILLS_DIR, "catalog.json"), encoding="utf-8") as f:
        return json.load(f)
