"""Keeps a copy of the phone's data on the account (the app's JSON backup, whole).

The phone pushes after changes and pulls when signing in on a phone with no data.
Last write wins; there is no merging between two phones used at the same time.
"""
from datetime import datetime, timezone
from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel
from sqlalchemy.orm import Session

from app.core.database import get_db
from app.models.user import User
from app.models.account_data import UserSnapshot
from app.api.v1.endpoints.auth import get_current_user

router = APIRouter()

MAX_SNAPSHOT_BYTES = 5 * 1024 * 1024


class SnapshotIn(BaseModel):
    data: str


class SnapshotOut(BaseModel):
    data: str
    updated_at: datetime


class SnapshotSaved(BaseModel):
    updated_at: datetime


@router.get("/snapshot", response_model=SnapshotOut)
async def get_snapshot(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    snap = db.query(UserSnapshot).filter(UserSnapshot.user_id == user.id).first()
    if not snap:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Nothing synced yet")
    return {"data": snap.data, "updated_at": snap.updated_at}


@router.put("/snapshot", response_model=SnapshotSaved)
async def put_snapshot(body: SnapshotIn, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    if len(body.data.encode()) > MAX_SNAPSHOT_BYTES:
        raise HTTPException(status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE, detail="Backup is too large to sync")
    now = datetime.now(timezone.utc)
    snap = db.query(UserSnapshot).filter(UserSnapshot.user_id == user.id).first()
    if snap:
        snap.data = body.data
        snap.updated_at = now
    else:
        db.add(UserSnapshot(user_id=user.id, data=body.data, updated_at=now))
    db.commit()
    return {"updated_at": now}
