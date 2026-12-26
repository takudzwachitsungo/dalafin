import hashlib
import hmac
import secrets
from datetime import datetime, timedelta, timezone
from fastapi import APIRouter, Depends, HTTPException, status, BackgroundTasks
from pydantic import BaseModel, EmailStr, Field
from sqlalchemy import func
from fastapi.security import OAuth2PasswordBearer, OAuth2PasswordRequestForm
from sqlalchemy.orm import Session
from app.core.database import get_db
from app.core.security import verify_password, get_password_hash, create_access_token, create_refresh_token
from app.models.user import User
from app.schemas.auth import UserCreate, UserResponse, Token, UserUpdate
from app.models.account_data import PasswordResetCode
from app.core import mailer
from app.core.config import settings

router = APIRouter()


def _user_from_sub(db: Session, sub):
    """The user a token's `sub` names, or None when it isn't a valid id."""
    import uuid
    try:
        return db.query(User).filter(User.id == uuid.UUID(str(sub))).first()
    except (ValueError, TypeError):
        return None
oauth2_scheme = OAuth2PasswordBearer(tokenUrl="/api/v1/auth/login")


@router.post("/register", response_model=UserResponse, status_code=status.HTTP_201_CREATED)
async def register(user_in: UserCreate, db: Session = Depends(get_db)):
    """Register a new user"""
    # Check if user exists
    existing_user = db.query(User).filter(User.email == user_in.email).first()
    if existing_user:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Email already registered"
        )
    
    # Create user
    user = User(
        email=user_in.email,
        name=user_in.name,
        hashed_password=get_password_hash(user_in.password),
        monthly_income=user_in.monthly_income or 0,
        fixed_expenses=user_in.fixed_expenses or 0,
    )
    db.add(user)
    db.commit()
    db.refresh(user)
    
    return user


@router.post("/login", response_model=Token)
async def login(form_data: OAuth2PasswordRequestForm = Depends(), db: Session = Depends(get_db)):
    """Login and get access token"""
    user = db.query(User).filter(User.email == form_data.username).first()
    
    if not user or not verify_password(form_data.password, user.hashed_password):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Incorrect email or password",
            headers={"WWW-Authenticate": "Bearer"},
        )
    
    access_token = create_access_token(data={"sub": str(user.id)})
    refresh_token = create_refresh_token(data={"sub": str(user.id)})
    
    return {
        "access_token": access_token,
        "refresh_token": refresh_token,
        "token_type": "bearer"
    }


@router.get("/me", response_model=UserResponse)
async def get_current_user(token: str = Depends(oauth2_scheme), db: Session = Depends(get_db)):
    """Get current user info"""
    from app.core.security import decode_token
    
    payload = decode_token(token)
    if not payload or payload.get("type", "access") != "access":
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid token"
        )
    
    user = _user_from_sub(db, payload.get("sub"))
    
    if not user:
        # A token for an account that no longer exists is no longer a session.
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid token"
        )
    
    return user


@router.put("/me", response_model=UserResponse)
async def update_current_user(
    user_update: UserUpdate,
    token: str = Depends(oauth2_scheme),
    db: Session = Depends(get_db)
):
    """Update current user info"""
    from app.core.security import decode_token
    
    payload = decode_token(token)
    if not payload or payload.get("type", "access") != "access":
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid token"
        )
    
    user = _user_from_sub(db, payload.get("sub"))
    
    if not user:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="User not found"
        )
    
    # Update fields if provided
    if user_update.name is not None:
        user.name = user_update.name
    if user_update.monthly_income is not None:
        user.monthly_income = user_update.monthly_income
    if user_update.fixed_expenses is not None:
        user.fixed_expenses = user_update.fixed_expenses
    
    db.commit()
    db.refresh(user)
    
    return user


class RefreshRequest(BaseModel):
    refresh_token: str


