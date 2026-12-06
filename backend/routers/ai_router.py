import io
from datetime import datetime
from typing import Optional, List, Dict, Any
from fastapi import APIRouter, Depends, File, UploadFile, Form, HTTPException, Request
from PIL import Image
from pydantic import BaseModel, Field

from backend.services.ai_service import ai_service
from backend.database import get_expenses_collection, get_groups_collection
from backend.utils.calculations import calculate_splits
from backend.utils.security import get_current_user, verify_room_membership

router = APIRouter(prefix="/api/ai", tags=["AI Receipt & Bill Parser"])
alt_router = APIRouter(prefix="/ai", tags=["AI Receipt & Bill Parser"])


class ParsedItem(BaseModel):
    name: str
    price: float
    quantity: int = 1


class ReceiptParseResponse(BaseModel):
    success: bool = True
    title: str
    amount: float
    category: str
    split_type: str = "equal"
    items: List[Dict[str, Any]] = []
    # Compatible aliases for frontend screens
    item_name: str
    total_amount: float
    paid_by: str
    payment_app: str
    date: str
    suggested_participants: List[str]
    per_head: float
    notes: Optional[str] = None
    ai_provider: str
    saved_expense_id: Optional[str] = None


class TextParseRequest(BaseModel):
    text: str = Field(..., description="Natural language expense string")
    group_id: Optional[str] = None


def _build_parse_response(
    parsed: Dict[str, Any], saved_id: Optional[str] = None
) -> ReceiptParseResponse:
    title = str(parsed.get("title") or parsed.get("item_name") or "Expense")
    amount = float(parsed.get("amount", parsed.get("total_amount", 0.0)))
    participants = parsed.get("suggested_participants") or ["You (Manya)", "Nuha", "Harnoor", "Harshita"]
    per_head = float(parsed.get("per_head", round(amount / max(1, len(participants)), 2)))

    return ReceiptParseResponse(
        success=True,
        title=title,
        amount=amount,
        category=str(parsed.get("category") or "General"),
        split_type=str(parsed.get("split_type") or "equal"),
        items=parsed.get("items", []),
        item_name=title,
        total_amount=amount,
        paid_by=str(parsed.get("paid_by") or "You (Manya)"),
        payment_app=str(parsed.get("payment_app") or "Google Pay"),
        date=str(parsed.get("date") or datetime.utcnow().strftime("%Y-%m-%d")),
        suggested_participants=participants,
        per_head=per_head,
        notes=parsed.get("notes"),
        ai_provider=str(parsed.get("ai_provider") or "Gemini AI"),
        saved_expense_id=saved_id,
    )


async def _handle_parse_expense(
    request: Request,
    file: Optional[UploadFile],
    text: Optional[str],
    prompt_hint: Optional[str],
    current_user: Dict[str, Any],
) -> ReceiptParseResponse:
    """
    Unified AI parser supporting either an uploaded receipt image (processed via Pillow)
    or a natural-language text prompt (sent as form field or JSON body).
    """
    parsed: Optional[Dict[str, Any]] = None

    if file is not None and file.filename:
        contents = await file.read()
        if not contents:
            raise HTTPException(status_code=400, detail="Uploaded receipt image is empty.")
        # Validate and normalize image via Pillow
        try:
            with Image.open(io.BytesIO(contents)) as img:
                img.verify()
        except Exception as e:
            raise HTTPException(status_code=400, detail=f"Invalid image file: {e}")

        parsed = await ai_service.parse_receipt_image(
            image_bytes=contents,
            filename=file.filename or "receipt.jpg",
            prompt_hint=prompt_hint or text,
        )
    else:
        raw_text = (text or "").strip()
        if not raw_text and "application/json" in (request.headers.get("content-type") or "").lower():
            try:
                body = await request.json()
                raw_text = str(body.get("text") or body.get("prompt") or "").strip()
            except Exception:
                pass

        if not raw_text:
            raise HTTPException(
                status_code=400,
                detail="Please provide either a receipt image file or a text prompt."
            )

        parsed = await ai_service.parse_text_expense(raw_text)

    return _build_parse_response(parsed)


