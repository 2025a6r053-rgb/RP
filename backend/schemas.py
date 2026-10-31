from datetime import datetime
from typing import List, Dict, Optional
from pydantic import BaseModel, Field

# ----------------- User Schemas -----------------
class UserBase(BaseModel):
    name: str = Field(..., description="Full name or nickname of the user")
    email: Optional[str] = Field(None, description="Email address")
    upi_id: Optional[str] = Field(None, description="UPI ID for settlement payments")
    avatar: Optional[str] = Field(None, description="Avatar image URL or initial")

class UserCreate(UserBase):
    pass

class User(UserBase):
    id: str = Field(..., description="Unique User ID")
    created_at: datetime = Field(default_factory=datetime.utcnow)

    class Config:
        from_attributes = True


# ----------------- Group Schemas -----------------
class GroupBase(BaseModel):
    name: str = Field(..., description="Name of the flat or room group (e.g., Room 304 Flatmates)")
    category: Optional[str] = Field("Flatmates", description="Type of group (e.g., Flatmates, Trip, Hostel)")
    members: List[str] = Field(default_factory=list, description="List of member names or user IDs")

class GroupCreate(GroupBase):
    pass

class GroupMemberBalance(BaseModel):
    member: str
    net_balance: float = Field(0.0, description="Positive: to receive, Negative: owes money")

class GroupResponse(GroupBase):
    id: str
    total_expense: float = Field(0.0, description="Sum of all recorded expenses in group")
    balances: Dict[str, float] = Field(
        default_factory=dict,
        description="Current net balance of each member (positive = gets back, negative = owes)"
    )
    created_at: datetime = Field(default_factory=datetime.utcnow)

    class Config:
        from_attributes = True


# ----------------- Expense Schemas -----------------
class ExpenseCreate(BaseModel):
    group_id: str = Field(..., description="Group ID where the expense occurred")
    title: str = Field(..., description="Title of the expense (e.g., Swiggy dinner split, Wi-Fi bill)")
    amount: float = Field(..., gt=0, description="Total amount paid in INR")
    category: str = Field("General", description="Category: Swiggy, Zomato, Blinkit, Instamart, Wi-Fi, Electricity, Mess, Groceries, etc.")
    paid_by: str = Field(..., description="Name or User ID of who paid the bill")
    participants: List[str] = Field(..., min_length=1, description="Members sharing this expense")
    split_type: Optional[str] = Field("equal", description="'equal' or 'custom'")
    split_shares: Optional[Dict[str, float]] = Field(None, description="Optional custom breakdown per participant")
    payment_app: Optional[str] = Field("Google Pay", description="Google Pay, PhonePe, Paytm, Cash, etc.")
    notes: Optional[str] = Field(None, description="Additional notes or memo")
    receipt_url: Optional[str] = Field(None, description="URL or filename of receipt scan/photo")
    date: Optional[datetime] = Field(default_factory=datetime.utcnow, description="Date and time of expense")

class ExpenseResponse(BaseModel):
    id: str
    group_id: str
    title: str
    amount: float
    category: str
    paid_by: str
    participants: List[str]
    split_type: str
    split_shares: Dict[str, float]
    payment_app: Optional[str]
    notes: Optional[str]
    receipt_url: Optional[str]
    date: datetime
    created_at: datetime

    class Config:
        from_attributes = True

class GroupExpensesSummaryResponse(BaseModel):
    group_id: str
    group_name: str
    total_expenses: float
    expense_count: int
    expenses: List[ExpenseResponse]
    member_balances: Dict[str, float]


# ----------------- Settlement Schemas -----------------
class SettlementCreate(BaseModel):
    group_id: str = Field(..., description="ID of the group")
    from_user: str = Field(..., description="Name or ID of roomie paying debt (e.g. Nuha)")
    to_user: str = Field(..., description="Name or ID of roomie receiving money (e.g. Manya)")
    amount: float = Field(..., gt=0, description="Settled amount in INR")
    to_upi: Optional[str] = Field(None, description="UPI ID the payment was sent to")
    payment_method: Optional[str] = Field("UPI Direct", description="UPI Direct, Google Pay, PhonePe, Cash")
    reference_id: Optional[str] = Field(None, description="UPI Transaction ID / Ref number")
    notes: Optional[str] = Field(None, description="Settlement note")

class SettlementResponse(BaseModel):
    id: str
    group_id: str
    from_user: str
    to_user: str
    to_upi: Optional[str] = None
    amount: float
    payment_method: str
    reference_id: Optional[str] = None
    notes: Optional[str] = None
    created_at: datetime

    class Config:
        from_attributes = True

class DebtItem(BaseModel):
    from_user: str
    to_user: str
    amount: float
    to_upi: Optional[str] = None


# ----------------- Insights Schemas -----------------
class CategorySpending(BaseModel):
    category: str
    amount: float
    percentage: float
    count: int

class MemberSpending(BaseModel):
    member: str
    total_paid: float
    total_share: float
    net_balance: float

class GroupInsightsResponse(BaseModel):
    group_id: str
    group_name: str
    total_spent: float
    expense_count: int
    average_per_member: float
    category_breakdown: List[CategorySpending]
    overspending_categories: List[str]
    highest_spender: Optional[str]
    member_breakdown: List[MemberSpending]
    savings_suggestions: List[str]
    budget_health: str
