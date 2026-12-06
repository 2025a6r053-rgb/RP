import copy
import logging
from datetime import datetime
from typing import Any, Dict, List, Optional
from bson import ObjectId
from motor.motor_asyncio import AsyncIOMotorClient, AsyncIOMotorDatabase
from backend.config import settings

logger = logging.getLogger("roomiepay.database")


class InsertOneResult:
    def __init__(self, inserted_id: Any):
        self.inserted_id = inserted_id


class UpdateResult:
    def __init__(self, modified_count: int, matched_count: int = 1):
        self.modified_count = modified_count
        self.matched_count = matched_count


class DeleteResult:
    def __init__(self, deleted_count: int):
        self.deleted_count = deleted_count


class MemoryAsyncCursor:
    def __init__(self, docs: List[Dict[str, Any]]):
        self._docs = list(docs)
        self._index = 0

    def sort(self, key_or_list: Any, direction: int = 1):
        if isinstance(key_or_list, str):
            key = key_or_list
            reverse = direction == -1
        elif isinstance(key_or_list, list) and key_or_list:
            key = key_or_list[0][0]
            reverse = key_or_list[0][1] == -1
        else:
            return self

        def sort_key(doc):
            val = doc.get(key)
            if val is None:
                return ""
            if isinstance(val, datetime):
                return val.isoformat()
            return str(val)

        self._docs.sort(key=sort_key, reverse=reverse)
        return self

    def limit(self, count: int):
        if count is not None and count >= 0:
            self._docs = self._docs[:count]
        return self

    def __aiter__(self):
        self._index = 0
        return self

    async def __anext__(self):
        if self._index < len(self._docs):
            doc = self._docs[self._index]
            self._index += 1
            return copy.deepcopy(doc)
        raise StopAsyncIteration

    async def to_list(self, length: Optional[int] = None) -> List[Dict[str, Any]]:
        if length is None:
            return [copy.deepcopy(d) for d in self._docs]
        return [copy.deepcopy(d) for d in self._docs[:length]]


class MemoryAsyncCollection:
    """Lightweight in-memory async collection mimicking motor for resilient dev/test execution."""

    def __init__(self, name: str):
        self.name = name
        self.docs: List[Dict[str, Any]] = []

    def _matches(self, doc: Dict[str, Any], query: Dict[str, Any]) -> bool:
        if not query:
            return True
        for k, v in query.items():
            if k == "$or" and isinstance(v, list):
                if not any(self._matches(doc, sub_q) for sub_q in v):
                    return False
            elif k == "_id":
                doc_id = doc.get("_id")
                if str(doc_id) != str(v) and doc_id != v:
                    return False
            else:
                doc_val = doc.get(k)
                if isinstance(v, dict):
                    # Simple operator matching e.g. {"$in": [...]}
                    if "$in" in v:
                        if doc_val not in v["$in"]:
                            return False
                    elif "$gt" in v:
                        if doc_val is None or doc_val <= v["$gt"]:
                            return False
                elif doc_val != v:
                    return False
        return True

    async def find_one(self, query: Optional[Dict[str, Any]] = None) -> Optional[Dict[str, Any]]:
        query = query or {}
        for d in self.docs:
            if self._matches(d, query):
                return copy.deepcopy(d)
        return None

    def find(self, query: Optional[Dict[str, Any]] = None) -> MemoryAsyncCursor:
        query = query or {}
        matched = [d for d in self.docs if self._matches(d, query)]
        return MemoryAsyncCursor(matched)

    async def insert_one(self, document: Dict[str, Any]) -> InsertOneResult:
        doc = copy.deepcopy(document)
        if "_id" not in doc:
            doc["_id"] = ObjectId()
        self.docs.append(doc)
        return InsertOneResult(doc["_id"])

    async def update_one(
        self, filter_query: Dict[str, Any], update_doc: Dict[str, Any], upsert: bool = False
    ) -> UpdateResult:
        for idx, d in enumerate(self.docs):
            if self._matches(d, filter_query):
                if "$set" in update_doc:
                    d.update(copy.deepcopy(update_doc["$set"]))
                else:
                    d.update(copy.deepcopy(update_doc))
                return UpdateResult(modified_count=1, matched_count=1)

        if upsert:
            new_doc = copy.deepcopy(filter_query)
            if "$set" in update_doc:
                new_doc.update(copy.deepcopy(update_doc["$set"]))
            else:
                new_doc.update(copy.deepcopy(update_doc))
            if "_id" not in new_doc:
                new_doc["_id"] = ObjectId()
            self.docs.append(new_doc)
            return UpdateResult(modified_count=1, matched_count=0)

        return UpdateResult(modified_count=0, matched_count=0)

    async def delete_one(self, filter_query: Dict[str, Any]) -> DeleteResult:
        for idx, d in enumerate(self.docs):
            if self._matches(d, filter_query):
                self.docs.pop(idx)
                return DeleteResult(deleted_count=1)
        return DeleteResult(deleted_count=0)

    async def count_documents(self, filter_query: Optional[Dict[str, Any]] = None) -> int:
        filter_query = filter_query or {}
        return len([d for d in self.docs if self._matches(d, filter_query)])


