from typing import List, Dict, Tuple
from backend.schemas import DebtItem, CategorySpending, MemberSpending

def calculate_splits(
    amount: float,
    participants: List[str],
    split_type: str = "equal",
    custom_shares: Dict[str, float] = None
) -> Dict[str, float]:
    """
    Calculates the exact share of each participant.
    """
    if not participants:
        return {}

    if split_type == "equal" or not custom_shares:
        n = len(participants)
        share = round(amount / n, 2)
        shares = {p: share for p in participants}
        
        # Adjust remainder paisa on first participant
        allocated_sum = round(sum(shares.values()), 2)
        diff = round(amount - allocated_sum, 2)
        if diff != 0:
            first_person = participants[0]
            shares[first_person] = round(shares[first_person] + diff, 2)
        return shares
    else:
        # Validate custom shares
        shares = {p: round(custom_shares.get(p, 0.0), 2) for p in participants}
        return shares

def calculate_pairwise_debts(balances: Dict[str, float]) -> List[DebtItem]:
    """
    Greedy debt simplification algorithm:
    Given net balances (where positive = owed money, negative = owes money),
    minimizes the number of transactions needed to settle all debts.
    """
    # Separate into debtors (owes money, balance < 0) and creditors (gets money, balance > 0)
    debtors = []
    creditors = []

    for member, bal in balances.items():
        val = round(bal, 2)
        if val < -0.01:
            debtors.append([member, -val])  # amount they owe as positive
        elif val > 0.01:
            creditors.append([member, val])  # amount they are owed

    debts: List[DebtItem] = []

    i = 0
    j = 0
    while i < len(debtors) and j < len(creditors):
        debtor_name, debit = debtors[i]
        creditor_name, credit = creditors[j]

        settled_amt = min(debit, credit)
        settled_amt = round(settled_amt, 2)

        if settled_amt > 0:
            debts.append(
                DebtItem(
                    from_user=debtor_name,
                    to_user=creditor_name,
                    amount=settled_amt
                )
            )

        debtors[i][1] -= settled_amt
        creditors[j][1] -= settled_amt

        if debtors[i][1] <= 0.01:
            i += 1
        if creditors[j][1] <= 0.01:
            j += 1

    return debts

def generate_savings_insights(
    category_totals: Dict[str, float],
    total_spent: float,
    member_spends: Dict[str, float],
    expense_count: int
) -> Tuple[List[str], List[str], str]:
    """
    Generates overspending flags and smart roomie savings tips.
    """
    overspending: List[str] = []
    suggestions: List[str] = []

    if total_spent <= 0:
        return (
            [],
            ["No expenses recorded yet. Start logging flat expenses to view personalized financial insights!"],
            "Healthy"
        )

    # Check for categories with high spending ratio (> 30% or dominant)
    for cat, amt in category_totals.items():
        percentage = (amt / total_spent) * 100
        cat_lower = cat.lower()

        if percentage >= 35:
            overspending.append(cat)

        if "swiggy" in cat_lower or "zomato" in cat_lower or "food" in cat_lower or "delivery" in cat_lower:
            if percentage >= 25:
                suggestions.append(
                    f"Food delivery ({cat}) is {percentage:.1f}% of your budget (₹{amt:,.2f}). "
                    "Ordering meal combos together or cooking 2-3 nights a week could save your flat ~₹2,500/month."
                )
        elif "blinkit" in cat_lower or "instamart" in cat_lower or "zepto" in cat_lower:
            if amt > 1200 or percentage >= 20:
                suggestions.append(
                    f"Frequent instant grocery runs ({cat}) incur repeat surge/delivery fees. "
                    "Try making a consolidated weekly roomie grocery list to save on delivery fees and bulk discounts."
                )
        elif "wi-fi" in cat_lower or "wifi" in cat_lower or "internet" in cat_lower:
            if amt > 1200:
                suggestions.append(
                    f"Wi-Fi bill is ₹{amt:,.2f}. Check if an annual or quarterly broadband plan offers free OTT or discounted monthly rates."
                )
        elif "electricity" in cat_lower or "power" in cat_lower:
            if percentage >= 20:
                suggestions.append(
                    f"Electricity represents {percentage:.1f}% of room spend. Switching off geysers and ACs during daytime peak tariffs can trim this bill by 15-20%."
                )

    if not suggestions:
        suggestions.append(
            "Expenses look well-balanced across categories! Keep tracking daily roommate splits to stay within your survival budget."
        )

    # Budget health categorization
    if len(overspending) >= 2 or (category_totals.get("Swiggy", 0) + category_totals.get("Zomato", 0)) / total_spent > 0.45:
        budget_health = "Critical Alert (High Food & Delivery Expenses)"
    elif len(overspending) == 1:
        budget_health = "Moderate (Watch dominant category)"
    else:
        budget_health = "Excellent & Balanced"

    return overspending, suggestions, budget_health
