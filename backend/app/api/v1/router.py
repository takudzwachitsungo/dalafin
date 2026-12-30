from fastapi import APIRouter
from app.api.v1.endpoints import auth, bills, health, sync, tariffs, prices

# Only what the Dalafin app uses. The older web-era endpoints (transactions, goals,
# uploads, reports, ...) stay in the codebase but are not served.
api_router = APIRouter()

api_router.include_router(health.router, tags=["health"])
api_router.include_router(auth.router, prefix="/auth", tags=["auth"])
api_router.include_router(sync.router, prefix="/sync", tags=["sync"])
api_router.include_router(tariffs.router, prefix="/tariffs", tags=["tariffs"])
api_router.include_router(bills.router, prefix="/bills", tags=["bills"])
api_router.include_router(prices.router, prefix="/prices", tags=["prices"])
