import secrets
import string
from datetime import datetime
from typing import List, Dict, Any
from bson import ObjectId
from fastapi import APIRouter, Depends, HTTPException, status

from backend.database import (
    get_groups_collection,
    get_expenses_collection,
    get_users_collection,
    format_doc,
)
from backend.schemas import (
    GroupCreate,
    GroupResponse,
    ExpenseResponse,
    GroupExpensesSummaryResponse,
    DebtItem,
    RoomJoinRequest,
    RoomInviteRequest,
    RoomBalanceResponse,
)
from backend.utils.calculations import calculate_pairwise_debts
from backend.utils.security import get_current_user, verify_room_membership

router = APIRouter(prefix="/api/groups", tags=["Groups & Rooms"])
rooms_api_router = APIRouter(prefix="/api/rooms", tags=["Groups & Rooms"])
rooms_router = APIRouter(prefix="/rooms", tags=["Groups & Rooms"])


def _generate_room_code(length: int = 6) -> str:
    alphabet = string.ascii_uppercase + string.digits
    return "".join(secrets.choice(alphabet) for _ in range(length))


async def _find_group_or_404(group_id: str) -> Dict[str, Any]:
    groups_col = get_groups_collection()
    query = (
        {"_id": ObjectId(group_id)}
        if ObjectId.is_valid(group_id)
        else {"$or": [{"_id": group_id}, {"id": group_id}, {"name": group_id}, {"room_code": group_id}]}
    )
    group = await groups_col.find_one(query)
    if not group:
        group = await groups_col.find_one({"name": group_id})
    if not group:
        raise HTTPException(status_code=404, detail="Room or group not found")
    return group


async def _create_group_logic(group_in: GroupCreate, current_user: Dict[str, Any]) -> GroupResponse:
    groups_col = get_groups_collection()
    members = list(dict.fromkeys(group_in.members + [current_user["name"]]))

    room_code = _generate_room_code()
    while await groups_col.find_one({"room_code": room_code}):
        room_code = _generate_room_code()

    group_doc = {
        "name": group_in.name.strip(),
        "room_code": room_code,
        "category": group_in.category or "Flatmates",
        "members": members,
        "total_expense": 0.0,
        "balances": {m: 0.0 for m in members},
        "created_by": current_user["name"],
        "created_at": datetime.utcnow()
    }

    result = await groups_col.insert_one(group_doc)
    group_doc["id"] = str(result.inserted_id)
    return GroupResponse(**format_doc(group_doc))


async def _list_groups_logic(current_user: Dict[str, Any]) -> List[GroupResponse]:
    groups_col = get_groups_collection()
    cursor = groups_col.find().sort("created_at", -1)
    user_name = current_user["name"].lower()
    groups = []
    async for doc in cursor:
        members = [m.lower() for m in doc.get("members", [])]
        if any(user_name == m or user_name in m or m in user_name for m in members):
            groups.append(GroupResponse(**format_doc(doc)))
    return groups


async def _join_room_logic(join_in: RoomJoinRequest, current_user: Dict[str, Any]) -> GroupResponse:
    groups_col = get_groups_collection()
    code = join_in.room_code.strip().upper()
    group = await groups_col.find_one({"room_code": code})
    if not group:
        raise HTTPException(status_code=404, detail=f"No room found with invite code '{code}'.")

    member_name = (join_in.member_name or current_user["name"]).strip()
    members = list(group.get("members", []))
    balances = dict(group.get("balances", {}))

    if member_name not in members:
        members.append(member_name)
        balances.setdefault(member_name, 0.0)
        await groups_col.update_one(
            {"_id": group["_id"]},
            {"$set": {"members": members, "balances": balances, "updated_at": datetime.utcnow()}}
        )
        group["members"] = members
        group["balances"] = balances

    return GroupResponse(**format_doc(group))


async def _invite_member_logic(
    room_id: str, invite_in: RoomInviteRequest, current_user: Dict[str, Any]
) -> Dict[str, Any]:
    group = await verify_room_membership(room_id, current_user["name"])
    groups_col = get_groups_collection()
    users_col = get_users_collection()

    target = invite_in.email_or_name.strip()
    user_doc = await users_col.find_one({"$or": [{"name": target}, {"email": target.lower()}]})
    member_name = user_doc["name"] if user_doc else target

    members = list(group.get("members", []))
    balances = dict(group.get("balances", {}))
    if member_name not in members:
        members.append(member_name)
        balances.setdefault(member_name, 0.0)
        await groups_col.update_one(
            {"_id": group["_id"]},
            {"$set": {"members": members, "balances": balances, "updated_at": datetime.utcnow()}}
        )

    room_code = group.get("room_code") or "RM304X"
    return {
        "message": f"Invited '{member_name}' to room '{group.get('name')}'.",
        "room_id": str(group["_id"]),
        "room_name": group.get("name"),
        "room_code": room_code,
        "members": members,
    }


