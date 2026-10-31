from datetime import datetime
from typing import List, Optional
from bson import ObjectId
from fastapi import APIRouter, HTTPException, Query, status

from backend.database import (
    get_expenses_collection,
    get_groups_collection,
    format_doc,
)
from backend.schemas import ExpenseCreate, ExpenseResponse
from backend.utils.calculations import calculate_splits

router = APIRouter(prefix="/api/expenses", tags=["Expenses"])

@router.post("/", response_model=ExpenseResponse, status_code=status.HTTP_201_CREATED)
async def create_expense(expense_in: ExpenseCreate):
    """
    Save new expense & automatically update member balances in the group.
    
    Formula:
    - Payer pays total `amount`.
    - Each participant shares their split share.
    - Payer balance increases by: `amount - payer_share` (they are owed money).
    - Each participant's balance decreases by: `participant_share` (they owe money).
    """
    expenses_col = get_expenses_collection()
    groups_col = get_groups_collection()

    # Verify or retrieve the group
    group_query = {"_id": ObjectId(expense_in.group_id)} if ObjectId.is_valid(expense_in.group_id) else {"_id": expense_in.group_id}
    group = await groups_col.find_one(group_query)

    if not group:
        # Check by string id or create a default group on the fly if testing
        group = await groups_col.find_one({"id": expense_in.group_id})
        if not group:
            # Auto-provision group for smooth onboarding
            new_group_doc = {
                "name": "Flatmates",
                "category": "Flat",
                "members": list(set([expense_in.paid_by] + expense_in.participants)),
                "total_expense": 0.0,
                "balances": {},
                "created_at": datetime.utcnow()
            }
            res = await groups_col.insert_one(new_group_doc)
            group_query = {"_id": res.inserted_id}
            group = await groups_col.find_one(group_query)

    # Calculate exact splits per participant
    calculated_shares = calculate_splits(
        amount=expense_in.amount,
        participants=expense_in.participants,
        split_type=expense_in.split_type or "equal",
        custom_shares=expense_in.split_shares
    )

    # Current group balances
    current_balances = group.get("balances", {})
    existing_members = set(group.get("members", []))
    existing_members.add(expense_in.paid_by)
    for p in expense_in.participants:
        existing_members.add(p)

    # Update balances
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

    # Persist updated balances to group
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

    # Prepare expense document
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

    return ExpenseResponse(**format_doc(expense_doc))

@router.get("/", response_model=List[ExpenseResponse])
async def list_expenses(group_id: Optional[str] = Query(None, description="Filter by group ID")):
    """List all expenses, optionally filtered by group_id."""
    expenses_col = get_expenses_collection()
    query = {}
    if group_id:
        query["group_id"] = group_id

    cursor = expenses_col.find(query).sort("created_at", -1)
    expenses = []
    async for doc in cursor:
        expenses.append(ExpenseResponse(**format_doc(doc)))
    return expenses

@router.get("/{expense_id}", response_model=ExpenseResponse)
async def get_expense(expense_id: str):
    """Retrieve details of a specific expense."""
    expenses_col = get_expenses_collection()
    query = {"_id": ObjectId(expense_id)} if ObjectId.is_valid(expense_id) else {"_id": expense_id}
    doc = await expenses_col.find_one(query)
    if not doc:
        raise HTTPException(status_code=404, detail="Expense not found")
    return ExpenseResponse(**format_doc(doc))

@router.delete("/{expense_id}", status_code=status.HTTP_200_OK)
async def delete_expense(expense_id: str):
    """Delete an expense and reverse its effect on member balances."""
    expenses_col = get_expenses_collection()
    groups_col = get_groups_collection()

    query = {"_id": ObjectId(expense_id)} if ObjectId.is_valid(expense_id) else {"_id": expense_id}
    expense = await expenses_col.find_one(query)
    if not expense:
        raise HTTPException(status_code=404, detail="Expense not found")

    # Reverse balances in the group
    group_id = expense.get("group_id")
    group_query = {"_id": ObjectId(group_id)} if ObjectId.is_valid(group_id) else {"_id": group_id}
    group = await groups_col.find_one(group_query)

    if group:
        current_balances = group.get("balances", {})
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
    return {"message": "Expense deleted and group balances successfully updated"}
