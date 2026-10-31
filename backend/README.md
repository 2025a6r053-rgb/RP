# RoomiePay Backend (FastAPI + MongoDB Atlas)

Complete backend service for RoomiePay: Roommate expense splitting, automated balance tracking, UPI debt settlements, and financial spending insights.

---

## 🚀 Quick Start Guide

### 1. Install Dependencies

Open a terminal in the project root:

```bash
cd backend

# (Recommended) Create and activate a virtual environment
python -m venv venv
# On Windows:
venv\Scripts\activate
# On Linux/macOS:
source venv/bin/activate

# Install requirements
pip install -r requirements.txt
```

### 2. Configure MongoDB Atlas

1. Log in to [MongoDB Atlas](https://cloud.mongodb.com/).
2. Create or select a cluster (e.g., M0 Free Tier).
3. Under **Database Access**, create a database user and copy the password.
4. Under **Network Access**, add `0.0.0.0/0` (allow access from anywhere) or your current IP.
5. In your cluster dashboard, click **Connect** -> **Drivers** -> **Python**.
6. Copy the connection string and update `backend/.env`:

```env
MONGODB_URI=mongodb+srv://<username>:<password>@cluster0.mongodb.net/?retryWrites=true&w=majority&appName=RoomiePayCluster
DATABASE_NAME=roomiepay_db
PORT=8000
HOST=0.0.0.0
CORS_ORIGINS=*
```

### 3. Run FastAPI Server

From the project root:

```bash
python -m uvicorn backend.main:app --reload --port 8000
```
Or from inside the `backend/` folder:
```bash
uvicorn main:app --reload --port 8000
```

- **Interactive Swagger API Docs:** [http://localhost:8000/docs](http://localhost:8000/docs)
- **Redoc Documentation:** [http://localhost:8000/redoc](http://localhost:8000/redoc)
- **Health Check:** [http://localhost:8000/api/health](http://localhost:8000/api/health)

---

## 🛠️ Key Endpoints & API Usage

### 1. Expenses (`/api/expenses`)
- **`POST /api/expenses/`**: Save new expense and automatically rebalance roommate debts.
  ```json
  {
    "group_id": "6720f4c8b394183a9e144a10",
    "title": "Swiggy Dinner Split",
    "amount": 800.0,
    "category": "Swiggy",
    "paid_by": "You (Manya)",
    "participants": ["You (Manya)", "Nuha", "Harnoor", "Harshita"],
    "split_type": "equal",
    "payment_app": "Google Pay",
    "notes": "Late night hostel snacks"
  }
  ```
- **`GET /api/expenses/`**: Filter expenses by `group_id`.
- **`DELETE /api/expenses/{expense_id}`**: Delete expense & reverse member balance deductions.

---

### 2. Groups & Debts (`/api/groups`)
- **`POST /api/groups/`**: Create room or flat group.
  ```json
  {
    "name": "Room 304 Flatmates",
    "category": "Hostel/Flat",
    "members": ["You (Manya)", "Nuha", "Harnoor", "Harshita"]
  }
  ```
- **`GET /api/groups/{group_id}/expenses`**: Fetch all group expenses, count, total sum, and member balances.
- **`GET /api/groups/{group_id}/debts`**: Get simplified pairwise debts (e.g. "Nuha owes Manya ₹400").

---

### 3. Settlements (`/api/settle`)
- **`POST /api/settle/`**: Record settlement payment between roomies (e.g., Manya to Nuha).
  ```json
  {
    "group_id": "6720f4c8b394183a9e144a10",
    "from_user": "Nuha",
    "to_user": "You (Manya)",
    "to_upi": "manya.sharma@oksbi",
    "amount": 400.0,
    "payment_method": "UPI (Google Pay)",
    "notes": "Cleared dinner split debt"
  }
  ```
  *Automatically adjusts balances in MongoDB Atlas: adds ₹400 to Nuha and subtracts ₹400 from Manya.*
- **`GET /api/settle/{group_id}`**: Retrieve settlement history.

---

### 4. Financial Insights & Overspending (`/api/insights`)
- **`GET /api/insights/{group_id}`**: Return overspending categories, top spenders, category percentages, and smart roomie savings tips (e.g., Swiggy/Zomato threshold warnings, grocery pooling, Wi-Fi plan optimizations).

---

### 5. Seed Test Data
- **`POST /api/seed`**: Populates MongoDB with default demo roomies ("You (Manya)", "Nuha", "Harnoor", "Harshita"), sample expenses (Airtel Wi-Fi, Swiggy, Blinkit), and settlement history.
