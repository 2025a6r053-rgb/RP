import logging
from motor.motor_asyncio import AsyncIOMotorClient, AsyncIOMotorDatabase
from backend.config import settings

logger = logging.getLogger("roomiepay.database")

class Database:
    client: AsyncIOMotorClient = None
    db: AsyncIOMotorDatabase = None

db_instance = Database()

def get_database() -> AsyncIOMotorDatabase:
    """Returns the current active AsyncIOMotorDatabase instance."""
    return db_instance.db

async def connect_to_mongo():
    """Establishes async connection to MongoDB Atlas."""
    logger.info("Connecting to MongoDB Atlas...")
    try:
        db_instance.client = AsyncIOMotorClient(
            settings.MONGODB_URI,
            serverSelectionTimeoutMS=5000
        )
        db_instance.db = db_instance.client[settings.DATABASE_NAME]
        
        # Test connection ping
        await db_instance.client.admin.command('ping')
        logger.info(f"Successfully connected to MongoDB Atlas database: {settings.DATABASE_NAME}")
    except Exception as e:
        logger.warning(
            f"Could not connect to MongoDB Atlas at {settings.MONGODB_URI}. "
            f"Error: {e}. Please ensure MONGODB_URI in backend/.env is updated with valid Atlas credentials."
        )

async def close_mongo_connection():
    """Closes async connection to MongoDB Atlas."""
    if db_instance.client:
        db_instance.client.close()
        logger.info("Closed MongoDB Atlas connection.")

# Collection property wrappers for convenience and clean imports
def get_users_collection():
    return db_instance.db["users"]

def get_groups_collection():
    return db_instance.db["groups"]

def get_expenses_collection():
    return db_instance.db["expenses"]

def get_settlement_history_collection():
    return db_instance.db["settlement_history"]

# MongoDB helper to format document dicts (_id -> id)
def format_doc(doc: dict) -> dict:
    if not doc:
        return {}
    doc = dict(doc)
    if "_id" in doc:
        doc["id"] = str(doc.pop("_id"))
    return doc
