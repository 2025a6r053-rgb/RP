import logging
from datetime import datetime
from typing import List, Dict, Any
from bson import ObjectId
from fastapi import APIRouter, Depends, HTTPException, status

from backend.database import get_users_collection, format_doc
from backend.schemas import User, UserCreate, UserLogin, AuthResponse
from backend.utils.security import (
    generate_token,
    get_current_user,
    hash_password,
    verify_password,
)

logger = logging.getLogger("roomiepay.users")

router = APIRouter(prefix="/api/users", tags=["Users & Authentication"])
auth_router = APIRouter(prefix="/api/auth", tags=["Authentication"])


async def _register_logic(user_in: UserCreate) -> AuthResponse:
    users_col = get_users_collection()

    if user_in.email:
        existing_email = await users_col.find_one({"email": user_in.email.strip().lower()})
        if existing_email:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="An account with this email already exists. Please log in instead."
            )

    existing_name = await users_col.find_one({"name": user_in.name.strip()})
    if existing_name:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="A user with this name already exists. Please log in instead."
        )

    raw_pw = user_in.password or "Roomie@2026"
    doc = {
        "name": user_in.name.strip(),
        "email": user_in.email.strip().lower() if user_in.email else None,
        "upi_id": user_in.upi_id or f"{user_in.name.strip().lower().replace(' ', '')}@upi",
        "avatar": user_in.avatar or user_in.name.strip()[0].upper(),
        "hashed_password": hash_password(raw_pw),
        "created_at": datetime.utcnow()
    }
    res = await users_col.insert_one(doc)
    doc["id"] = str(res.inserted_id)
    user_obj = User(**format_doc(doc))
    token = generate_token(user_obj.name, user_obj.email, user_id=user_obj.id)
    return AuthResponse(access_token=token, token_type="bearer", user=user_obj)


async def _login_logic(login_in: UserLogin) -> AuthResponse:
    users_col = get_users_collection()
    ident = login_in.email_or_name.strip()
    query = {
        "$or": [
            {"name": ident},
            {"email": ident.lower()}
        ]
    }
    doc = await users_col.find_one(query)

    if not doc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid email/username or password."
        )

    stored_hash = doc.get("hashed_password") or doc.get("password")
    if stored_hash and login_in.password:
        # Check hashed password (or plaintext fallback for legacy seeded docs)
        is_valid = verify_password(login_in.password, stored_hash)
        if not is_valid:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid email/username or password."
            )
    elif stored_hash and not login_in.password:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Password is required for this account."
        )

    user_obj = User(**format_doc(doc))
    token = generate_token(user_obj.name, user_obj.email, user_id=user_obj.id)
    return AuthResponse(access_token=token, token_type="bearer", user=user_obj)


@router.post("/register", response_model=AuthResponse, status_code=status.HTTP_201_CREATED)
async def register_user(user_in: UserCreate):
    """Register a new roommate with hashed password and issue a JWT token."""
    return await _register_logic(user_in)


@router.post("/login", response_model=AuthResponse)
async def login_user(login_in: UserLogin):
    """Authenticate roommate and return signed JWT access token."""
    return await _login_logic(login_in)


@auth_router.post("/signup", response_model=AuthResponse, status_code=status.HTTP_201_CREATED)
async def auth_signup(user_in: UserCreate):
    """JWT Signup endpoint."""
    return await _register_logic(user_in)


@auth_router.post("/login", response_model=AuthResponse)
async def auth_login(login_in: UserLogin):
    """JWT Login endpoint."""
    return await _login_logic(login_in)


@router.get("/me", response_model=User)
async def get_current_user_profile(current_user: Dict[str, Any] = Depends(get_current_user)):
    """Fetch profile of currently authenticated user."""
    users_col = get_users_collection()
    doc = await users_col.find_one({"name": current_user["name"]})
    if not doc:
        raise HTTPException(status_code=404, detail="User profile not found")
    return User(**format_doc(doc))


@auth_router.get("/me", response_model=User)
async def auth_me(current_user: Dict[str, Any] = Depends(get_current_user)):
    """Fetch currently authenticated user."""
    return await get_current_user_profile(current_user)


@router.post("/", response_model=User, status_code=status.HTTP_201_CREATED)
async def create_user(
    user_in: UserCreate,
    _: Dict[str, Any] = Depends(get_current_user)
):
    """Add a new roommate profile (authenticated)."""
    users_col = get_users_collection()
    existing = await users_col.find_one({"name": user_in.name})
    if existing:
        return User(**format_doc(existing))

    doc = {
        "name": user_in.name,
        "email": user_in.email,
        "upi_id": user_in.upi_id,
        "avatar": user_in.avatar or user_in.name[0].upper(),
        "hashed_password": hash_password(user_in.password or "Roomie@2026"),
        "created_at": datetime.utcnow()
    }
    res = await users_col.insert_one(doc)
    doc["id"] = str(res.inserted_id)
    return User(**format_doc(doc))


@router.get("/", response_model=List[User])
async def list_users(_: Dict[str, Any] = Depends(get_current_user)):
    """List all registered roommates."""
    users_col = get_users_collection()
    cursor = users_col.find().sort("name", 1)
    users = []
    async for doc in cursor:
        users.append(User(**format_doc(doc)))
    return users


@router.get("/{user_id}", response_model=User)
async def get_user(user_id: str, _: Dict[str, Any] = Depends(get_current_user)):
    """Get a user by ID or name."""
    users_col = get_users_collection()
    query = {"_id": ObjectId(user_id)} if ObjectId.is_valid(user_id) else {"_id": user_id}
    doc = await users_col.find_one(query)
    if not doc:
        doc = await users_col.find_one({"name": user_id})
    if not doc:
        raise HTTPException(status_code=404, detail="User not found")
    return User(**format_doc(doc))