@router.post("/parse-expense", response_model=ReceiptParseResponse)
async def parse_expense_unified(
    request: Request,
    file: Optional[UploadFile] = File(None, description="Optional receipt image file"),
    text: Optional[str] = Form(None, description="Optional natural language expense text"),
    prompt_hint: Optional[str] = Form(None, description="Optional extra context for image"),
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    """
    Unified AI Expense Parser: accepts either a receipt image (processed via Pillow)
    or a natural language text prompt and returns validated structured expense JSON.
    """
    return await _handle_parse_expense(request, file, text, prompt_hint, current_user)


@alt_router.post("/parse-expense", response_model=ReceiptParseResponse)
async def alt_parse_expense_unified(
    request: Request,
    file: Optional[UploadFile] = File(None, description="Optional receipt image file"),
    text: Optional[str] = Form(None, description="Optional natural language expense text"),
    prompt_hint: Optional[str] = Form(None, description="Optional extra context for image"),
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    return await _handle_parse_expense(request, file, text, prompt_hint, current_user)


@router.post("/parse-receipt", response_model=ReceiptParseResponse)
async def parse_receipt_image(
    file: UploadFile = File(..., description="Receipt image file (JPG, PNG, WEBP, HEIC)"),
    prompt_hint: Optional[str] = Form(None, description="Optional text context e.g., 'Swiggy order split with Nuha'"),
    group_id: Optional[str] = Form(None, description="Optional group ID to auto-save to MongoDB Atlas"),
    auto_save: bool = Form(False, description="If true, directly creates the expense in MongoDB"),
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    """Parse a receipt/bill image using Google Gemini Vision & Pillow validation."""
    if not file:
        raise HTTPException(status_code=400, detail="No receipt image provided.")

    contents = await file.read()
    if len(contents) == 0:
        raise HTTPException(status_code=400, detail="Uploaded file is empty.")

    try:
        with Image.open(io.BytesIO(contents)) as img:
            img.verify()
    except Exception as e:
        raise HTTPException(status_code=400, detail=f"Invalid image file: {e}")

    parsed = await ai_service.parse_receipt_image(
        image_bytes=contents,
        filename=file.filename or "receipt.jpg",
        prompt_hint=prompt_hint
    )

    saved_id = None
    if auto_save and group_id and parsed.get("total_amount", 0.0) > 0:
        try:
            group = await verify_room_membership(group_id, current_user["name"])
            groups_col = get_groups_collection()
            expenses_col = get_expenses_collection()

            amt = float(parsed["total_amount"])
            participants = parsed.get("suggested_participants", ["You (Manya)", "Nuha"])
            shares = calculate_splits(amt, participants)

            current_balances = dict(group.get("balances", {}))
            payer = parsed.get("paid_by", current_user["name"])

            for p, s in shares.items():
                current_balances[p] = round(current_balances.get(p, 0.0) - s, 2)
            current_balances[payer] = round(current_balances.get(payer, 0.0) + amt, 2)

            await groups_col.update_one(
                {"_id": group["_id"]},
                {"$set": {"balances": current_balances, "total_expense": round(group.get("total_expense", 0.0) + amt, 2)}}
            )

            now = datetime.utcnow()
            exp_doc = {
                "group_id": str(group["_id"]),
                "title": parsed.get("item_name", "AI Scanned Bill"),
                "amount": amt,
                "category": parsed.get("category", "General"),
                "paid_by": payer,
                "participants": participants,
                "split_type": "equal",
                "split_shares": shares,
                "payment_app": parsed.get("payment_app", "Google Pay"),
                "notes": parsed.get("notes", "Auto-saved via Gemini AI Receipt Parser"),
                "date": now,
                "created_at": now
            }
            res = await expenses_col.insert_one(exp_doc)
            saved_id = str(res.inserted_id)
        except Exception:
            pass

    return _build_parse_response(parsed, saved_id=saved_id)


@router.post("/parse-text", response_model=ReceiptParseResponse)
async def parse_expense_text(
    request: TextParseRequest,
    current_user: Dict[str, Any] = Depends(get_current_user),
):
    """Parse a natural language text expense using Gemini NLP."""
    if not request.text or not request.text.strip():
        raise HTTPException(status_code=400, detail="Text cannot be empty.")

    parsed = await ai_service.parse_text_expense(request.text.strip())
    return _build_parse_response(parsed)
