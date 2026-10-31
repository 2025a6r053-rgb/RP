from datetime import datetime
from typing import List
from bson import ObjectId
from fastapi import APIRouter, HTTPException, status

from backend.database import get_users_collection, format_doc
from backend.schemas import User, UserCreate

router = APIRouter(prefix="/api/users", tags=["Users"])

@router.post("/", response_model=User, status_code=status.HTTP_201_CREATED)
async def create_user(user_in: UserCreate):
    """Register or add a new roommate."""
    users_col = get_users_collection()
    existing = await users_col.find_one({"name": user_in.name})
    if existing:
        return User(**format_doc(existing))

    doc = {
        "name": user_in.name,
        "email": user_in.email,
        "upi_id": user_in.upi_id,
        "avatar": user_in.avatar,
        "created_at": datetime.utcnow()
    }
    res = await users_col.insert_one(doc)
    doc["id"] = str(res.inserted_id)
    return User(**format_doc(doc))

@router.get("/", response_model=List[User])
async def list_users():
    """List all registered roommates."""
    users_col = get_users_collection()
    cursor = users_col.find().sort("name", 1)
    users = []
    async for doc in cursor:
        users.append(User(**format_doc(doc)))
    return users

@router.get("/{user_id}", response_model=User)
async def get_user(user_id: str):
    """Get a user by ID or name."""
    users_col = get_users_collection()
    query = {"_id": ObjectId(user_id)} if ObjectId.is_valid(user_id) else {"_id": user_id}
    doc = await users_col.find_one(query)
    if not doc:
        doc = await users_col.find_one({"name": user_id})
    if not doc:
        raise HTTPException(status_code=404, detail="User not found")
    return User(**format_doc(doc))
