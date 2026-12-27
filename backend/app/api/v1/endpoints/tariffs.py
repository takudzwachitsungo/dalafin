"""The fee rule table the phone caches. Public: it holds no personal data."""
from fastapi import APIRouter, Request, Response
from fastapi.responses import JSONResponse

from app.fees.engine import load_rules

router = APIRouter()


@router.get("")
async def get_tariffs(request: Request):
    rules = load_rules()
    etag = f'"{rules["version"]}"'
    headers = {"ETag": etag, "Cache-Control": "public, max-age=3600"}
    if request.headers.get("if-none-match") == etag:
        return Response(status_code=304, headers=headers)
    return JSONResponse(rules, headers=headers)