async def _get_room_balances_logic(room_id: str, current_user: Dict[str, Any]) -> RoomBalanceResponse:
    group = await verify_room_membership(room_id, current_user["name"])
    balances = {k: round(float(v), 2) for k, v in group.get("balances", {}).items()}
    debts = calculate_pairwise_debts(balances)

    user_name = current_user["name"]
    you_owe = 0.0
    you_are_owed = 0.0
    for d in debts:
        if d.from_user.lower() == user_name.lower() or user_name.lower() in d.from_user.lower():
            you_owe += d.amount
        elif d.to_user.lower() == user_name.lower() or user_name.lower() in d.to_user.lower():
            you_are_owed += d.amount

    return RoomBalanceResponse(
        room_id=str(group["_id"]),
        room_name=group.get("name", "Flatmates"),
        room_code=group.get("room_code"),
        balances=balances,
        simplified_debts=debts,
        you_owe=round(you_owe, 2),
        you_are_owed=round(you_are_owed, 2),
    )


async def _get_group_expenses_logic(group_id: str, current_user: Dict[str, Any]) -> GroupExpensesSummaryResponse:
    group = await verify_room_membership(group_id, current_user["name"])
    expenses_col = get_expenses_collection()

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


# --- /api/groups routes ---
@router.post("/", response_model=GroupResponse, status_code=status.HTTP_201_CREATED)
async def create_group(group_in: GroupCreate, current_user: Dict[str, Any] = Depends(get_current_user)):
    return await _create_group_logic(group_in, current_user)


@router.get("/", response_model=List[GroupResponse])
async def list_groups(current_user: Dict[str, Any] = Depends(get_current_user)):
    return await _list_groups_logic(current_user)


@router.post("/join", response_model=GroupResponse)
async def join_group_by_code(join_in: RoomJoinRequest, current_user: Dict[str, Any] = Depends(get_current_user)):
    return await _join_room_logic(join_in, current_user)


@router.get("/{group_id}", response_model=GroupResponse)
async def get_group(group_id: str, current_user: Dict[str, Any] = Depends(get_current_user)):
    group = await verify_room_membership(group_id, current_user["name"])
    return GroupResponse(**format_doc(group))


@router.get("/{group_id}/expenses", response_model=GroupExpensesSummaryResponse)
async def get_group_expenses(group_id: str, current_user: Dict[str, Any] = Depends(get_current_user)):
    return await _get_group_expenses_logic(group_id, current_user)


@router.get("/{group_id}/debts", response_model=List[DebtItem])
async def get_group_debts(group_id: str, current_user: Dict[str, Any] = Depends(get_current_user)):
    group = await verify_room_membership(group_id, current_user["name"])
    balances = group.get("balances", {})
    return calculate_pairwise_debts(balances)


@router.get("/{group_id}/balances", response_model=RoomBalanceResponse)
async def get_group_balances(group_id: str, current_user: Dict[str, Any] = Depends(get_current_user)):
    return await _get_room_balances_logic(group_id, current_user)


@router.post("/{group_id}/invite")
async def invite_to_group(
    group_id: str, invite_in: RoomInviteRequest, current_user: Dict[str, Any] = Depends(get_current_user)
):
    return await _invite_member_logic(group_id, invite_in, current_user)


# --- /api/rooms and /rooms routes ---
for r in (rooms_api_router, rooms_router):
    r.add_api_route("/", create_group, methods=["POST"], response_model=GroupResponse, status_code=status.HTTP_201_CREATED)
    r.add_api_route("/", list_groups, methods=["GET"], response_model=List[GroupResponse])
    r.add_api_route("/join", join_group_by_code, methods=["POST"], response_model=GroupResponse)
    r.add_api_route("/{group_id}", get_group, methods=["GET"], response_model=GroupResponse)
    r.add_api_route("/{group_id}/expenses", get_group_expenses, methods=["GET"], response_model=GroupExpensesSummaryResponse)
    r.add_api_route("/{group_id}/debts", get_group_debts, methods=["GET"], response_model=List[DebtItem])
    r.add_api_route("/{group_id}/balances", get_group_balances, methods=["GET"], response_model=RoomBalanceResponse)
    r.add_api_route("/{group_id}/invite", invite_to_group, methods=["POST"])
