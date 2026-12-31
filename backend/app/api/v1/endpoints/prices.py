"""ZSE and VFEX closing prices for signed-in phones."""
from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from app.api.v1.endpoints.auth import get_current_user
from app.core.database import get_db
from app.models.user import User
from app.prices import service

router = APIRouter()

# Replaced in tests.
fetch_page = service.http_fetch


def now() -> datetime:
    return datetime.now(timezone.utc)


@router.get("/latest")
def latest_prices(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    service.refresh_if_stale(db, now(), fetch_page)
    rows, boards = service.latest(db)
    last_ok = db.query(service.PriceFetch).filter(service.PriceFetch.ok.is_(True)) \
        .order_by(service.PriceFetch.at.desc()).first()
    return {
        "fetched_at": last_ok.at.isoformat() if last_ok else None,
        "source": "EFE Securities price sheet",
        "boards": {k: v.isoformat() for k, v in boards.items()},
        "prices": [
            {
                "exchange": p.exchange,
                "symbol": p.symbol,
                "name": p.name,
                "close_cents": p.close_cents,
                "close_e4": p.fine_close,
                "change_cents": p.change_cents,
                "change_bp": p.change_bp,
                "board_date": p.board_date.isoformat(),
            }
            for p in sorted(rows, key=lambda p: (p.exchange, p.symbol))
        ],
    }


@router.get("/history")
def price_history(
    exchange: str = Query(..., pattern="^(ZSE|VFEX)$"),
    symbol: str = Query(..., min_length=1, max_length=16),
    days: int = Query(365, ge=1, le=3650),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    since = (now() - timedelta(days=days)).date()
    return [{"board_date": p.board_date.isoformat(), "close_cents": p.close_cents, "close_e4": p.fine_close}
            for p in service.history(db, exchange, symbol.upper(), since)]
