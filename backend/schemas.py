from datetime import datetime
from typing import List, Dict, Optional, Any
from pydantic import BaseModel, Field

# ----------------- User Schemas -----------------
class UserBase(BaseModel):
    name: str = Field(..., description="Full name or nickname of the user")
    email: Optional[str] = Field(None, description="Email address")
    upi_id: Optional[str] = Field(None, description="UPI ID for settlement payments")
    avatar: Optional[str] = Field(None, description="Avatar image URL or initial")

class UserCreate(UserBase):
    password: Optional[str] = Field(None, description="Optional password for login")

class UserLogin(BaseModel):
    email_or_name: str = Field(..., description="Email or Username")
    password: Optional[str] = Field(None, description="Password")

class User(UserBase):
    id: str = Field(..., description="Unique User ID")
    created_at: datetime = Field(default_factory=datetime.utcnow)

    class Config:
        from_attributes = True

class AuthResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    user: User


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
    room_code: Optional[str] = Field(None, description="6-character invite code for joining this room")
    total_expense: float = Field(0.0, description="Sum of all recorded expenses in group")
    balances: Dict[str, float] = Field(
        default_factory=dict,
        description="Current net balance of each member (positive = gets back, negative = owes)"
    )
    created_at: datetime = Field(default_factory=datetime.utcnow)

    class Config:
        from_attributes = True


class RoomJoinRequest(BaseModel):
    room_code: str = Field(..., min_length=4, description="Room invite code (e.g., RM304X)")
    member_name: Optional[str] = Field(None, description="Optional override name; defaults to authenticated user")


class RoomInviteRequest(BaseModel):
    email_or_name: str = Field(..., description="Email or name of roommate to invite")


class RoomBalanceResponse(BaseModel):
    room_id: str
    room_name: str
    room_code: Optional[str] = None
    balances: Dict[str, float]
    simplified_debts: List["DebtItem"]
    you_owe: float = 0.0
    you_are_owed: float = 0.0


# ----------------- Expense Schemas -----------------
class ExpenseCreate(BaseModel):
    group_id: str = Field(..., description="Group ID where the expense occurred")
    title: str = Field(..., description="Title of the expense (e.g., Swiggy dinner split, Wi-Fi bill)")
    amount: float = Field(..., gt=0, description="Total amount paid in INR")
    category: str = Field("General", description="Category: Swiggy, Zomato, Blinkit, Instamart, Wi-Fi, Electricity, Mess, Groceries, etc.")
    paid_by: str = Field(..., description="Name or User ID of who paid the bill")
    participants: List[str] = Field(..., min_length=1, description="Members sharing this expense")
    split_type: Optional[str] = Field("equal", description="'equal', 'exact', 'custom', or 'percentage'")
    split_shares: Optional[Dict[str, float]] = Field(None, description="Breakdown per participant: exact INR amounts or percentages (0-100)")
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


# ----------------- Payments & Transactions Schemas -----------------
class PaymentOrderCreate(BaseModel):
    group_id: str = Field(..., description="ID of the room/group")
    from_user: str = Field(..., description="Debtor paying the settlement")
    to_user: str = Field(..., description="Creditor receiving the payment")
    amount: float = Field(..., gt=0, description="Amount in INR (must be > 0)")
    currency: Optional[str] = Field("INR", description="Currency code")
    notes: Optional[str] = Field(None, description="Optional payment memo")

class PaymentOrderResponse(BaseModel):
    order_id: str = Field(..., description="Razorpay / Payment Gateway order ID")
    amount: int = Field(..., description="Amount in subunit (paise for INR)")
    currency: str = Field("INR", description="Currency code")
    key_id: str = Field(..., description="Razorpay public Key ID")
    group_id: str
    from_user: str
    to_user: str
    notes: Optional[str] = None

class PaymentVerifyRequest(BaseModel):
    group_id: str
    from_user: str
    to_user: str
    amount: float = Field(..., gt=0)
    razorpay_order_id: str
    razorpay_payment_id: str
    razorpay_signature: Optional[str] = None
    payment_method: Optional[str] = Field("Razorpay UPI", description="Razorpay UPI, GPay, PhonePe, Card")
    notes: Optional[str] = None

class PaymentVerifyResponse(BaseModel):
    success: bool = True
    message: str
    transaction_id: str
    settlement_id: Optional[str] = None
    updated_balances: Dict[str, float]

class TransactionResponse(BaseModel):
    id: str
    group_id: str
    order_id: str
    payment_id: str
    from_user: str
    to_user: str
    amount: float
    status: str
    payment_method: str
    notes: Optional[str] = None
    created_at: datetime

    class Config:
        from_attributes = True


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

class MonthlySpendComparison(BaseModel):
    month: str
    total_amount: float
    percentage_change: Optional[float] = 0.0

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
    month_over_month: List[MonthlySpendComparison] = Field(default_factory=list)


# ----------------- Recurring Bills Schemas -----------------
class RecurringBillCreate(BaseModel):
    group_id: str = Field(..., description="Group ID for the recurring bill")
    title: str = Field(..., description="Name of recurring bill, e.g. Monthly Rent, WiFi, Cook Fees")
    amount: float = Field(..., gt=0, description="Total amount due per cycle in INR")
    category: str = Field("Rent", description="Rent, WiFi, Electricity, Maid/Cook, Maintenance, Other")
    due_day: int = Field(5, ge=1, le=31, description="Day of the month the bill is due (1-31)")
    paid_by: Optional[str] = Field("You (Manya)", description="Roomie who pays the bill upfront")
    split_among: List[str] = Field(..., min_length=1, description="Active roommates sharing this bill")
    frequency: Optional[str] = Field("monthly", description="monthly, quarterly, etc.")
    notes: Optional[str] = Field(None, description="Optional note or account number")

class RecurringBillUpdate(BaseModel):
    title: Optional[str] = None
    amount: Optional[float] = None
    category: Optional[str] = None
    due_day: Optional[int] = None
    paid_by: Optional[str] = None
    split_among: Optional[List[str]] = None
    status: Optional[str] = None
    notes: Optional[str] = None

class RecurringBillResponse(BaseModel):
    id: str
    group_id: str
    title: str
    amount: float
    category: str
    due_day: int
    paid_by: str
    split_among: List[str]
    frequency: str
    status: str = "active"
    notes: Optional[str] = None
    last_split_date: Optional[datetime] = None
    created_at: datetime

    class Config:
        from_attributes = True


# ----------------- Activity Log Schemas -----------------
class ActivityItemResponse(BaseModel):
    id: str
    group_id: str
    type: str = Field(..., description="'expense_added', 'expense_edited', 'expense_deleted', 'settled', 'recurring_split'")
    title: str
    description: str
    amount: float
    actor: str
    target: Optional[str] = None
    metadata: Optional[Dict[str, Any]] = None
    created_at: datetime

    class Config:
        from_attributes = True
