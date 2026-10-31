from datetime import datetime
from typing import List
from bson import ObjectId
from fastapi import APIRouter, HTTPException, status

from backend.database import (
    get_groups_collection,
    get_expenses_collection,
    format_doc,
)
from backend.schemas import (
    GroupCreate,
    GroupResponse,
    ExpenseResponse,
    GroupExpensesSummaryResponse,
    DebtItem,
)
from backend.utils.calculations import calculate_pairwise_debts

router = APIRouter(prefix="/api/groups", tags=["Groups"])

@router.post("/", response_model=GroupResponse, status_code=status.HTTP_201_CREATED)
async def create_group(group_in: GroupCreate):
    """Create a new roommate or flat group."""
    groups_col = get_groups_collection()

    group_doc = {
        "name": group_in.name,
        "category": group_in.category or "Flatmates",
        "members": list(set(group_in.members)),
        "total_expense": 0.0,
        "balances": {m: 0.0 for m in group_in.members},
        "created_at": datetime.utcnow()
    }

    result = await groups_col.insert_one(group_doc)
    group_doc["id"] = str(result.inserted_id)
    return GroupResponse(**format_doc(group_doc))

@router.get("/", response_model=List[GroupResponse])
async def list_groups():
    """List all groups."""
    groups_col = get_groups_collection()
    cursor = groups_col.find().sort("created_at", -1)
    groups = []
    async for doc in cursor:
        groups.append(GroupResponse(**format_doc(doc)))
    return groups

@router.get("/{group_id}", response_model=GroupResponse)
async def get_group(group_id: str):
    """Get group details by ID."""
    groups_col = get_groups_collection()
    query = {"_id": ObjectId(group_id)} if ObjectId.is_valid(group_id) else {"_id": group_id}
    doc = await groups_col.find_one(query)
    if not doc:
        # Check by id string
        doc = await groups_col.find_one({"id": group_id})
    if not doc:
        raise HTTPException(status_code=404, detail="Group not found")
    return GroupResponse(**format_doc(doc))

@router.get("/{group_id}/expenses", response_model=GroupExpensesSummaryResponse)
async def get_group_expenses(group_id: str):
    """
    Fetch group expenses and total calculations.
    Returns:
    - List of all group expenses
    - Total expenses sum
    - Count of transactions
    - Current member net balances
    """
    groups_col = get_groups_collection()
    expenses_col = get_expenses_collection()

    # Find group
    query = {"_id": ObjectId(group_id)} if ObjectId.is_valid(group_id) else {"_id": group_id}
    group = await groups_col.find_one(query)
    if not group:
        group = await groups_col.find_one({"id": group_id})
    if not group:
        raise HTTPException(status_code=404, detail="Group not found")

    # Fetch expenses for this group
    group_id_str = str(group["_id"])
    cursor = expenses_col.find({"group_id": group_id_str}).sort("date", -1)
    
    expenses: List[ExpenseResponse] = []
    total_calc = 0.0
    async for exp_doc in cursor:
        exp = ExpenseResponse(**format_doc(exp_doc))
        expenses.append(exp)
        total_calc += exp.amount

    return GroupExpensesSummaryResponse(
        group_id=group_id_str,
        group_name=group.get("name", "Flatmates"),
        total_expenses=round(total_calc, 2),
        expense_count=len(expenses),
        expenses=expenses,
        member_balances=group.get("balances", {})
    )

@router.get("/{group_id}/debts", response_model=List[DebtItem])
async def get_group_debts(group_id: str):
    """
    Calculate simplified pairwise debts for a group.
    Shows who owes whom how much money to settle everything with minimum transfers.
    """
    groups_col = get_groups_collection()
    query = {"_id": ObjectId(group_id)} if ObjectId.is_valid(group_id) else {"_id": group_id}
    group = await groups_col.find_one(query)
    if not group:
        group = await groups_col.find_one({"id": group_id})
    if not group:
        raise HTTPException(status_code=404, detail="Group not found")

    balances = group.get("balances", {})
    return calculate_pairwise_debts(balances)