class MemoryAsyncDatabase:
    def __init__(self, name: str):
        self.name = name
        self.collections: Dict[str, MemoryAsyncCollection] = {}

    def __getitem__(self, item: str) -> MemoryAsyncCollection:
        if item not in self.collections:
            self.collections[item] = MemoryAsyncCollection(item)
        return self.collections[item]


class Database:
    client: Optional[AsyncIOMotorClient] = None
    db: Any = None
    is_fallback: bool = False


db_instance = Database()
memory_fallback_db = MemoryAsyncDatabase("roomiepay_db")


def seed_memory_defaults():
    """Seeds the in-memory fallback store with default Flatmates data."""
    import hashlib
    import os

    def _default_hash(pw: str) -> str:
        salt = os.urandom(16).hex()
        dk = hashlib.pbkdf2_hmac("sha256", pw.encode("utf-8"), salt.encode("utf-8"), 100_000).hex()
        return f"pbkdf2_sha256${salt}${dk}"

    users_col = memory_fallback_db["users"]
    if len(users_col.docs) == 0:
        default_pw_hash = _default_hash("Roomie@2026")
        roommates = [
            {"name": "You (Manya)", "upi_id": "manya.sharma@oksbi", "email": "manya.sharma@hostel.edu", "avatar": "M"},
            {"name": "Nuha", "upi_id": "nuha.khan@okaxis", "email": "nuha@example.com", "avatar": "N"},
            {"name": "Harnoor", "upi_id": "harnoor.kaur@okhdfcbank", "email": "harnoor@example.com", "avatar": "H"},
            {"name": "Harshita", "upi_id": "harshita.v@okicici", "email": "harshita@example.com", "avatar": "H"},
        ]
        for r in roommates:
            users_col.docs.append({
                "_id": ObjectId(),
                **r,
                "hashed_password": default_pw_hash,
                "created_at": datetime.utcnow()
            })

    groups_col = memory_fallback_db["groups"]
    if len(groups_col.docs) == 0:
        group_id = ObjectId()
        groups_col.docs.append({
            "_id": group_id,
            "name": "Room 304 Flatmates",
            "room_code": "RM304X",
            "category": "Hostel/Flat",
            "members": ["You (Manya)", "Nuha", "Harnoor", "Harshita"],
            "total_expense": 4200.0,
            "balances": {
                "You (Manya)": 1170.0,
                "Nuha": -850.0,
                "Harshita": -800.0,
                "Harnoor": 480.0
            },
            "created_at": datetime.utcnow()
        })

        expenses_col = memory_fallback_db["expenses"]
        expenses_col.docs.extend([
            {
                "_id": ObjectId(),
                "group_id": str(group_id),
                "title": "Airtel Wi-Fi Bill (3 Months)",
                "amount": 2400.0,
                "category": "Airtel Wi-Fi",
                "paid_by": "You (Manya)",
                "participants": ["You (Manya)", "Nuha", "Harnoor", "Harshita"],
                "split_type": "equal",
                "split_shares": {"You (Manya)": 600.0, "Nuha": 600.0, "Harnoor": 600.0, "Harshita": 600.0},
                "payment_app": "Google Pay",
                "notes": "Fiber 200Mbps unlimited",
                "date": datetime.utcnow(),
                "created_at": datetime.utcnow()
            },
            {
                "_id": ObjectId(),
                "group_id": str(group_id),
                "title": "Swiggy Late Night Pizza & Biryani",
                "amount": 1200.0,
                "category": "Swiggy",
                "paid_by": "Harnoor",
                "participants": ["You (Manya)", "Nuha", "Harnoor", "Harshita"],
                "split_type": "equal",
                "split_shares": {"You (Manya)": 300.0, "Nuha": 300.0, "Harnoor": 300.0, "Harshita": 300.0},
                "payment_app": "Google Pay",
                "notes": "Flat celebration",
                "date": datetime.utcnow(),
                "created_at": datetime.utcnow()
            },
            {
                "_id": ObjectId(),
                "group_id": str(group_id),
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
        ])

        recurring_col = memory_fallback_db["recurring_bills"]
        recurring_col.docs.extend([
            {
                "_id": ObjectId(),
                "group_id": str(group_id),
                "title": "Room 304 Flat Rent",
                "amount": 24000.0,
                "category": "Rent",
                "due_day": 5,
                "paid_by": "You (Manya)",
                "split_among": ["You (Manya)", "Nuha", "Harnoor", "Harshita"],
                "frequency": "monthly",
                "status": "active",
                "notes": "Landlord account transfer",
                "created_at": datetime.utcnow()
            },
            {
                "_id": ObjectId(),
                "group_id": str(group_id),
                "title": "Airtel Xstream Fiber WiFi",
                "amount": 999.0,
                "category": "WiFi",
                "due_day": 10,
                "paid_by": "You (Manya)",
                "split_among": ["You (Manya)", "Nuha", "Harnoor", "Harshita"],
                "frequency": "monthly",
                "status": "active",
                "notes": "Fiber 200 Mbps plan",
                "created_at": datetime.utcnow()
            }
        ])


def get_database():
    """Returns current active database (Mongo Atlas or resilient in-memory fallback)."""
    if db_instance.db is not None:
        return db_instance.db
    return memory_fallback_db


async def connect_to_mongo():
    """Establishes async connection to MongoDB Atlas, with automatic graceful fallback."""
    import asyncio
    import socket
    import threading
    seed_memory_defaults()
    uri = (settings.MONGODB_URI or "").strip()
    if not uri or "<username>" in uri or "<password>" in uri:
        db_instance.db = memory_fallback_db
        db_instance.is_fallback = True
        logger.info("MongoDB URI is unconfigured/placeholder. Using resilient in-memory async database fallback.")
        return

    logger.info("Connecting to MongoDB Atlas...")
    try:
        # Fast daemon-thread pre-flight check so offline/sandboxed DNS never blocks
        reachable = {"ok": False}

        def _probe():
            try:
                host_part = uri.split("@", 1)[-1].split("/", 1)[0].split("?", 1)[0].split(",")[0]
                if uri.startswith("mongodb+srv://"):
                    import dns.resolver
                    resolver = dns.resolver.Resolver()
                    resolver.timeout = 1.0
                    resolver.lifetime = 1.2
                    ans = resolver.resolve(f"_mongodb._tcp.{host_part}", "SRV")
                    if ans:
                        reachable["ok"] = True
                else:
                    h, _, p = host_part.partition(":")
                    socket.create_connection((h, int(p or 27017)), timeout=1.2).close()
                    reachable["ok"] = True
            except Exception:
                reachable["ok"] = False

        t = threading.Thread(target=_probe, daemon=True)
        t.start()
        t.join(timeout=1.5)

        if not reachable["ok"]:
            raise TimeoutError("MongoDB host unreachable within 1.5s pre-flight check")

        db_instance.client = AsyncIOMotorClient(
            uri,
            serverSelectionTimeoutMS=1500,
            connectTimeoutMS=1500,
            socketTimeoutMS=1500,
        )
        test_db = db_instance.client[settings.DATABASE_NAME]
        await asyncio.wait_for(db_instance.client.admin.command('ping'), timeout=2.0)
        db_instance.db = test_db
        db_instance.is_fallback = False
        logger.info(f"Successfully connected to MongoDB Atlas database: {settings.DATABASE_NAME}")
    except Exception as e:
        db_instance.db = memory_fallback_db
        db_instance.is_fallback = True
        logger.warning(
            f"MongoDB Atlas unreachable ({e}). Using resilient in-memory async database fallback with seeded flatmates data."
        )


async def close_mongo_connection():
    """Closes async connection to MongoDB Atlas."""
    if db_instance.client and not db_instance.is_fallback:
        db_instance.client.close()
        logger.info("Closed MongoDB Atlas connection.")


# Collection property wrappers for convenience and clean imports
def get_users_collection():
    return get_database()["users"]


def get_groups_collection():
    return get_database()["groups"]


def get_expenses_collection():
    return get_database()["expenses"]


def get_settlement_history_collection():
    return get_database()["settlement_history"]


def get_transactions_collection():
    return get_database()["transactions"]


def get_recurring_bills_collection():
    return get_database()["recurring_bills"]


def get_activity_collection():
    return get_database()["activity_logs"]


# MongoDB helper to format document dicts (_id -> id)
def format_doc(doc: dict) -> dict:
    if not doc:
        return {}
    doc = dict(doc)
    if "_id" in doc:
        doc["id"] = str(doc.pop("_id"))
    return doc
