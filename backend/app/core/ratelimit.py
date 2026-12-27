"""Small in-memory sliding-window limits for sign-in and password reset.

Kept in process memory: the API runs as one process (see Dockerfile), and a
restart only forgets recent counts. Keys are lower-cased emails or client IPs.
"""
import threading
import time
from collections import defaultdict, deque

LOGIN_FAILURES = 10          # wrong passwords per email per window
LOGIN_IP_FAILURES = 30       # wrong passwords per IP per window
LOGIN_WINDOW = 15 * 60
RESET_REQUESTS = 3           # codes emailed per email per hour
RESET_WINDOW = 60 * 60

_hits: dict[str, deque] = defaultdict(deque)
_lock = threading.Lock()


def _prune(q: deque, window: float, now: float) -> None:
    while q and now - q[0] > window:
        q.popleft()


def count(key: str, window: float) -> int:
    now = time.monotonic()
    with _lock:
        q = _hits[key]
        _prune(q, window, now)
        return len(q)


def hit(key: str, window: float) -> None:
    now = time.monotonic()
    with _lock:
        q = _hits[key]
        _prune(q, window, now)
        q.append(now)


def clear(key: str) -> None:
    with _lock:
        _hits.pop(key, None)


def reset() -> None:
    with _lock:
        _hits.clear()
