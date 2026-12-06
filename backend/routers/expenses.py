from datetime import datetime
from typing import List, Optional, Dict, Any
from bson import ObjectId
from fastapi import APIRouter, Depends, HTTPException, Query, status

from backend.database import (
    get_expenses_collection,
    get_groups_collection,
    get_activity_collection,
    format_doc,
)
from backend.schemas import ExpenseCreate, ExpenseResponse
from backend.utils.calculations import calculate_splits
from backend.utils.security import get_current_user, verify_room_membership

router = APIRouter(prefix="/api/expenses", tags=["Expenses"])


@router.post("/", response_model=ExpenseResponse, status_code=status.HTTP_201_CREATED)
async def create_expense(
    expense_in: ExpenseCreate,
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    """
    Save new expense & automatically update member balances in the room.
    Supports 'equal', 'exact' ('custom'), and 'percentage' split modes.
    """
    expenses_col = get_expenses_collection()
    groups_col = get_groups_collection()

    # Verify group exists & check RLS membership
    group_query = (
        {"_id": ObjectId(expense_in.group_id)}
        if ObjectId.is_valid(expense_in.group_id)
        else {"$or": [{"_id": expense_in.group_id}, {"id": expense_in.group_id}, {"name": expense_in.group_id}]}
    )
    group = await groups_col.find_one(group_query)
    if not group:
        group = await groups_col.find_one({"name": expense_in.group_id})

    if not group:
        # Auto-provision room for first-time testing with current user
        members = list(dict.fromkeys([current_user["name"], expense_in.paid_by] + expense_in.participants))
        new_group_doc = {
            "name": expense_in.group_id if len(expense_in.group_id) < 40 else "Flatmates",
            "category": "Flat",
            "members": members,
            "total_expense": 0.0,
            "balances": {m: 0.0 for m in members},
            "created_at": datetime.utcnow()
        }
        res = await groups_col.insert_one(new_group_doc)
        group = await groups_col.find_one({"_id": res.inserted_id})
    else:
        group = await verify_room_membership(str(group["_id"]), current_user["name"])

    # Validate & compute splits ('equal', 'exact'/'custom', 'percentage')
    try:
        calculated_shares = calculate_splits(
            amount=expense_in.amount,
            participants=expense_in.participants,
            split_type=expense_in.split_type or "equal",
            custom_shares=expense_in.split_shares
        )
    except ValueError as e:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail=str(e))

    current_balances = dict(group.get("balances", {}))
    existing_members = set(group.get("members", []))
    existing_members.add(expense_in.paid_by)
    for p in expense_in.participants:
        existing_members.add(p)

    # 1. Deduct share from each participant
    for participant, share in calculated_shares.items():
        current_balances[participant] = round(
            current_balances.get(participant, 0.0) - share, 2
        )

    # 2. Credit the full amount paid to payer
    current_balances[expense_in.paid_by] = round(
        current_balances.get(expense_in.paid_by, 0.0) + expense_in.amount, 2
    )

    new_total_expense = round(group.get("total_expense", 0.0) + expense_in.amount, 2)

    await groups_col.update_one(
        {"_id": group["_id"]},
        {
            "$set": {
                "balances": current_balances,
                "total_expense": new_total_expense,
                "members": list(existing_members),
                "updated_at": datetime.utcnow()
            }
        }
    )

    now = datetime.utcnow()
    expense_doc = {
        "group_id": str(group["_id"]),
        "title": expense_in.title,
        "amount": expense_in.amount,
        "category": expense_in.category,
        "paid_by": expense_in.paid_by,
        "participants": expense_in.participants,
        "split_type": expense_in.split_type or "equal",
        "split_shares": calculated_shares,
        "payment_app": expense_in.payment_app,
        "notes": expense_in.notes,
        "receipt_url": expense_in.receipt_url,
        "date": expense_in.date or now,
        "created_at": now
    }

    insert_result = await expenses_col.insert_one(expense_doc)
    expense_doc["id"] = str(insert_result.inserted_id)

    # Log to activity feed
    try:
        act_col = get_activity_collection()
        await act_col.insert_one({
            "group_id": str(group["_id"]),
            "type": "expense_added",
            "title": f"Added \"{expense_in.title}\"",
            "description": f"₹{expense_in.amount:.0f} paid by {expense_in.paid_by} • Split ({expense_in.split_type}) among {len(expense_in.participants)} roomies",
            "amount": expense_in.amount,
            "actor": expense_in.paid_by,
            "metadata": {"category": expense_in.category, "payment_app": expense_in.payment_app},
            "created_at": now,
        })
    except Exception:
        pass

    return ExpenseResponse(**format_doc(expense_doc))


