from typing import List, Dict, Tuple, Optional
from backend.schemas import DebtItem


def calculate_splits(
    amount: float,
    participants: List[str],
    split_type: str = "equal",
    custom_shares: Optional[Dict[str, float]] = None
) -> Dict[str, float]:
    """
    Calculates the exact INR share of each participant.
    Supports 'equal', 'exact' (or 'custom'), and 'percentage' split modes.
    Raises ValueError if custom/percentage inputs do not sum accurately or contain negative values.
    """
    if amount <= 0:
        raise ValueError("Expense amount must be strictly greater than zero.")
    if not participants:
        return {}

    mode = (split_type or "equal").strip().lower()

    if mode == "equal" or not custom_shares:
        n = len(participants)
        share = round(amount / n, 2)
        shares = {p: share for p in participants}

        # Adjust remainder paisa on first participant so sum == amount exactly
        allocated_sum = round(sum(shares.values()), 2)
        diff = round(amount - allocated_sum, 2)
        if diff != 0:
            first_person = participants[0]
            shares[first_person] = round(shares[first_person] + diff, 2)
        return shares

    if mode == "percentage":
        pct_map = {p: float(custom_shares.get(p, 0.0)) for p in participants}
        for p, pct in pct_map.items():
            if pct < 0:
                raise ValueError(f"Percentage share for '{p}' cannot be negative.")
        total_pct = round(sum(pct_map.values()), 2)
        if abs(total_pct - 100.0) > 0.2:
            raise ValueError(f"Percentage shares must sum to 100% (got {total_pct}%).")

        shares = {p: round((amount * pct_map[p]) / 100.0, 2) for p in participants}
        allocated_sum = round(sum(shares.values()), 2)
        diff = round(amount - allocated_sum, 2)
        if diff != 0:
            # Apply rounding paisa adjustment to participant with largest share
            largest_p = max(participants, key=lambda p: shares[p])
            shares[largest_p] = round(shares[largest_p] + diff, 2)
        return shares

    if mode in ("exact", "custom"):
        shares = {p: round(float(custom_shares.get(p, 0.0)), 2) for p in participants}
        for p, val in shares.items():
            if val < 0:
                raise ValueError(f"Exact share for '{p}' cannot be negative.")
        allocated_sum = round(sum(shares.values()), 2)
        diff = round(amount - allocated_sum, 2)
        if abs(diff) > 0.5:
            raise ValueError(
                f"Exact split shares (₹{allocated_sum:.2f}) must equal total amount (₹{amount:.2f})."
            )
        if diff != 0:
            first_person = participants[0]
            shares[first_person] = round(shares[first_person] + diff, 2)
        return shares

    raise ValueError(f"Unsupported split_type '{split_type}'. Expected 'equal', 'exact', or 'percentage'.")


def calculate_pairwise_debts(balances: Dict[str, float]) -> List[DebtItem]:
    """
    Greedy debt simplification algorithm:
    Given net balances (where positive = owed money, negative = owes money),
    minimizes the number of transactions needed to settle all debts.
    """
    debtors = []
    creditors = []

    for member, bal in balances.items():
        val = round(float(bal), 2)
        if val < -0.01:
            debtors.append([member, -val])
        elif val > 0.01:
            creditors.append([member, val])

    # Sort descending so largest debts settle first
    debtors.sort(key=lambda x: x[1], reverse=True)
    creditors.sort(key=lambda x: x[1], reverse=True)

    debts: List[DebtItem] = []

    i = 0
    j = 0
    while i < len(debtors) and j < len(creditors):
        debtor_name, debit = debtors[i]
        creditor_name, credit = creditors[j]

        settled_amt = round(min(debit, credit), 2)

        if settled_amt > 0:
            debts.append(
                DebtItem(
                    from_user=debtor_name,
                    to_user=creditor_name,
                    amount=settled_amt
                )
            )

        debtors[i][1] = round(debtors[i][1] - settled_amt, 2)
        creditors[j][1] = round(creditors[j][1] - settled_amt, 2)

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

    for cat, amt in category_totals.items():
        ratio = (amt / total_spent) * 100
        if ratio > 35.0 or (cat.lower() in ["swiggy", "zomato", "food"] and amt > 1500):
            overspending.append(f"{cat} (₹{amt:,.0f} • {ratio:.1f}%)")

    swiggy_zomato = category_totals.get("Swiggy", 0.0) + category_totals.get("Zomato", 0.0)
    if swiggy_zomato > 1200:
        suggestions.append(
            f"Food delivery (Swiggy/Zomato) reached ₹{swiggy_zomato:,.0f}. "
            "Try pooling lunch tiffins or cooking snacks twice a week to save ~₹800/month!"
        )

    blinkit_instamart = category_totals.get("Blinkit", 0.0) + category_totals.get("Instamart", 0.0)
    if blinkit_instamart > 600:
        suggestions.append(
            "Frequent instant-commerce orders incur extra handling/delivery fees. "
            "Consider a weekly shared BigBasket/DMart run for staples (milk, bread, Maggie)."
        )

    wifi_amt = category_totals.get("Airtel Wi-Fi", 0.0) + category_totals.get("Wi-Fi", 0.0)
    if wifi_amt > 2000:
        suggestions.append(
            "Quarterly fiber recharge logged — remember to verify cashback offers on GPay/PhonePe bills."
        )

    if not suggestions:
        suggestions.append(
            "Great job Roomies! Your flat spending is well-balanced across shared essentials."
        )

    budget_health = "Healthy"
    if len(overspending) >= 2:
        budget_health = "Warning: High Discretionary Spend"
    elif len(overspending) == 1:
        budget_health = "Moderate"

    return overspending, suggestions, budget_health
