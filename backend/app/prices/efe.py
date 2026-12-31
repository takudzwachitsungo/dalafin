"""Parse EFE Securities' public price sheet (https://www.efesecurities.com/pricesheet).

The page lists ZSE (ZiG), VFEX (USD) and FINSEC boards as HTML tables. The
exchange comes from each company's link (/companies/zse/…), because symbol
suffixes are inconsistent (.zw, .ZW, .VX, .BX).

ZSE prices are listed in ZiG cents (3,150.00 is ZiG 31.50) even though the page
labels them ZWG. VFEX prices are in dollars.
"""
import re
from datetime import date, datetime
from html.parser import HTMLParser

_EXCHANGES = {"zse": "ZSE", "vfex": "VFEX"}
_CENTS_PER_UNIT = {"ZSE": 1, "VFEX": 100}
_DATE = re.compile(r"(Zimbabwe Stock Exchange|Victoria Falls Stock Exchange) Market Summary.{0,600}?"
                   r"Closing Board \((\d{1,2} [A-Za-z]{3} \d{4})\)", re.S)
_NAMES = {"Zimbabwe Stock Exchange": "ZSE", "Victoria Falls Stock Exchange": "VFEX"}


class _Rows(HTMLParser):
    def __init__(self):
        super().__init__()
        self.rows, self._row, self._cell, self._link = [], None, None, None

    def handle_starttag(self, tag, attrs):
        if tag == "tr":
            self._row, self._link = [], None
        elif tag == "td" and self._row is not None:
            self._cell = []
        elif tag == "a" and self._row is not None:
            href = dict(attrs).get("href") or ""
            m = re.search(r"/companies/([a-z]+)/", href)
            if m:
                self._link = m.group(1)

    def handle_endtag(self, tag):
        if tag == "td" and self._cell is not None and self._row is not None:
            self._row.append(" ".join("".join(self._cell).split()))
            self._cell = None
        elif tag == "tr" and self._row is not None:
            self.rows.append((self._link, self._row))
            self._row = None

    def handle_data(self, data):
        if self._cell is not None:
            self._cell.append(data)


def _cents(text: str, per_unit: int):
    t = text.replace(",", "").replace("+", "").strip()
    if not t:
        return None
    return int(round(float(t) * per_unit))


def _bp(text: str):
    t = text.replace("%", "").replace("+", "").replace(",", "").strip()
    return int(round(float(t) * 100)) if t else 0


def parse_pricesheet(html: str):
    """Rows for ZSE and VFEX counters with a price, and each board's date."""
    p = _Rows()
    p.feed(html)
    rows = []
    for link, cells in p.rows:
        exchange = _EXCHANGES.get(link or "")
        if exchange is None or len(cells) < 8:  # full board rows only, not the movers boxes
            continue
        try:
            per_unit = _CENTS_PER_UNIT[exchange]
            close = _cents(cells[2], per_unit)
            if close is None:
                continue
            rows.append({
                "exchange": exchange,
                "symbol": cells[0].split(".")[0].upper(),
                "name": cells[1],
                "close_cents": close,
                "change_cents": _cents(cells[3], per_unit) or 0,
                "change_bp": _bp(cells[4]),
            })
        except ValueError:
            continue  # a cell that isn't a number: skip the row, keep the rest
    dates = {}
    for m in _DATE.finditer(html):
        dates.setdefault(_NAMES[m.group(1)], datetime.strptime(m.group(2), "%d %b %Y").date())
    return rows, dates