@router.get("/", response_model=List[ExpenseResponse])
async def list_expenses(
    group_id: Optional[str] = Query(None, description="Filter by group ID"),
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    """List expenses (enforces room membership when group_id is provided)."""
    expenses_col = get_expenses_collection()
    query: Dict[str, Any] = {}
    if group_id:
        group = await verify_room_membership(group_id, current_user["name"])
        query["group_id"] = str(group["_id"])

    cursor = expenses_col.find(query).sort("created_at", -1)
    expenses = []
    async for doc in cursor:
        expenses.append(ExpenseResponse(**format_doc(doc)))
    return expenses


@router.get("/{expense_id}", response_model=ExpenseResponse)
async def get_expense(
    expense_id: str,
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    """Retrieve details of a specific expense."""
    expenses_col = get_expenses_collection()
    query = {"_id": ObjectId(expense_id)} if ObjectId.is_valid(expense_id) else {"_id": expense_id}
    doc = await expenses_col.find_one(query)
    if not doc:
        raise HTTPException(status_code=404, detail="Expense not found")
    await verify_room_membership(doc["group_id"], current_user["name"])
    return ExpenseResponse(**format_doc(doc))


@router.delete("/{expense_id}", status_code=status.HTTP_200_OK)
async def delete_expense(
    expense_id: str,
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    """Delete an expense and reverse its effect on member balances."""
    expenses_col = get_expenses_collection()
    groups_col = get_groups_collection()

    query = {"_id": ObjectId(expense_id)} if ObjectId.is_valid(expense_id) else {"_id": expense_id}
    expense = await expenses_col.find_one(query)
    if not expense:
        raise HTTPException(status_code=404, detail="Expense not found")

    group_id = expense.get("group_id")
    group = await verify_room_membership(group_id, current_user["name"])

    current_balances = dict(group.get("balances", {}))
    split_shares = expense.get("split_shares", {})
    amount = expense.get("amount", 0.0)
    paid_by = expense.get("paid_by")

    # Reverse participant debits
    for participant, share in split_shares.items():
        current_balances[participant] = round(
            current_balances.get(participant, 0.0) + share, 2
        )

    # Reverse payer credit
    if paid_by in current_balances:
        current_balances[paid_by] = round(
            current_balances.get(paid_by, 0.0) - amount, 2
        )

    new_total = max(0.0, round(group.get("total_expense", 0.0) - amount, 2))

    await groups_col.update_one(
        {"_id": group["_id"]},
        {
            "$set": {
                "balances": current_balances,
                "total_expense": new_total,
                "updated_at": datetime.utcnow()
            }
        }
    )

    await expenses_col.delete_one(query)

    # Log deletion
    try:
        act_col = get_activity_collection()
        await act_col.insert_one({
            "group_id": str(group["_id"]),
            "type": "expense_deleted",
            "title": f"Deleted \"{expense.get('title', 'Expense')}\"",
            "description": f"Reversed ₹{amount:.0f} split by {current_user['name']}",
            "amount": amount,
            "actor": current_user["name"],
            "created_at": datetime.utcnow(),
        })
    except Exception:
        pass

    return {"message": "Expense deleted and group balances successfully updated"}
