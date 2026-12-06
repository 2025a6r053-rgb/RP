import logging
import os
import sys
from contextlib import asynccontextmanager
from datetime import datetime
from fastapi import FastAPI, status
from fastapi.middleware.cors import CORSMiddleware

# Ensure repo root is on sys.path so `uvicorn main:app` works from inside `backend/` as well as root
_current_dir = os.path.dirname(os.path.abspath(__file__))
_parent_dir = os.path.dirname(_current_dir)
if _parent_dir not in sys.path:
    sys.path.insert(0, _parent_dir)

from backend.config import settings
from backend.database import (
    connect_to_mongo,
    close_mongo_connection,
    db_instance,
    get_database,
    get_groups_collection,
    get_expenses_collection,
    get_settlement_history_collection,
    get_users_collection,
)
from backend.utils.security import hash_password
from backend.routers import expenses, groups, settlements, insights, users, ai_router, recurring, activity, payments

# Configure logging
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(name)s - %(message)s"
)
logger = logging.getLogger("roomiepay.main")

@asynccontextmanager
async def lifespan(app: FastAPI):
    # Connect to MongoDB Atlas
    await connect_to_mongo()
    yield
    # Disconnect from MongoDB Atlas
    await close_mongo_connection()

app = FastAPI(
    title="RoomiePay Backend API",
    description="FastAPI + MongoDB Atlas backend for RoomiePay: Roommate Expense & Debt Settlement Platform",
    version="1.0.0",
    lifespan=lifespan
)

