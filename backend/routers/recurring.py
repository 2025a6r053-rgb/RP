from datetime import datetime
from typing import List, Optional, Dict, Any
from bson import ObjectId
from fastapi import APIRouter, Depends, HTTPException, status

from backend.database import (
    get_recurring_bills_collection,
    get_groups_collection,
    get_expenses_collection,
    get_activity_collection,
    format_doc,
)
from backend.schemas import (
    RecurringBillCreate,
    RecurringBillUpdate,
    RecurringBillResponse,
)
from backend.utils.calculations import calculate_splits
from backend.utils.security import get_current_user, verify_room_membership

router = APIRouter(prefix="/api/recurring", tags=["Recurring Bills & Rent Reminders"])

DEFAULT_RECURRING = [
    {
        "title": "Monthly Flat Rent",
        "category": "Rent",
        "amount": 20000.0,
        "due_day": 5,
        "paid_by": "You (Manya)",
        "split_among": ["You (Manya)", "Nuha", "Harnoor", "Harshita"],
        "frequency": "monthly",
        "status": "active",
        "notes": "Paid directly to flat owner Mr. Sharma via NEFT/UPI",
    },
    {
        "title": "Airtel Xstream Fiber WiFi",
        "category": "WiFi",
        "amount": 1200.0,
        "due_day": 10,
        "paid_by": "You (Manya)",
        "split_among": ["You (Manya)", "Nuha", "Harnoor", "Harshita"],
        "frequency": "monthly",
        "status": "active",
        "notes": "200 Mbps unlimited plan, Landline 011-28392",
    },
    {
        "title": "Electricity & Inverter Bill",
        "category": "Electricity",
        "amount": 2400.0,
        "due_day": 15,
        "paid_by": "Harnoor",
        "split_among": ["You (Manya)", "Nuha", "Harnoor", "Harshita"],
        "frequency": "monthly",
        "status": "active",
        "notes": "Torrent Power Consumer CA #9902341",
    },
    {
        "title": "Maid & Cook Monthly Fees",
        "category": "Maid/Cook",
        "amount": 4000.0,
        "due_day": 1,
        "paid_by": "You (Manya)",
        "split_among": ["You (Manya)", "Nuha", "Harnoor", "Harshita"],
        "frequency": "monthly",
        "status": "active",
        "notes": "Cooking (lunch + dinner) & room cleaning",
    },
]

