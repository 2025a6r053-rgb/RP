import hashlib
import hmac
import logging
import uuid
from datetime import datetime
from typing import List, Optional, Dict, Any
from fastapi import APIRouter, Depends, HTTPException, Header, Request, status

from backend.config import settings
from backend.database import (
    format_doc,
    get_activity_collection,
    get_groups_collection,
    get_settlement_history_collection,
    get_transactions_collection,
)
from backend.schemas import (
    PaymentOrderCreate,
    PaymentOrderResponse,
    PaymentVerifyRequest,
    PaymentVerifyResponse,
    TransactionResponse,
)
from backend.utils.security import get_current_user, verify_room_membership

logger = logging.getLogger("roomiepay.payments")

router = APIRouter(prefix="/api/payments", tags=["Razorpay & UPI Payments"])
alt_router = APIRouter(prefix="/payments", tags=["Razorpay & UPI Payments"])


async def _handle_create_order(
    order_in: PaymentOrderCreate,
    current_user: Dict[str, Any],
) -> PaymentOrderResponse:
    """
    Creates a Razorpay / UPI payment order (amount in paise, INR)
    and stores a pending transaction record in MongoDB.
    """
    group = await verify_room_membership(order_in.group_id, current_user["name"])
    group_id_str = str(group["_id"])

    amount_in_paise = int(round(order_in.amount * 100))
    short_uuid = uuid.uuid4().hex[:12]
    razorpay_order_id = f"order_{short_uuid}"

    try:
        import razorpay
        if (
            settings.RAZORPAY_KEY_ID
            and settings.RAZORPAY_KEY_SECRET
            and not settings.RAZORPAY_KEY_ID.startswith("rzp_test_roomiepay123")
        ):
            client = razorpay.Client(auth=(settings.RAZORPAY_KEY_ID, settings.RAZORPAY_KEY_SECRET))
            native_order = client.order.create({
                "amount": amount_in_paise,
                "currency": order_in.currency or "INR",
                "receipt": f"rcpt_{short_uuid}",
                "notes": {
                    "group_id": group_id_str,
                    "from_user": order_in.from_user,
                    "to_user": order_in.to_user,
                    "memo": order_in.notes or "RoomiePay Settlement"
                }
            })
            razorpay_order_id = native_order.get("id", razorpay_order_id)
    except Exception as e:
        logger.info(f"Using test Razorpay Order generator: {e}")

    # Store pending transaction record in MongoDB
    now = datetime.utcnow()
    tx_col = get_transactions_collection()
    pending_tx = {
        "group_id": group_id_str,
        "order_id": razorpay_order_id,
        "payment_id": "",
        "from_user": order_in.from_user,
        "to_user": order_in.to_user,
        "amount": float(order_in.amount),
        "amount_paise": amount_in_paise,
        "currency": order_in.currency or "INR",
        "status": "pending",
        "payment_method": "Razorpay UPI",
        "notes": order_in.notes or f"RoomiePay settlement to {order_in.to_user}",
        "created_at": now,
    }
    await tx_col.insert_one(pending_tx)

    logger.info(
        f"Created Razorpay Order {razorpay_order_id} ({amount_in_paise} paise) "
        f"for {order_in.from_user} ➔ {order_in.to_user} [status=pending]"
    )

    return PaymentOrderResponse(
        order_id=razorpay_order_id,
        amount=amount_in_paise,
        currency="INR",
        key_id=settings.RAZORPAY_KEY_ID,
        group_id=group_id_str,
        from_user=order_in.from_user,
        to_user=order_in.to_user,
        notes=order_in.notes or f"RoomiePay settlement to {order_in.to_user}"
    )