# CORS Middleware configured via .env (supporting http://localhost:* and *.vercel.app)
_cors_origins = settings.CORS_ORIGINS if "*" not in settings.CORS_ORIGINS else []
app.add_middleware(
    CORSMiddleware,
    allow_origins=_cors_origins,
    allow_origin_regex=settings.CORS_ORIGIN_REGEX,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Include API Routers
app.include_router(expenses.router)
app.include_router(groups.router)
app.include_router(groups.rooms_api_router)
app.include_router(groups.rooms_router)
app.include_router(settlements.router)
app.include_router(insights.router)
app.include_router(users.router)
app.include_router(users.auth_router)
app.include_router(ai_router.router)
app.include_router(ai_router.alt_router)
app.include_router(recurring.router)
app.include_router(activity.router)
app.include_router(payments.router)
app.include_router(payments.alt_router)

@app.get("/", tags=["Health"])
async def root():
    return {
        "app": "RoomiePay Backend API",
        "version": "1.0.0",
        "status": "Online",
        "documentation": "/docs",
        "openapi": "/openapi.json"
    }

@app.get("/api/health", tags=["Health"])
async def health_check():
    """Verify backend and MongoDB Atlas connectivity."""
    db = get_database()
    db_connected = False
    message = "Running with resilient in-memory database fallback"

    if db is not None and not db_instance.is_fallback and hasattr(db, "client"):
        try:
            await db.client.admin.command('ping')
            db_connected = True
            message = f"Connected to MongoDB Atlas ({settings.DATABASE_NAME})"
        except Exception as e:
            message = f"MongoDB connection error: {str(e)}"
    elif db_instance.is_fallback:
        message = "Using resilient local in-memory database fallback (MongoDB Atlas offline)"

    return {
        "status": "healthy" if db_connected else "degraded",
        "mongodb_connected": db_connected,
        "fallback_mode": db_instance.is_fallback,
        "database_name": settings.DATABASE_NAME,
        "detail": message,
        "timestamp": datetime.utcnow().isoformat()
    }

@app.post("/api/seed", tags=["Development Seed"], status_code=status.HTTP_201_CREATED)
async def seed_demo_data():
    """
    Seed initial flatmates data matching the RoomiePay Flutter frontend
    (Manya, Nuha, Harnoor, Harshita) for immediate testing.
    """
    groups_col = get_groups_collection()
    users_col = get_users_collection()
    expenses_col = get_expenses_collection()
    settle_col = get_settlement_history_collection()

    # Seed Users
    default_pw_hash = hash_password("Roomie@2026")
    roommates = [
        {"name": "You (Manya)", "upi_id": "manya.sharma@oksbi", "email": "manya.sharma@hostel.edu", "hashed_password": default_pw_hash},
        {"name": "Nuha", "upi_id": "nuha.khan@okaxis", "email": "nuha@example.com", "hashed_password": default_pw_hash},
        {"name": "Harnoor", "upi_id": "harnoor.kaur@okhdfcbank", "email": "harnoor@example.com", "hashed_password": default_pw_hash},
        {"name": "Harshita", "upi_id": "harshita.v@okicici", "email": "harshita@example.com", "hashed_password": default_pw_hash},
    ]
    for r in roommates:
        await users_col.update_one(
            {"name": r["name"]},
            {"$set": {**r, "created_at": datetime.utcnow()}},
            upsert=True
        )

    # Seed Group: Room 304 Flatmates
    member_names = ["You (Manya)", "Nuha", "Harnoor", "Harshita"]
    group_doc = {
        "name": "Room 304 Flatmates",
        "room_code": "RM304X",
        "category": "Hostel/Flat",
        "members": member_names,
        "total_expense": 4200.0,
        "balances": {
            "You (Manya)": 1170.0,    # to receive back
            "Nuha": -850.0,           # owes Manya
            "Harshita": -800.0,       # owes Manya
            "Harnoor": 480.0          # owed by Manya
        },
        "created_at": datetime.utcnow()
    }

    # Upsert group
    existing_group = await groups_col.find_one({"name": "Room 304 Flatmates"})
    if existing_group:
        group_id = str(existing_group["_id"])
    else:
        res = await groups_col.insert_one(group_doc)
        group_id = str(res.inserted_id)

    # Seed Sample Expenses
    sample_expenses = [
        {
            "group_id": group_id,
            "title": "Airtel Wi-Fi Bill (3 Months)",
            "amount": 2400.0,
            "category": "Airtel Wi-Fi",
            "paid_by": "You (Manya)",
            "participants": member_names,
            "split_type": "equal",
            "split_shares": {m: 600.0 for m in member_names},
            "payment_app": "Google Pay",
            "notes": "Fiber 200Mbps unlimited connection",
            "date": datetime.utcnow(),
            "created_at": datetime.utcnow()
        },
        {
            "group_id": group_id,
            "title": "Swiggy Late Night Pizza & Biryani",
            "amount": 1200.0,
            "category": "Swiggy",
            "paid_by": "Harnoor",
            "participants": ["You (Manya)", "Nuha", "Harnoor", "Harshita"],
            "split_type": "equal",
            "split_shares": {m: 300.0 for m in member_names},
            "payment_app": "Google Pay",
            "notes": "Hostel celebration meal",
            "date": datetime.utcnow(),
            "created_at": datetime.utcnow()
        },
        {
            "group_id": group_id,
            "title": "Blinkit Grocery & Kitchen Essentials",
            "amount": 600.0,
            "category": "Blinkit",
            "paid_by": "You (Manya)",
            "participants": ["You (Manya)", "Harshita", "Nuha"],
            "split_type": "equal",
            "split_shares": {"You (Manya)": 200.0, "Harshita": 200.0, "Nuha": 200.0},
            "payment_app": "PhonePe",
            "notes": "Milk, bread, Maggi and eggs",
            "date": datetime.utcnow(),
            "created_at": datetime.utcnow()
        }
    ]

    for exp in sample_expenses:
        await expenses_col.update_one(
            {"group_id": group_id, "title": exp["title"]},
            {"$set": exp},
            upsert=True
        )

    # Seed past settlement
    await settle_col.update_one(
        {"group_id": group_id, "notes": "Water can refilling & milk"},
        {
            "$set": {
                "group_id": group_id,
                "from_user": "Harnoor",
                "to_user": "You (Manya)",
                "to_upi": "manya.sharma@oksbi",
                "amount": 350.0,
                "payment_method": "UPI (Google Pay)",
                "notes": "Water can refilling & milk",
                "created_at": datetime.utcnow()
            }
        },
        upsert=True
    )

    return {
        "message": "Demo data successfully seeded!",
        "group_id": group_id,
        "group_name": "Room 304 Flatmates",
        "members": member_names
    }

if __name__ == "__main__":
    import uvicorn
    uvicorn.run("backend.main:app", host=settings.HOST, port=settings.PORT, reload=True)
