from sqlalchemy import Boolean, Column, Date, DateTime, Integer, String, Text

from app.core.database import Base


class SharePrice(Base):
    """A counter's closing price on one board date (ZSE in ZiG cents, VFEX in USD cents)."""
    __tablename__ = "share_prices"

    exchange = Column(String(8), primary_key=True)
    symbol = Column(String(40), primary_key=True)
    board_date = Column(Date, primary_key=True)
    name = Column(String(200), nullable=False)
    close_cents = Column(Integer, nullable=False)
    close_e4 = Column(Integer, nullable=True)  # 1/10,000 of a ZiG or dollar; null on boards saved before it was kept
    change_cents = Column(Integer, nullable=False, default=0)
    change_bp = Column(Integer, nullable=False, default=0)

    @property
    def fine_close(self) -> int:
        return self.close_e4 if self.close_e4 is not None else self.close_cents * 100


class PriceFetch(Base):
    """Each attempt to read the price sheet, so we never read it more than every 6 hours."""
    __tablename__ = "price_fetches"

    id = Column(Integer, primary_key=True, autoincrement=True)
    at = Column(DateTime(timezone=True), nullable=False, index=True)
    ok = Column(Boolean, nullable=False)
    rows = Column(Integer, nullable=False, default=0)
    error = Column(Text, nullable=True)
