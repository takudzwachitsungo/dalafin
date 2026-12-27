import hashlib
import hmac
import secrets
from datetime import datetime, timedelta, timezone
from fastapi import APIRouter, Depends, HTTPException, Request, status, BackgroundTasks
from pydantic import BaseModel, EmailStr, Field
from sqlalchemy import func
from fastapi.security import OAuth2PasswordBearer, OAuth2PasswordRequestForm
from sqlalchemy.orm import Session
from app.core.database import get_db
from app.core.security import verify_password, get_password_hash, create_access_token, create_refresh_token
from app.models.user import User
from app.schemas.auth import UserCreate, UserResponse, Token, UserUpdate
from app.models.account_data import PasswordResetCode
from app.core import mailer, ratelimit
from app.core.config import settings

router = APIRouter()


def _user_from_sub(db: Session, sub, version=0):
    """The user a token names, or None when the id is invalid or the token is
    from before the last password change (its version is older)."""
    import uuid
    try:
        user = db.query(User).filter(User.id == uuid.UUID(str(sub))).first()
    except (ValueError, TypeError):
        return None
    if user is None or (version or 0) != (user.token_version or 0):
        return None
    return user


def _claims(user: User) -> dict:
    return {"sub": str(user.id), "tv": user.token_version or 0}


def _norm(email: str) -> str:
    return email.strip().lower()
oauth2_scheme = OAuth2PasswordBearer(tokenUrl="/api/v1/auth/login")


@router.post("/register", response_model=UserResponse, status_code=status.HTTP_201_CREATED)
def register(user_in: UserCreate, db: Session = Depends(get_db)):
    """Register a new user"""
    email = _norm(user_in.email)
    existing_user = _find_user(db, email)
    if existing_user:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Email already registered"
        )
    
    # Create user
    user = User(
        email=email,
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
def login(request: Request, form_data: OAuth2PasswordRequestForm = Depends(), db: Session = Depends(get_db)):
    """Login and get access token"""
    email = _norm(form_data.username)
    ip = request.client.host if request.client else "?"
    if (ratelimit.count(f"login:{email}", ratelimit.LOGIN_WINDOW) >= ratelimit.LOGIN_FAILURES
            or ratelimit.count(f"login-ip:{ip}", ratelimit.LOGIN_WINDOW) >= ratelimit.LOGIN_IP_FAILURES):
        raise HTTPException(status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                            detail="Too many wrong tries. Wait 15 minutes, or reset your password.")
    user = _find_user(db, email)

    if not user or not verify_password(form_data.password, user.hashed_password):
        ratelimit.hit(f"login:{email}", ratelimit.LOGIN_WINDOW)
        ratelimit.hit(f"login-ip:{ip}", ratelimit.LOGIN_WINDOW)
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Incorrect email or password",
            headers={"WWW-Authenticate": "Bearer"},
        )
    
    ratelimit.clear(f"login:{email}")
    access_token = create_access_token(data=_claims(user))
    refresh_token = create_refresh_token(data=_claims(user))
    
    return {
        "access_token": access_token,
        "refresh_token": refresh_token,
        "token_type": "bearer"
    }


@router.get("/me", response_model=UserResponse)
def get_current_user(token: str = Depends(oauth2_scheme), db: Session = Depends(get_db)):
    """Get current user info"""
    from app.core.security import decode_token
    
    payload = decode_token(token)
    if not payload or payload.get("type", "access") != "access":
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid token"
        )
    
    user = _user_from_sub(db, payload.get("sub"), payload.get("tv", 0))
    
    if not user:
        # A token for an account that no longer exists is no longer a session.
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid token"
        )
    
    return user


@router.put("/me", response_model=UserResponse)
def update_current_user(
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
    
    user = _user_from_sub(db, payload.get("sub"), payload.get("tv", 0))
    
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
def refresh(body: RefreshRequest, db: Session = Depends(get_db)):
    """Swap a refresh token for a new access token and a new refresh token (a sliding session)."""
    from app.core.security import decode_token

    payload = decode_token(body.refresh_token)
    if not payload or payload.get("type") != "refresh":
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Session expired. Sign in again.")
    user = _user_from_sub(db, payload.get("sub"), payload.get("tv", 0))
    if not user:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Session expired. Sign in again.")
    sub = _claims(user)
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
def forgot_password(body: ForgotPasswordRequest, background: BackgroundTasks, db: Session = Depends(get_db)):
    """Email a 6-digit reset code. Answers the same whether or not the account exists."""
    user = _find_user(db, body.email)
    key = f"reset:{_norm(body.email)}"
    if user and ratelimit.count(key, ratelimit.RESET_WINDOW) < ratelimit.RESET_REQUESTS:
        ratelimit.hit(key, ratelimit.RESET_WINDOW)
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
def reset_password(body: ResetPasswordRequest, db: Session = Depends(get_db)):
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
    user.token_version = (user.token_version or 0) + 1  # signs out every other session
    db.commit()
    ratelimit.clear(f"login:{_norm(body.email)}")
    return {"detail": "Password changed. Sign in with your new password."}


def _require_user(token: str, db: Session) -> User:
    """The signed-in user for an access token, or 401."""
    from app.core.security import decode_token

    payload = decode_token(token)
    user = None
    if payload and payload.get("type", "access") == "access":
        user = _user_from_sub(db, payload.get("sub"), payload.get("tv", 0))
    if not user:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid token")
    return user


class ChangePasswordRequest(BaseModel):
    current_password: str
    new_password: str = Field(min_length=8)


@router.post("/change-password", response_model=AccessToken)
def change_password(body: ChangePasswordRequest, token: str = Depends(oauth2_scheme), db: Session = Depends(get_db)):
    user = _require_user(token, db)
    if not verify_password(body.current_password, user.hashed_password):
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Your current password is wrong.")
    user.hashed_password = get_password_hash(body.new_password)
    user.token_version = (user.token_version or 0) + 1  # other phones must sign in again
    db.commit()
    sub = _claims(user)
    return {"access_token": create_access_token(data=sub), "refresh_token": create_refresh_token(data=sub), "token_type": "bearer"}


class DeleteAccountRequest(BaseModel):
    password: str


@router.delete("/me", status_code=status.HTTP_204_NO_CONTENT)
def delete_account(body: DeleteAccountRequest, token: str = Depends(oauth2_scheme), db: Session = Depends(get_db)):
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
