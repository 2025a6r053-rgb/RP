# 🚀 RoomiePay Production Deployment Guide

Is guide me RoomiePay ke **FastAPI Backend (MongoDB Atlas + Gemini AI)** aur **Flutter Web Frontend** ko online host karne ka step-by-step tareeqa explain kiya gaya hai, taaki sabhi flatmates (Manya, Nuha, Harnoor, Harshita) phone ya laptop browser se direct live link open kar sakein.

---

## 🏗️ Architecture Overview

```
┌─────────────────────────────────┐       HTTPS / REST       ┌────────────────────────────────┐
│       Flutter Web Client        │  ──────────────────────>  │     FastAPI Backend Server     │
│   (Firebase Hosting / Vercel)   │                           │   (Render / Railway / Deta)    │
└─────────────────────────────────┘                           └────────────────────────────────┘
                                                                               │
                                                                   MongoDB     │     Gemini Vision
                                                                   Protocol    │     API (HTTP)
                                                                               ▼
                                                              ┌────────────────────────────────┐
                                                              │  MongoDB Atlas + Google Gemini  │
                                                              └────────────────────────────────┘
```

---

## 1️⃣ Part 1: Deploy FastAPI Backend (Render.com)

Render.com provides free web service hosting for FastAPI with automatic HTTPS and continuous deployment from GitHub.

### Step 1: Push Project to GitHub
Agar abhi tak repository GitHub par push nahi ki hai:
```bash
git add .
git commit -m "feat: complete RoomiePay production setup"
git push origin main
```

### Step 2: Create Web Service on Render
1. [Render.com](https://render.com) par free account banayein ya login karein.
2. Dashboard par click karein: **New +** -> **Web Service**.
3. Apna GitHub repository connect karein (`RoomiePay`).
4. Configure karein:
   - **Name:** `roomiepay-backend`
   - **Region:** Singapore / Frankfurt / Oregon (nearest)
   - **Branch:** `main`
   - **Root Directory:** `backend` (ya blank agar root se build kar rahe hain)
   - **Environment:** `Python 3`
   - **Build Command:** `pip install -r requirements.txt`
   - **Start Command:** `uvicorn main:app --host 0.0.0.0 --port $PORT`
   - *(Ya Docker select karein: `backend/Dockerfile` already provided hai!)*

### Step 3: Add Environment Variables on Render
Render dashboard par **Environment** tab me jaakar ye variables add karein:

| Key | Value / Example |
| :--- | :--- |
| `MONGODB_URI` | `mongodb+srv://<user>:<password>@cluster0.mongodb.net/?retryWrites=true&w=majority` |
| `DATABASE_NAME` | `roomiepay_db` |
| `GEMINI_API_KEY` | *(Aapki Google AI Studio API key)* |
| `CORS_ORIGINS` | `*` |
| `ENVIRONMENT` | `production` |

Click **Deploy**. Render aapko live URL dega:
👉 `https://roomiepay-backend.onrender.com`

Verify karein: browser me `https://roomiepay-backend.onrender.com/api/health` open karne par:
```json
{"status": "healthy", "mongodb_connected": true, ...}
```

---

## 2️⃣ Part 2: Deploy Flutter Web Frontend

Aap **Firebase Hosting** ya **Vercel** dono me se kisi par bhi deploy kar sakti hain.

---

### Option A: Firebase Hosting (Recommended)

#### Step 1: Install Firebase CLI
```powershell
npm install -g firebase-tools
```

#### Step 2: Login to Firebase
```powershell
firebase login
```

#### Step 3: Initialize Firebase in `frontend/`
```powershell
cd frontend
firebase init hosting
```
Prompts ka answer:
- Select project: `Create a new project` ya select existing
- Public directory: `build/web`
- Configure as single-page app: `Yes`
- Set up automatic builds with GitHub: `Yes` (optional)
- Overwrite index.html: `No`

#### Step 4: Build & Deploy
```powershell
# 1. Build Flutter Web with your Render backend URL:
flutter build web --release --dart-define=API_URL=https://roomiepay-backend.onrender.com

# 2. Deploy to Firebase:
firebase deploy --only hosting
```

Deployment complete hone par Firebase aapko live URL provide karega:
👉 `https://roomiepay-app.web.app`

---

### Option B: Vercel (1-Click Deployment)

Vercel provides blazing-fast global edge hosting for the RoomiePay Flutter Web single-page application. Clean SPA rewrites are already configured in [frontend/vercel.json](file:///c:/Users/Manya%20Sharma/Desktop/RoomiePay/frontend/vercel.json) and [vercel.json](file:///c:/Users/Manya%20Sharma/Desktop/RoomiePay/vercel.json).

#### Deployment Workflow:
1. [Vercel.com](https://vercel.com) par login karein.
2. Click **Add New Project** -> Select `RoomiePay` GitHub repo.
3. Configure Project Settings:
   - **Framework Preset:** `Other`
   - **Root Directory:** `frontend`
   - **Build Command:** `bash vercel-build.sh` (ya pre-built folder ke case me `flutter build web --release --dart-define=API_URL=https://roomiepay-backend.onrender.com`)
   - **Output Directory:** `build/web`
4. **Environment Variables on Vercel:**
   | Key | Value |
   | :--- | :--- |
   | `API_URL` | `https://roomiepay-backend.onrender.com` |
5. Click **Deploy**. Vercel will generate your live production URL:
   👉 `https://roomiepay.vercel.app`

---

## 3️⃣ Advanced Features Checklist (Prompts 6–10)

| Feature | Description | Implementation Details |
| :--- | :--- | :--- |
| **Recurring Bills & Rent** | Monthly rent (₹20,000), WiFi (₹1,200), electricity (₹2,400), maid/cook (₹4,000) | Due day tracker, **"Due Soon"** badge, auto-split per roommate, "+ Add Bill" dialog |
| **Receipt Scanning (OCR)** | Instant receipt extraction using Gemini AI Vision | **"Scan Bill"** button inside Add Expense modal pre-fills items, total amount, category & payer |
| **Activity Feed & History** | Audit log of all flat transactions | Tracks added, edited, and settled expenses with relative timestamps & **"Mark as Settled"** button |
| **Export Monthly Summary** | 1-Tap WhatsApp, CSV, & PDF statement | WhatsApp formatted text, direct Excel/CSV download, and printable statement preview |
| **Production Ready** | Responsive UI, loading skeletons & toasts | Mobile friendly down to 320px width, `SkeletonPlaceholder`, `UiFeedbackService`, and Vercel configs |

---

## 4️⃣ Automatic Host Detection (How it Works)

RoomiePay ke [api_service.dart](file:///c:/Users/Manya%20Sharma/Desktop/RoomiePay/frontend/lib/services/api_service.dart) me smart auto-detection configured hai:

- Jab aap local browser par run karti hain (`http://localhost:*`):
  -> API automatically connects to **`http://localhost:8000`**
- Jab phone emulator me test karti hain:
  -> API automatically connects to **`http://10.0.2.2:8000`**
- Jab live Firebase Hosting ya Vercel link open karti hain:
  -> API automatically switches to **`https://roomiepay-backend.onrender.com`**

Flatmates ke saath share karne ke liye simply apna live Firebase ya Vercel URL WhatsApp group me bhej dein! 📱✨
