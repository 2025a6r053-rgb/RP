from datetime import datetime
from typing import List, Dict, Any
from fastapi import APIRouter, Depends, status

from backend.database import (
    get_settlement_history_collection,
    get_groups_collection,
    get_activity_collection,
    format_doc,
)
from backend.schemas import SettlementCreate, SettlementResponse
from backend.utils.security import get_current_user, verify_room_membership

router = APIRouter(prefix="/api/settle", tags=["Settlements"])


@router.post("/", response_model=SettlementResponse, status_code=status.HTTP_201_CREATED)
async def log_settlement(
    settlement_in: SettlementCreate,
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    """
    Log settlement payment between roomies and update balances in MongoDB.
    """
    group = await verify_room_membership(settlement_in.group_id, current_user["name"])
    settlement_col = get_settlement_history_collection()
    groups_col = get_groups_collection()

    current_balances = dict(group.get("balances", {}))
    from_user = settlement_in.from_user
    to_user = settlement_in.to_user
    amt = settlement_in.amount

    current_balances[from_user] = round(current_balances.get(from_user, 0.0) + amt, 2)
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

    try:
        act_col = get_activity_collection()
        await act_col.insert_one({
            "group_id": str(group["_id"]),
            "type": "settled",
            "title": f"Debt Settled: {settlement_in.from_user} ➔ {settlement_in.to_user}",
            "description": f"Paid ₹{settlement_in.amount:.0f} via {settlement_in.payment_method or 'UPI Direct'}",
            "amount": settlement_in.amount,
            "actor": settlement_in.from_user,
            "target": settlement_in.to_user,
            "metadata": {"to_upi": settlement_in.to_upi, "ref": settlement_in.reference_id},
            "created_at": datetime.utcnow(),
        })
    except Exception:
        pass

    return SettlementResponse(**format_doc(settlement_doc))


@router.get("/{group_id}", response_model=List[SettlementResponse])
async def get_settlement_history(
    group_id: str,
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    """Fetch settlement history for a group."""
    group = await verify_room_membership(group_id, current_user["name"])
    group_id_str = str(group["_id"])
    settlement_col = get_settlement_history_collection()
    cursor = settlement_col.find(
        {"group_id": {"$in": [group_id_str, group.get("name"), group_id]}}
    ).sort("created_at", -1)

    history = []
    async for doc in cursor:
        history.append(SettlementResponse(**format_doc(doc)))
    return history