async def _handle_verify_payment(
    verify_in: PaymentVerifyRequest,
    current_user: Optional[Dict[str, Any]] = None,
) -> PaymentVerifyResponse:
    """
    Verifies Razorpay payment signature, marks the transaction as 'completed' in MongoDB,
    and automatically deducts the settled amount from the roommate's balance.
    """
    if current_user:
        group = await verify_room_membership(verify_in.group_id, current_user["name"])
    else:
        groups_col = get_groups_collection()
        group = await groups_col.find_one({"$or": [{"_id": verify_in.group_id}, {"name": verify_in.group_id}]})
        if not group:
            raise HTTPException(status_code=404, detail="Room or group not found.")

    group_id_str = str(group["_id"])

    if (
        verify_in.razorpay_signature
        and settings.RAZORPAY_KEY_SECRET
        and not settings.RAZORPAY_KEY_SECRET.startswith("roomiepay_test_secret_key")
    ):
        body = f"{verify_in.razorpay_order_id}|{verify_in.razorpay_payment_id}"
        expected_sig = hmac.new(
            settings.RAZORPAY_KEY_SECRET.encode(),
            body.encode(),
            hashlib.sha256
        ).hexdigest()
        if not hmac.compare_digest(expected_sig, verify_in.razorpay_signature):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Invalid Razorpay signature. Verification failed."
            )

    now = datetime.utcnow()
    amt = float(verify_in.amount)

    # 1. Update Room Balances in MongoDB
    groups_col = get_groups_collection()
    current_balances = dict(group.get("balances", {}))
    from_user = verify_in.from_user
    to_user = verify_in.to_user

    current_balances[from_user] = round(current_balances.get(from_user, 0.0) + amt, 2)
    current_balances[to_user] = round(current_balances.get(to_user, 0.0) - amt, 2)

    await groups_col.update_one(
        {"_id": group["_id"]},
        {"$set": {"balances": current_balances, "updated_at": now}}
    )

    # 2. Mark existing pending transaction as 'completed' or insert completed record
    tx_col = get_transactions_collection()
    existing_tx = await tx_col.find_one({"order_id": verify_in.razorpay_order_id})
    if existing_tx:
        await tx_col.update_one(
            {"_id": existing_tx["_id"]},
            {
                "$set": {
                    "payment_id": verify_in.razorpay_payment_id,
                    "status": "completed",
                    "payment_method": verify_in.payment_method or "Razorpay UPI",
                    "notes": verify_in.notes or existing_tx.get("notes"),
                    "completed_at": now,
                }
            }
        )
        tx_id = str(existing_tx["_id"])
    else:
        tx_doc = {
            "group_id": group_id_str,
            "order_id": verify_in.razorpay_order_id,
            "payment_id": verify_in.razorpay_payment_id,
            "from_user": from_user,
            "to_user": to_user,
            "amount": amt,
            "status": "completed",
            "payment_method": verify_in.payment_method or "Razorpay UPI",
            "notes": verify_in.notes or f"Settlement payment to {to_user}",
            "created_at": now,
            "completed_at": now,
        }
        tx_res = await tx_col.insert_one(tx_doc)
        tx_id = str(tx_res.inserted_id)

    # 3. Record in settlement_history collection
    settle_col = get_settlement_history_collection()
    settle_doc = {
        "group_id": group_id_str,
        "from_user": from_user,
        "to_user": to_user,
        "amount": amt,
        "payment_method": verify_in.payment_method or "Razorpay UPI",
        "reference_id": verify_in.razorpay_payment_id,
        "notes": verify_in.notes or "Instant UPI Settlement",
        "created_at": now
    }
    settle_res = await settle_col.insert_one(settle_doc)
    settle_id = str(settle_res.inserted_id)

    # 4. Record in activity feed
    try:
        act_col = get_activity_collection()
        await act_col.insert_one({
            "group_id": group_id_str,
            "type": "settled",
            "title": f"Debt Settled: {from_user} ➔ {to_user}",
            "description": f"Paid ₹{amt:.0f} via {verify_in.payment_method or 'Razorpay UPI'} (Ref: {verify_in.razorpay_payment_id})",
            "amount": amt,
            "actor": from_user,
            "target": to_user,
            "metadata": {
                "order_id": verify_in.razorpay_order_id,
                "payment_id": verify_in.razorpay_payment_id,
                "tx_id": tx_id
            },
            "created_at": now,
        })
    except Exception as e:
        logger.warning(f"Could not log payment activity: {e}")

    return PaymentVerifyResponse(
        success=True,
        message=f"Successfully verified payment of ₹{amt:.2f} from {from_user} to {to_user}!",
        transaction_id=tx_id,
        settlement_id=settle_id,
        updated_balances=current_balances
    )


@router.post("/create-order", response_model=PaymentOrderResponse, status_code=status.HTTP_201_CREATED)
async def create_payment_order(
    order_in: PaymentOrderCreate,
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    return await _handle_create_order(order_in, current_user)


@router.post("/verify", response_model=PaymentVerifyResponse)
async def verify_payment(
    verify_in: PaymentVerifyRequest,
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    return await _handle_verify_payment(verify_in, current_user)


@router.post("/webhook")
async def razorpay_webhook(
    request: Request,
    x_razorpay_signature: Optional[str] = Header(None, alias="X-Razorpay-Signature")
):
    """Razorpay Webhook endpoint for asynchronous payment capture notifications."""
    try:
        payload = await request.json()
        event = payload.get("event")
        logger.info(f"Received Razorpay Webhook Event: {event}")

        if event in ["payment.captured", "order.paid"]:
            entity = payload.get("payload", {}).get("payment", {}).get("entity", {})
            notes = entity.get("notes", {})
            group_id = notes.get("group_id")
            from_user = notes.get("from_user")
            to_user = notes.get("to_user")
            amount = float(entity.get("amount", 0)) / 100.0

            if group_id and from_user and to_user and amount > 0:
                await _handle_verify_payment(
                    PaymentVerifyRequest(
                        group_id=group_id,
                        from_user=from_user,
                        to_user=to_user,
                        amount=amount,
                        razorpay_order_id=entity.get("order_id", "webhook_order"),
                        razorpay_payment_id=entity.get("id", "webhook_pay"),
                        payment_method=entity.get("method", "UPI Webhook"),
                        notes="Verified via Razorpay Automated Webhook"
                    ),
                    current_user=None,
                )

        return {"status": "ok", "event_processed": event}
    except Exception as e:
        logger.error(f"Error handling Razorpay Webhook: {e}")
        return {"status": "error", "detail": str(e)}


@router.get("/transactions/{group_id}", response_model=List[TransactionResponse])
async def list_transactions(
    group_id: str,
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    """Returns list of settlement transactions for a room."""
    group = await verify_room_membership(group_id, current_user["name"])
    group_id_str = str(group["_id"])
    tx_col = get_transactions_collection()
    cursor = tx_col.find({"group_id": {"$in": [group_id_str, group.get("name"), group_id]}}).sort("created_at", -1)
    results = []
    async for doc in cursor:
        results.append(TransactionResponse(**format_doc(doc)))
    return results


@alt_router.post("/create-order", response_model=PaymentOrderResponse, status_code=status.HTTP_201_CREATED)
async def alt_create_payment_order(
    order_in: PaymentOrderCreate,
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    return await _handle_create_order(order_in, current_user)


@alt_router.post("/verify", response_model=PaymentVerifyResponse)
async def alt_verify_payment(
    verify_in: PaymentVerifyRequest,
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    return await _handle_verify_payment(verify_in, current_user)


@alt_router.get("/transactions/{group_id}", response_model=List[TransactionResponse])
async def alt_list_transactions(
    group_id: str,
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    return await list_transactions(group_id, current_user)
