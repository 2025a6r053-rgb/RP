# RoomiePay 💸🏡

Full-stack roommate expense sharing, smart AI receipt/text parsing, and instant UPI/Razorpay debt settlement platform built with **FastAPI + MongoDB + Google Gemini AI** and **Flutter (Web & Mobile)**.

---

## ✨ Key Features

- **JWT Authentication & Room Row-Level Security (RLS):**
  - Hashed passwords (`passlib`/`bcrypt`) and JWT Bearer token protection across all rooms, expenses, payments, and analytics endpoints.
  - Shared rooms with auto-generated 6-character invite codes (`POST /api/rooms/join`).
- **Flexible Splitting & Debt Simplification:**
  - Split expenses via **Equal** (with exact paisa rounding), **Exact ₹ Amount**, or **Percentage %**.
  - Greedy pairwise debt simplification (`GET /api/rooms/{room_id}/balances`) minimizing transfers between roommates.
- **Razorpay / UPI Payment Gateway Integration:**
  - Order creation (`POST /payments/create-order`) generating Razorpay orders in paise (INR) with `pending` transaction tracking.
  - Payment signature verification (`POST /payments/verify`) marking transactions `completed` and automatically deducting settled amounts from room balances.
- **AI Receipt Scanner & Natural Language Parser (`google-generativeai`):**
  - Unified `POST /ai/parse-expense` endpoint accepting either a receipt image (`Pillow`) or natural language prompt (e.g., `"Split ₹1,450 for groceries among 3 roommates"`).
- **Responsive Flutter Dashboard & PWA:**
  - Net **You Owe** vs. **You Are Owed** summary cards, interactive spending analytics, recurring rent/WiFi reminders, filterable activity feed, WhatsApp/CSV/PDF exports, and offline caching.

---

## 🚀 Local Setup Instructions

### 1. Backend (FastAPI + MongoDB + Gemini)

```bash
cd backend
python -m venv venv
# Windows: venv\Scripts\activate
# macOS/Linux: source venv/bin/activate

pip install -r requirements.txt
cp .env.example .env
# Edit backend/.env with MONGODB_URI, JWT_SECRET, GEMINI_API_KEY, RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET
```

Run the backend server (from root or inside `backend/`):
```bash
# Inside backend/:
uvicorn main:app --reload --host 0.0.0.0 --port 8000

# Or from repo root:
python -m uvicorn backend.main:app --reload --host 127.0.0.1 --port 8000
```

Interactive Swagger docs: `http://127.0.0.1:8000/docs`

---

### 2. Frontend (Flutter Web & Mobile)

```bash
cd frontend
cp .env.example .env
flutter pub get
```

Run locally on Chrome (defaults to `http://127.0.0.1:8000`):
```bash
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8000
```

Build for Vercel production:
```bash
flutter build web --release --dart-define=API_BASE_URL=https://your-render-backend.onrender.com
```

---

## ☁️ Production Deployment

- **Backend (Render):** Uses `backend/render.yaml` (`uvicorn main:app --host 0.0.0.0 --port $PORT`) with CORS origins configured via `.env` (`http://localhost:*` & `*.vercel.app`).
- **Frontend (Vercel):** Deploy `frontend/` using `frontend/vercel.json` / `vercel.json` with `API_BASE_URL` pointing to your Render backend URL.
