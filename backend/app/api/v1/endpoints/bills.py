"""The bill catalog the phone caches. Public: it holds no personal data."""
from fastapi import APIRouter, Request, Response
from fastapi.responses import JSONResponse

from app.bills import load_catalog

router = APIRouter()


@router.get("")
def get_bills(request: Request):
    catalog = load_catalog()
    etag = f'"{catalog["version"]}"'
    headers = {"ETag": etag, "Cache-Control": "public, max-age=3600"}
    if request.headers.get("if-none-match") == etag:
        return Response(status_code=304, headers=headers)
    return JSONResponse(catalog, headers=headers)
