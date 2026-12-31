"""Keep share prices fresh: read the price sheet at most every 6 hours."""
import threading
from datetime import date, datetime, timedelta, timezone

import httpx
from sqlalchemy.orm import Session

from app.models.share_price import PriceFetch, SharePrice
from app.prices.efe import parse_pricesheet

SOURCE_URL = "https://www.efesecurities.com/pricesheet"
MIN_GAP = timedelta(hours=6)


def http_fetch() -> str:
    r = httpx.get(SOURCE_URL, headers={"User-Agent": "DalafinPriceReader/1.0"}, timeout=20, follow_redirects=True)
    r.raise_for_status()
    return r.text


def _aware(dt: datetime) -> datetime:
    return dt if dt.tzinfo else dt.replace(tzinfo=timezone.utc)


_refreshing = threading.Lock()


def refresh_if_stale(db: Session, now: datetime, fetch=http_fetch) -> bool:
    """Reads the sheet unless an attempt (good or bad) happened in the last 6 hours.
    Only one request reads it at a time; the others answer with what is stored.
    Returns True when new prices were stored."""
    if not _refreshing.acquire(blocking=False):
        return False
    try:
        return _refresh(db, now, fetch)
    finally:
        _refreshing.release()


def _finest(db: Session, r: dict) -> int:
    """The row's price in 1/10,000. When the sheet only gave two decimals (no trades
    that day), the last finer price stands while it still rounds to the listed one."""
    if r["close_e4_exact"]:
        return r["close_e4"]
    last = (db.query(SharePrice)
            .filter(SharePrice.exchange == r["exchange"], SharePrice.symbol == r["symbol"])
            .order_by(SharePrice.board_date.desc()).first())
    if last is not None and last.close_e4 is not None and (last.close_e4 + 50) // 100 == r["close_cents"]:
        return last.close_e4
    return r["close_e4"]


def _refresh(db: Session, now: datetime, fetch) -> bool:
    last = db.query(PriceFetch).order_by(PriceFetch.at.desc()).first()
    if last is not None and now - _aware(last.at) < MIN_GAP:
        return False
    try:
        rows, dates = parse_pricesheet(fetch())
        if not rows:
            raise ValueError("no prices found on the page")
    except Exception as e:  # network, HTTP or a changed page: keep the last good board
        db.add(PriceFetch(at=now, ok=False, rows=0, error=str(e)[:500]))
        db.commit()
        return False
    today = now.date()
    try:
        for parsed in rows:
            r = {k: v for k, v in parsed.items() if k != "close_e4_exact"}
            r["close_e4"] = _finest(db, parsed)
            board = dates.get(r["exchange"], today)
            existing = db.get(SharePrice, (r["exchange"], r["symbol"], board))
            if existing is None:
                db.add(SharePrice(board_date=board, **r))
            else:
                for k in ("name", "close_cents", "close_e4", "change_cents", "change_bp"):
                    setattr(existing, k, r[k])
        db.add(PriceFetch(at=now, ok=True, rows=len(rows)))
        db.commit()
    except Exception as e:  # a value the table can't hold: keep the last good board
        db.rollback()
        db.add(PriceFetch(at=now, ok=False, rows=0, error=f"saving: {e}"[:500]))
        db.commit()
        return False
    return True


def latest(db: Session):
    """Each counter's newest close, and each exchange's newest board date."""
    newest = {}
    for p in db.query(SharePrice).order_by(SharePrice.board_date.asc()).all():
        newest[(p.exchange, p.symbol)] = p
    boards = {}
    for p in newest.values():
        if p.exchange not in boards or p.board_date > boards[p.exchange]:
            boards[p.exchange] = p.board_date
    return list(newest.values()), boards


def history(db: Session, exchange: str, symbol: str, since: date):
    return (db.query(SharePrice)
            .filter(SharePrice.exchange == exchange, SharePrice.symbol == symbol, SharePrice.board_date >= since)
            .order_by(SharePrice.board_date.asc()).all())
