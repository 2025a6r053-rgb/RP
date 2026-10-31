from typing import Optional, List, Dict, Any
from fastapi import APIRouter, File, UploadFile, Form, HTTPException, status
from pydantic import BaseModel, Field

from backend.services.ai_service import ai_service
from backend.database import get_expenses_collection, get_groups_collection, format_doc
from backend.utils.calculations import calculate_splits
from datetime import datetime

router = APIRouter(prefix="/api/ai", tags=["AI Receipt & Bill Parser"])

class ParsedItem(BaseModel):
    name: str
    price: float
    quantity: int = 1

class ReceiptParseResponse(BaseModel):
    success: bool = True
    item_name: str
    total_amount: float
    category: str
    paid_by: str
    payment_app: str
    date: str
    suggested_participants: List[str]
    per_head: float
    items: List[Dict[str, Any]] = []
    notes: Optional[str] = None
    ai_provider: str
    saved_expense_id: Optional[str] = None

class TextParseRequest(BaseModel):
    text: str = Field(..., description="Natural language expense string")
    group_id: Optional[str] = None

@router.post("/parse-receipt", response_model=ReceiptParseResponse)
async def parse_receipt_image(
    file: UploadFile = File(..., description="Receipt image file (JPG, PNG, WEBP, HEIC)"),
    prompt_hint: Optional[str] = Form(None, description="Optional text context e.g., 'Swiggy order split with Nuha'"),
    group_id: Optional[str] = Form(None, description="Optional group ID to auto-save to MongoDB Atlas"),
    auto_save: bool = Form(False, description="If true, directly creates the expense in MongoDB")
):
    """
    Parse a receipt/bill image using Google Gemini 1.5 Flash Vision.
    Extracts item name, total amount, category, payer, payment method, date, and suggested roomie split list.
    """
    if not file:
        raise HTTPException(status_code=400, detail="No receipt image provided.")

    contents = await file.read()
    if len(contents) == 0:
        raise HTTPException(status_code=400, detail="Uploaded file is empty.")

    # Call AI service
    parsed = await ai_service.parse_receipt_image(
        image_bytes=contents,
        filename=file.filename or "receipt.jpg",
        prompt_hint=prompt_hint
    )

    saved_id = None
    # If auto_save requested and group_id provided, persist to MongoDB Atlas
    if auto_save and group_id and parsed.get("total_amount", 0.0) > 0:
        try:
            groups_col = get_groups_collection()
            expenses_col = get_expenses_collection()
            
            group = await groups_col.find_one({"$or": [{"_id": group_id}, {"id": group_id}]})
            if group:
                amt = float(parsed["total_amount"])
                participants = parsed.get("suggested_participants", ["You (Manya)", "Nuha"])
                shares = calculate_splits(amt, participants)

                # Update group balances
                current_balances = group.get("balances", {})
                payer = parsed.get("paid_by", "You (Manya)")
                
                for p, s in shares.items():
                    current_balances[p] = round(current_balances.get(p, 0.0) - s, 2)
                current_balances[payer] = round(current_balances.get(payer, 0.0) + amt, 2)

                await groups_col.update_one(
                    {"_id": group["_id"]},
                    {"$set": {"balances": current_balances, "total_expense": round(group.get("total_expense", 0.0) + amt, 2)}}
                )

                # Insert expense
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
        except Exception as e:
            # Don't fail the parse response if auto-save fails
            pass

    return ReceiptParseResponse(
        success=True,
        item_name=parsed.get("item_name", "Bill"),
        total_amount=float(parsed.get("total_amount", 0.0)),
        category=parsed.get("category", "General"),
        paid_by=parsed.get("paid_by", "You (Manya)"),
        payment_app=parsed.get("payment_app", "Google Pay"),
        date=parsed.get("date", datetime.utcnow().strftime("%Y-%m-%d")),
        suggested_participants=parsed.get("suggested_participants", ["You (Manya)", "Nuha", "Harnoor", "Harshita"]),
        per_head=float(parsed.get("per_head", 0.0)),
        items=parsed.get("items", []),
        notes=parsed.get("notes"),
        ai_provider=parsed.get("ai_provider", "Gemini AI"),
        saved_expense_id=saved_id
    )

@router.post("/parse-text", response_model=ReceiptParseResponse)
async def parse_expense_text(request: TextParseRequest):
    """
    Parse a natural language text expense (e.g., '₹450 Swiggy order split with Nuha via GPay')
    using Gemini NLP.
    """
    if not request.text or not request.text.strip():
        raise HTTPException(status_code=400, detail="Text cannot be empty.")

    parsed = await ai_service.parse_text_expense(request.text.strip())

    return ReceiptParseResponse(
        success=True,
        item_name=parsed.get("item_name", "Expense"),
        total_amount=float(parsed.get("total_amount", 0.0)),
        category=parsed.get("category", "General"),
        paid_by=parsed.get("paid_by", "You (Manya)"),
        payment_app=parsed.get("payment_app", "Google Pay"),
        date=parsed.get("date", datetime.utcnow().strftime("%Y-%m-%d")),
        suggested_participants=parsed.get("suggested_participants", ["You (Manya)", "Nuha"]),
        per_head=float(parsed.get("per_head", 0.0)),
        items=parsed.get("items", []),
        notes=parsed.get("notes"),
        ai_provider=parsed.get("ai_provider", "Gemini AI")
    )
