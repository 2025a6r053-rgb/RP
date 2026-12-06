import base64
import hashlib
import hmac
import json
import logging
import os
from datetime import datetime, timedelta, timezone
from typing import Optional, Dict, Any
from bson import ObjectId
from fastapi import Depends, Header, HTTPException, status
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials

from backend.config import settings
from backend.database import get_groups_collection, get_users_collection

logger = logging.getLogger("roomiepay.security")

# Optional passlib/bcrypt & python-jose imports with resilient stdlib fallbacks
try:
    from passlib.context import CryptContext
    _pwd_context = CryptContext(schemes=["bcrypt"], deprecated="auto")
    _PASSLIB_AVAILABLE = True
except Exception:
    _pwd_context = None
    _PASSLIB_AVAILABLE = False
    logger.warning("passlib/bcrypt not installed; using PBKDF2-SHA256 fallback for password hashing.")

try:
    from jose import jwt as jose_jwt, JWTError
    _JOSE_AVAILABLE = True
except Exception:
    jose_jwt = None
    JWTError = Exception
    _JOSE_AVAILABLE = False
    logger.warning("python-jose not installed; using HMAC-SHA256 JWT fallback.")

_bearer_scheme = HTTPBearer(auto_error=False)


def hash_password(password: str) -> str:
    """Hashes a plaintext password using passlib bcrypt (or PBKDF2-SHA256 fallback)."""
    if _PASSLIB_AVAILABLE and _pwd_context is not None:
        return _pwd_context.hash(password)
    salt = os.urandom(16).hex()
    dk = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt.encode("utf-8"), 100_000).hex()
    return f"pbkdf2_sha256${salt}${dk}"


def verify_password(plain_password: str, hashed_password: Optional[str]) -> bool:
    """Verifies a plaintext password against a stored hash."""
    if not hashed_password:
        return False
    if hashed_password.startswith("pbkdf2_sha256$"):
        try:
            _, salt, expected_dk = hashed_password.split("$", 2)
            dk = hashlib.pbkdf2_hmac(
                "sha256", plain_password.encode("utf-8"), salt.encode("utf-8"), 100_000
            ).hex()
            return hmac.compare_digest(dk, expected_dk)
        except Exception:
            return False
    if _PASSLIB_AVAILABLE and _pwd_context is not None:
        try:
            return _pwd_context.verify(plain_password, hashed_password)
        except Exception:
            return False
    return hmac.compare_digest(plain_password, hashed_password)


def _b64url_encode(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).decode("utf-8").rstrip("=")


def _b64url_decode(data: str) -> bytes:
    padding = "=" * ((4 - len(data) % 4) % 4)
    return base64.urlsafe_b64decode(data + padding)


def generate_token(
    user_name: str,
    email: Optional[str] = None,
    user_id: Optional[str] = None,
    expires_minutes: Optional[int] = None,
) -> str:
    """Generates a signed JWT access token."""
    expire_mins = expires_minutes or settings.ACCESS_TOKEN_EXPIRE_MINUTES
    exp_dt = datetime.now(timezone.utc) + timedelta(minutes=expire_mins)
    payload: Dict[str, Any] = {
        "sub": user_name,
        "email": email or "",
        "uid": user_id or "",
        "exp": int(exp_dt.timestamp()),
        "iat": int(datetime.now(timezone.utc).timestamp()),
    }

    if _JOSE_AVAILABLE and jose_jwt is not None:
        return jose_jwt.encode(payload, settings.JWT_SECRET, algorithm=settings.JWT_ALGORITHM)

    header = {"alg": "HS256", "typ": "JWT"}
    signing_input = f"{_b64url_encode(json.dumps(header, separators=(',', ':')).encode())}.{_b64url_encode(json.dumps(payload, separators=(',', ':')).encode())}"
    signature = hmac.new(
        settings.JWT_SECRET.encode("utf-8"),
        signing_input.encode("utf-8"),
        hashlib.sha256,
    ).digest()
    return f"{signing_input}.{_b64url_encode(signature)}"


