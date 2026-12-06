from datetime import datetime
from typing import List, Dict, Any
from fastapi import APIRouter, Depends, Query

from backend.database import (
    get_activity_collection,
    get_expenses_collection,
    get_settlement_history_collection,
    format_doc,
)
from backend.schemas import ActivityItemResponse
from backend.utils.security import get_current_user, verify_room_membership

router = APIRouter(prefix="/api/activity", tags=["Activity Feed & Settlement History"])


@router.get("/{group_id}", response_model=List[ActivityItemResponse])
async def get_activity_feed(
    group_id: str,
    limit: int = Query(50, le=100),
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    """
    Get full activity feed combining logged events, expenses, and settlements in chronological order (newest first).
    """
    group = await verify_room_membership(group_id, current_user["name"])
    group_id_str = str(group["_id"])
    match_ids = list({group_id_str, group.get("name", group_id_str), group_id})

    act_col = get_activity_collection()
    exp_col = get_expenses_collection()
    settle_col = get_settlement_history_collection()

    combined_items: List[Dict[str, Any]] = []

    cursor = act_col.find({"group_id": {"$in": match_ids}}).sort("created_at", -1).limit(limit)
    async for doc in cursor:
        doc = format_doc(doc)
        combined_items.append({
            "id": doc.get("id"),
            "group_id": group_id_str,
            "type": doc.get("type", "expense_added"),
            "title": doc.get("title", "Activity"),
            "description": doc.get("description", ""),
            "amount": float(doc.get("amount", 0.0)),
            "actor": doc.get("actor", "Roomie"),
            "target": doc.get("target"),
            "metadata": doc.get("metadata", {}),
            "created_at": doc.get("created_at") or datetime.utcnow(),
        })

    if len(combined_items) < 5:
        exp_cursor = exp_col.find({"group_id": {"$in": match_ids}}).sort("created_at", -1).limit(limit)
        async for doc in exp_cursor:
            doc = format_doc(doc)
            if any(doc.get("title", "") in item["title"] for item in combined_items):
                continue
            amt = float(doc.get("amount", 0.0))
            payer = doc.get("paid_by", "You (Manya)")
            parts = doc.get("participants", [])
            combined_items.append({
                "id": f"exp_{doc.get('id')}",
                "group_id": group_id_str,
                "type": "expense_added",
                "title": f"Added \"{doc.get('title', 'Expense')}\"",
                "description": f"₹{amt:.0f} paid by {payer} • Split {len(parts)} ways via {doc.get('payment_app', 'UPI')}",
                "amount": amt,
                "actor": payer,
                "target": None,
                "metadata": {"category": doc.get("category"), "shares": doc.get("split_shares")},
                "created_at": doc.get("created_at") or doc.get("date") or datetime.utcnow(),
            })

    settle_cursor = settle_col.find({"group_id": {"$in": match_ids}}).sort("created_at", -1).limit(limit)
    async for doc in settle_cursor:
        doc = format_doc(doc)
        amt = float(doc.get("amount", 0.0))
        from_user = doc.get("from_user", "Roomie")
        to_user = doc.get("to_user", "You (Manya)")
        combined_items.append({
            "id": f"stl_{doc.get('id')}",
            "group_id": group_id_str,
            "type": "settled",
            "title": f"Debt Settled: {from_user} ➔ {to_user}",
            "description": f"Paid ₹{amt:.0f} via {doc.get('payment_method', 'UPI Direct')}{' (' + doc['notes'] + ')' if doc.get('notes') else ''}",
            "amount": amt,
            "actor": from_user,
            "target": to_user,
            "metadata": {"upi": doc.get("to_upi"), "ref": doc.get("reference_id")},
            "created_at": doc.get("created_at") or datetime.utcnow(),
        })

    combined_items.sort(key=lambda x: x["created_at"], reverse=True)
    return [ActivityItemResponse(**item) for item in combined_items[:limit]]
