from datetime import datetime
from typing import List, Optional
from bson import ObjectId
from fastapi import APIRouter, HTTPException, Query, status

from backend.database import (
    get_settlement_history_collection,
    get_groups_collection,
    format_doc,
)
from backend.schemas import SettlementCreate, SettlementResponse

router = APIRouter(prefix="/api/settle", tags=["Settlements"])

@router.post("/", response_model=SettlementResponse, status_code=status.HTTP_201_CREATED)
async def log_settlement(settlement_in: SettlementCreate):
    """
    Log settlement payment between roomies (e.g., Manya to Nuha, or Nuha to Manya).
    
    When a settlement payment occurs:
    - Payer ('from_user') sends 'amount' to 'to_user'.
    - 'from_user' balance increases by +amount (debt is cleared/reduced).
    - 'to_user' balance decreases by -amount (they received what they were owed).
    - Settlement is logged in 'settlement_history'.
    """
    settlement_col = get_settlement_history_collection()
    groups_col = get_groups_collection()

    # Find the group
    group_query = (
        {"_id": ObjectId(settlement_in.group_id)}
        if ObjectId.is_valid(settlement_in.group_id)
        else {"_id": settlement_in.group_id}
    )
    group = await groups_col.find_one(group_query)
    if not group:
        group = await groups_col.find_one({"id": settlement_in.group_id})
    if not group:
        raise HTTPException(status_code=404, detail="Group not found for settlement")

    # Update group balances
    current_balances = group.get("balances", {})
    from_user = settlement_in.from_user
    to_user = settlement_in.to_user
    amt = settlement_in.amount

    # Increase payer's balance (settling their negative balance/debt)
    current_balances[from_user] = round(current_balances.get(from_user, 0.0) + amt, 2)
    # Decrease receiver's balance (they have received their credit)
    current_balances[to_user] = round(current_balances.get(to_user, 0.0) - amt, 2)

    await groups_col.update_one(
        {"_id": group["_id"]},
        {
            "$set": {
                "balances": current_balances,
                "updated_at": datetime.utcnow()
            }
        }
    )

    # Insert settlement history
    settlement_doc = {
        "group_id": str(group["_id"]),
        "from_user": settlement_in.from_user,
        "to_user": settlement_in.to_user,
        "to_upi": settlement_in.to_upi,
        "amount": settlement_in.amount,
        "payment_method": settlement_in.payment_method or "UPI Direct",
        "reference_id": settlement_in.reference_id,
        "notes": settlement_in.notes,
        "created_at": datetime.utcnow()
    }

    result = await settlement_col.insert_one(settlement_doc)
    settlement_doc["id"] = str(result.inserted_id)

    return SettlementResponse(**format_doc(settlement_doc))

@router.get("/{group_id}", response_model=List[SettlementResponse])
async def get_settlement_history(group_id: str):
    """Fetch settlement history for a group."""
    settlement_col = get_settlement_history_collection()
    cursor = settlement_col.find({"group_id": group_id}).sort("created_at", -1)
    
    history = []
    async for doc in cursor:
        history.append(SettlementResponse(**format_doc(doc)))
    return history