class AccessToken(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"


@router.post("/refresh", response_model=AccessToken)
async def refresh(body: RefreshRequest, db: Session = Depends(get_db)):
    """Swap a refresh token for a new access token and a new refresh token (a sliding session)."""
    from app.core.security import decode_token

    payload = decode_token(body.refresh_token)
    if not payload or payload.get("type") != "refresh":
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Session expired. Sign in again.")
    user = _user_from_sub(db, payload.get("sub"))
    if not user:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Session expired. Sign in again.")
    sub = {"sub": str(user.id)}
    return {"access_token": create_access_token(data=sub), "refresh_token": create_refresh_token(data=sub), "token_type": "bearer"}


MAX_RESET_ATTEMPTS = 5
_RESET_SENT = {"detail": "If that email has an account, a reset code is on its way."}
_BAD_CODE = "That code is wrong or has expired. Request a new one."


class ForgotPasswordRequest(BaseModel):
    email: str


class ResetPasswordRequest(BaseModel):
    email: str
    code: str = Field(min_length=6, max_length=6)
    new_password: str = Field(min_length=8)


def _hash_code(code: str) -> str:
    return hmac.new(settings.SECRET_KEY.encode(), code.encode(), hashlib.sha256).hexdigest()


def _find_user(db: Session, email: str):
    return db.query(User).filter(func.lower(User.email) == email.strip().lower()).first()


def _aware(dt: datetime) -> datetime:
    return dt if dt.tzinfo else dt.replace(tzinfo=timezone.utc)


@router.post("/forgot-password", status_code=status.HTTP_202_ACCEPTED)
async def forgot_password(body: ForgotPasswordRequest, background: BackgroundTasks, db: Session = Depends(get_db)):
    """Email a 6-digit reset code. Answers the same whether or not the account exists."""
    user = _find_user(db, body.email)
    if user:
        # One live code per user: a new request replaces any earlier one.
        db.query(PasswordResetCode).filter(
            PasswordResetCode.user_id == user.id, PasswordResetCode.used_at.is_(None)
        ).delete(synchronize_session=False)
        code = f"{secrets.randbelow(1_000_000):06d}"
        db.add(PasswordResetCode(
            user_id=user.id,
            code_hash=_hash_code(code),
            expires_at=datetime.now(timezone.utc) + timedelta(minutes=settings.RESET_CODE_MINUTES),
        ))
        db.commit()
        background.add_task(mailer.send_reset_code, user.email, code)
    return _RESET_SENT


@router.post("/reset-password")
async def reset_password(body: ResetPasswordRequest, db: Session = Depends(get_db)):
    """Set a new password with the emailed code. Each code works once, for a limited time and tries."""
    user = _find_user(db, body.email)
    row = None
    if user:
        row = (db.query(PasswordResetCode)
               .filter(PasswordResetCode.user_id == user.id, PasswordResetCode.used_at.is_(None))
               .order_by(PasswordResetCode.created_at.desc())
               .first())
    if (not row or row.attempts >= MAX_RESET_ATTEMPTS
            or _aware(row.expires_at) < datetime.now(timezone.utc)):
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail=_BAD_CODE)
    if not hmac.compare_digest(row.code_hash, _hash_code(body.code.strip())):
        row.attempts += 1
        db.commit()
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail=_BAD_CODE)
    row.used_at = datetime.now(timezone.utc)
    user.hashed_password = get_password_hash(body.new_password)
    db.commit()
    return {"detail": "Password changed. Sign in with your new password."}


def _require_user(token: str, db: Session) -> User:
    """The signed-in user for an access token, or 401."""
    from app.core.security import decode_token

    payload = decode_token(token)
    user = None
    if payload and payload.get("type", "access") == "access":
        user = _user_from_sub(db, payload.get("sub"))
    if not user:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid token")
    return user


class ChangePasswordRequest(BaseModel):
    current_password: str
    new_password: str = Field(min_length=8)


@router.post("/change-password", status_code=status.HTTP_204_NO_CONTENT)
async def change_password(body: ChangePasswordRequest, token: str = Depends(oauth2_scheme), db: Session = Depends(get_db)):
    user = _require_user(token, db)
    if not verify_password(body.current_password, user.hashed_password):
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Your current password is wrong.")
    user.hashed_password = get_password_hash(body.new_password)
    db.commit()


class DeleteAccountRequest(BaseModel):
    password: str


@router.delete("/me", status_code=status.HTTP_204_NO_CONTENT)
async def delete_account(body: DeleteAccountRequest, token: str = Depends(oauth2_scheme), db: Session = Depends(get_db)):
    """Deletes the account and everything stored for it. Asks for the password again."""
    from app.core.database import Base

    user = _require_user(token, db)
    if not verify_password(body.password, user.hashed_password):
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="That password is wrong.")
    from sqlalchemy import inspect

    existing = set(inspect(db.get_bind()).get_table_names())
    for table in reversed(Base.metadata.sorted_tables):
        if table.name != User.__tablename__ and table.name in existing and "user_id" in table.c:
            db.execute(table.delete().where(table.c.user_id == user.id))
    db.delete(user)
    db.commit()