def verify_token(token: str) -> Optional[Dict[str, Any]]:
    """Verifies a JWT (HS256) or legacy signed token and returns its payload."""
    if not token:
        return None

    if _JOSE_AVAILABLE and jose_jwt is not None:
        try:
            return jose_jwt.decode(token, settings.JWT_SECRET, algorithms=[settings.JWT_ALGORITHM])
        except Exception:
            pass

    try:
        parts = token.split(".")
        if len(parts) == 3:
            header_b64, payload_b64, sig_b64 = parts
            signing_input = f"{header_b64}.{payload_b64}"
            expected_sig = _b64url_encode(
                hmac.new(
                    settings.JWT_SECRET.encode("utf-8"),
                    signing_input.encode("utf-8"),
                    hashlib.sha256,
                ).digest()
            )
            if not hmac.compare_digest(sig_b64, expected_sig):
                return None
            payload = json.loads(_b64url_decode(payload_b64).decode("utf-8"))
        elif len(parts) == 2:
            # Support legacy 2-part token format
            payload_b64, signature = parts
            expected_sig = hmac.new(
                settings.JWT_SECRET.encode(), payload_b64.encode(), hashlib.sha256
            ).hexdigest()
            if not hmac.compare_digest(signature, expected_sig):
                return None
            payload = json.loads(_b64url_decode(payload_b64).decode("utf-8"))
        else:
            return None

        if payload.get("exp") and float(payload["exp"]) < datetime.now(timezone.utc).timestamp():
            return None
        return payload
    except Exception:
        return None


async def get_current_user(
    credentials: Optional[HTTPAuthorizationCredentials] = Depends(_bearer_scheme),
    authorization: Optional[str] = Header(None, alias="Authorization"),
) -> Dict[str, Any]:
    """
    Dependency-injected JWT authentication guard.
    Validates Bearer token and loads user profile from database.
    Raises 401 Unauthorized when missing or invalid.
    """
    raw_token: Optional[str] = None
    if credentials and credentials.credentials:
        raw_token = credentials.credentials
    elif authorization and authorization.startswith("Bearer "):
        raw_token = authorization.split(" ", 1)[1].strip()

    if not raw_token:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Not authenticated. Please provide a valid Bearer JWT token.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    payload = verify_token(raw_token)
    if not payload or not payload.get("sub"):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired authentication token.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    user_name = str(payload["sub"])
    users_col = get_users_collection()
    user_doc = await users_col.find_one({"name": user_name})
    if not user_doc and payload.get("email"):
        user_doc = await users_col.find_one({"email": payload["email"]})

    if user_doc:
        return {
            "id": str(user_doc.get("_id", payload.get("uid", ""))),
            "name": user_doc.get("name", user_name),
            "email": user_doc.get("email", payload.get("email")),
            "upi_id": user_doc.get("upi_id"),
        }

    return {
        "id": str(payload.get("uid", "")),
        "name": user_name,
        "email": payload.get("email", ""),
        "upi_id": None,
    }


async def get_current_user_name(
    current_user: Dict[str, Any] = Depends(get_current_user),
) -> str:
    """Returns authenticated user's display name."""
    return current_user["name"]


async def verify_room_membership(group_id: str, user_name: str) -> Dict[str, Any]:
    """
    Row-Level Security (RLS) enforcement:
    Validates that the specified user is a verified member of the room/group.
    Raises 403 Forbidden if not authorized.
    """
    groups_col = get_groups_collection()
    query = (
        {"_id": ObjectId(group_id)}
        if ObjectId.is_valid(group_id)
        else {"$or": [{"_id": group_id}, {"id": group_id}, {"name": group_id}, {"room_code": group_id}]}
    )
    group = await groups_col.find_one(query)
    if not group:
        group = await groups_col.find_one({"name": group_id})

    if not group:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Room or group '{group_id}' not found."
        )

    members = group.get("members", [])
    is_member = any(
        m.lower() == user_name.lower()
        or (user_name.lower() in m.lower() and len(user_name) >= 3)
        or (m.lower() in user_name.lower() and len(m) >= 3)
        for m in members
    )

    if not is_member:
        logger.warning(f"RLS Violation: User '{user_name}' attempted to access group '{group.get('name')}' without membership.")
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=f"Access Denied: User '{user_name}' is not a verified member of room '{group.get('name')}'."
        )

    return group
