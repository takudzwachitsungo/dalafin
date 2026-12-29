from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from app.core.config import settings
from app.api.v1.router import api_router
from app import privacy

_public_docs = settings.ENVIRONMENT != "production"

app = FastAPI(
    title="Dalafin API",
    description="Accounts, backup sync, fee rules and share prices for the Dalafin app",
    version="1.0.0",
    docs_url="/api/docs" if _public_docs else None,
    redoc_url="/api/redoc" if _public_docs else None,
    openapi_url="/api/openapi.json" if _public_docs else None,
)

# CORS middleware
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins_list,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Include API routes
app.include_router(api_router, prefix="/api/v1")
app.include_router(privacy.router)


@app.get("/health")
async def health_check():
    return {
        "status": "healthy",
        "environment": settings.ENVIRONMENT,
        "version": "1.0.0"
    }


@app.get("/")
async def root():
    return {
        "message": "Dalafin API",
        "health": "/health"
    }
