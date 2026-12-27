from sqlalchemy import Boolean, Column, Date, DateTime, Integer, String, Text

from app.core.database import Base


class SharePrice(Base):
    """A counter's closing price on one board date (ZSE in ZiG cents, VFEX in USD cents)."""
    __tablename__ = "share_prices"

    exchange = Column(String(8), primary_key=True)
    symbol = Column(String(16), primary_key=True)
    board_date = Column(Date, primary_key=True)
    name = Column(String(200), nullable=False)
    close_cents = Column(Integer, nullable=False)
    change_cents = Column(Integer, nullable=False, default=0)
    change_bp = Column(Integer, nullable=False, default=0)


class PriceFetch(Base):
    """Each attempt to read the price sheet, so we never read it more than every 6 hours."""
    __tablename__ = "price_fetches"

    id = Column(Integer, primary_key=True, autoincrement=True)
    at = Column(DateTime(timezone=True), nullable=False, index=True)
    ok = Column(Boolean, nullable=False)
    rows = Column(Integer, nullable=False, default=0)
    error = Column(Text, nullable=True)