@router.get("/{group_id}", response_model=List[RecurringBillResponse])
async def list_recurring_bills(
    group_id: str,
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    """
    List all recurring bills for a group.
    If none exist yet, automatically seeds default flat bills (Rent, WiFi, Electricity, Maid/Cook).
    """
    group = await verify_room_membership(group_id, current_user["name"])
    group_id_str = str(group["_id"])
    bills_col = get_recurring_bills_collection()
    cursor = bills_col.find({"group_id": {"$in": [group_id_str, group.get("name"), group_id]}}).sort("due_day", 1)
    results = []
    async for doc in cursor:
        results.append(RecurringBillResponse(**format_doc(doc)))

    if not results:
        now = datetime.utcnow()
        for item in DEFAULT_RECURRING:
            doc = {
                **item,
                "group_id": group_id_str,
                "created_at": now,
                "last_split_date": None,
            }
            res = await bills_col.insert_one(doc)
            doc["id"] = str(res.inserted_id)
            results.append(RecurringBillResponse(**format_doc(doc)))

    return results

@router.post("/", response_model=RecurringBillResponse, status_code=status.HTTP_201_CREATED)
async def create_recurring_bill(
    bill_in: RecurringBillCreate,
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    """Create a new recurring bill (e.g. Rent, WiFi, Cook, Maintenance)."""
    group = await verify_room_membership(bill_in.group_id, current_user["name"])
    group_id_str = str(group["_id"])
    bills_col = get_recurring_bills_collection()
    act_col = get_activity_collection()

    now = datetime.utcnow()
    doc = {
        "group_id": group_id_str,
        "title": bill_in.title,
        "amount": bill_in.amount,
        "category": bill_in.category,
        "due_day": bill_in.due_day,
        "paid_by": bill_in.paid_by or current_user["name"],
        "split_among": bill_in.split_among,
        "frequency": bill_in.frequency or "monthly",
        "status": "active",
        "notes": bill_in.notes,
        "last_split_date": None,
        "created_at": now,
    }

    res = await bills_col.insert_one(doc)
    doc["id"] = str(res.inserted_id)

    try:
        await act_col.insert_one({
            "group_id": group_id_str,
            "type": "recurring_created",
            "title": f"Recurring bill created: {bill_in.title}",
            "description": f"₹{bill_in.amount:.0f} due on day {bill_in.due_day} each month",
            "amount": bill_in.amount,
            "actor": bill_in.paid_by or current_user["name"],
            "created_at": now,
        })
    except Exception:
        pass

    return RecurringBillResponse(**format_doc(doc))

@router.put("/{bill_id}", response_model=RecurringBillResponse)
async def update_recurring_bill(
    bill_id: str,
    bill_update: RecurringBillUpdate,
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    """Update details of a recurring bill."""
    bills_col = get_recurring_bills_collection()
    query = {"_id": ObjectId(bill_id)} if ObjectId.is_valid(bill_id) else {"_id": bill_id}

    existing = await bills_col.find_one(query)
    if not existing:
        raise HTTPException(status_code=404, detail="Recurring bill not found")

    await verify_room_membership(existing["group_id"], current_user["name"])

    update_dict = {k: v for k, v in bill_update.model_dump().items() if v is not None}
    if update_dict:
        update_dict["updated_at"] = datetime.utcnow()
        await bills_col.update_one(query, {"$set": update_dict})

    updated = await bills_col.find_one(query)
    return RecurringBillResponse(**format_doc(updated))

@router.delete("/{bill_id}", status_code=status.HTTP_200_OK)
async def delete_recurring_bill(
    bill_id: str,
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    """Delete a recurring bill."""
    bills_col = get_recurring_bills_collection()
    query = {"_id": ObjectId(bill_id)} if ObjectId.is_valid(bill_id) else {"_id": bill_id}
    existing = await bills_col.find_one(query)
    if not existing:
        raise HTTPException(status_code=404, detail="Recurring bill not found")
    await verify_room_membership(existing["group_id"], current_user["name"])
    await bills_col.delete_one(query)
    return {"message": "Recurring bill deleted successfully"}

@router.post("/{bill_id}/split", status_code=status.HTTP_201_CREATED)
async def split_recurring_bill(
    bill_id: str,
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    """
    Auto-split this recurring bill into an actual expense for the month,
    updating group balances and logging to the activity feed.
    """
    bills_col = get_recurring_bills_collection()
    groups_col = get_groups_collection()
    expenses_col = get_expenses_collection()
    act_col = get_activity_collection()

    query = {"_id": ObjectId(bill_id)} if ObjectId.is_valid(bill_id) else {"_id": bill_id}
    bill = await bills_col.find_one(query)
    if not bill:
        raise HTTPException(status_code=404, detail="Recurring bill not found")

    group = await verify_room_membership(bill["group_id"], current_user["name"])
    group_id = str(group["_id"])

    amt = float(bill["amount"])
    payer = bill.get("paid_by", "You (Manya)")
    participants = bill.get("split_among", ["You (Manya)", "Nuha", "Harnoor", "Harshita"])

    shares = calculate_splits(amt, participants, split_type="equal")

    # Update group balances
    if group:
        balances = group.get("balances", {})
        for p, s in shares.items():
            balances[p] = round(balances.get(p, 0.0) - s, 2)
        balances[payer] = round(balances.get(payer, 0.0) + amt, 2)
        new_total = round(group.get("total_expense", 0.0) + amt, 2)

        await groups_col.update_one(
            {"_id": group["_id"]},
            {"$set": {"balances": balances, "total_expense": new_total, "updated_at": datetime.utcnow()}}
        )

    now = datetime.utcnow()
    exp_doc = {
        "group_id": group_id,
        "title": f"{bill['title']} ({now.strftime('%b %Y')})",
        "amount": amt,
        "category": bill.get("category", "Rent"),
        "paid_by": payer,
        "participants": participants,
        "split_type": "equal",
        "split_shares": shares,
        "payment_app": "UPI Direct",
        "notes": f"Auto-split from recurring bill on {now.strftime('%d %b %Y')}",
        "date": now,
        "created_at": now,
    }
    exp_res = await expenses_col.insert_one(exp_doc)

    # Update recurring bill last split date
    await bills_col.update_one(query, {"$set": {"last_split_date": now}})

    # Log to activity feed
    await act_col.insert_one({
        "group_id": group_id,
        "type": "recurring_split",
        "title": f"Auto-split: {bill['title']}",
        "description": f"₹{amt:.0f} paid by {payer}, split among {len(participants)} roomies (₹{amt / len(participants):.0f} each)",
        "amount": amt,
        "actor": payer,
        "created_at": now,
    })

    return {
        "message": f"Successfully split {bill['title']} among {len(participants)} roommates!",
        "expense_id": str(exp_res.inserted_id),
        "amount": amt,
        "per_head": round(amt / len(participants), 2)
    }

