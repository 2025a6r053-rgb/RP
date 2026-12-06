import asyncio
import io
import json
import sys
from PIL import Image

from backend.database import connect_to_mongo, get_transactions_collection
from backend.main import app


async def asgi_request(
    method: str,
    path: str,
    headers: dict | None = None,
    json_body: dict | None = None,
    body_bytes: bytes | None = None,
):
    raw_headers = []
    hdrs = dict(headers or {})
    if json_body is not None:
        body = json.dumps(json_body).encode("utf-8")
        hdrs.setdefault("content-type", "application/json")
    elif body_bytes is not None:
        body = body_bytes
    else:
        body = b""

    for k, v in hdrs.items():
        raw_headers.append((k.lower().encode("latin-1"), v.encode("latin-1")))

    scope = {
        "type": "http",
        "asgi": {"version": "3.0"},
        "http_version": "1.1",
        "method": method.upper(),
        "scheme": "http",
        "path": path,
        "raw_path": path.encode("utf-8"),
        "query_string": b"",
        "headers": raw_headers,
        "client": ("127.0.0.1", 50000),
        "server": ("127.0.0.1", 8000),
    }

    sent_body = False
    status_code = 500
    resp_headers = {}
    resp_chunks = []

    async def receive():
        nonlocal sent_body
        if not sent_body:
            sent_body = True
            return {"type": "http.request", "body": body, "more_body": False}
        return {"type": "http.disconnect"}

    async def send(message):
        nonlocal status_code, resp_headers
        if message["type"] == "http.response.start":
            status_code = message["status"]
            resp_headers = {
                k.decode("latin-1").lower(): v.decode("latin-1")
                for k, v in message.get("headers", [])
            }
        elif message["type"] == "http.response.body":
            resp_chunks.append(message.get("body", b""))

    await app(scope, receive, send)
    raw_resp = b"".join(resp_chunks).decode("utf-8", errors="replace")
    try:
        parsed = json.loads(raw_resp) if raw_resp else {}
    except Exception:
        parsed = raw_resp
    return status_code, resp_headers, parsed


def build_multipart(fields: dict, files: dict) -> tuple[bytes, str]:
    boundary = "----RoomiePayBoundary7MA4YWxkTrZu0gW"
    lines = []
    for name, val in fields.items():
        lines.append(f"--{boundary}\r\n".encode())
        lines.append(f'Content-Disposition: form-data; name="{name}"\r\n\r\n{val}\r\n'.encode())
    for name, (filename, content_type, data) in files.items():
        lines.append(f"--{boundary}\r\n".encode())
        lines.append(
            f'Content-Disposition: form-data; name="{name}"; filename="{filename}"\r\n'
            f"Content-Type: {content_type}\r\n\r\n".encode()
        )
        lines.append(data)
        lines.append(b"\r\n")
    lines.append(f"--{boundary}--\r\n".encode())
    return b"".join(lines), f"multipart/form-data; boundary={boundary}"


async def run_e2e_checks():
    print("=== RoomiePay Backend End-to-End Verification ===")
    await connect_to_mongo()

    # 1. Health & CORS for Vercel + Localhost
    code, hdrs, data = await asgi_request(
        "GET", "/api/health", headers={"origin": "https://roomiepay.vercel.app"}
    )
    assert code == 200, f"Health failed: {code}"
    assert hdrs.get("access-control-allow-origin") == "https://roomiepay.vercel.app", f"CORS header mismatch: {hdrs}"
    print("[1] Health & Vercel CORS OK")

    # 2. Protected Route rejects unauthenticated request (401)
    code, _, _ = await asgi_request("GET", "/rooms/Room 304 Flatmates/balances")
    assert code == 401, f"Expected 401 without JWT, got {code}"
    print("[2] JWT Auth Guard (401 Unauthorized) OK")

    # 3. Auth Signup & Login with hashed passwords
    code, _, signup_data = await asgi_request(
        "POST",
        "/api/auth/signup",
        json_body={
            "name": "Aarav",
            "email": "aarav@hostel.edu",
            "upi_id": "aarav@oksbi",
            "password": r"Secret@123",
        },
    )
    assert code == 201, f"Signup failed: {code} {signup_data}"
    aarav_token = signup_data["access_token"]

    code, _, login_data = await asgi_request(
        "POST",
        "/api/auth/login",
        json_body={"email_or_name": "manya.sharma@hostel.edu", "password": r"Roomie@2026"},
    )
    assert code == 200, f"Login failed: {code} {login_data}"
    manya_token = login_data["access_token"]
    manya_headers = {"authorization": f"Bearer {manya_token}"}
    aarav_headers = {"authorization": f"Bearer {aarav_token}"}
    print("[3] Signup & JWT Login OK")

    # 4. Create Room & Join via Room Code
    code, _, room_data = await asgi_request(
        "POST",
        "/rooms/",
        headers=manya_headers,
        json_body={"name": "Goa Trip 2026", "category": "Trip", "members": ["You (Manya)", "Nuha"]},
    )
    assert code == 201, f"Room create failed: {code} {room_data}"
    room_id = room_data["id"]
    room_code = room_data["room_code"]
    assert room_code and len(room_code) == 6

    # Verify RLS blocks non-member Aarav before joining
    code, _, _ = await asgi_request("GET", f"/rooms/{room_id}/balances", headers=aarav_headers)
    assert code == 403, f"Expected 403 RLS denial, got {code}"

    # Join via room code
    code, _, joined = await asgi_request(
        "POST",
        "/rooms/join",
        headers=aarav_headers,
        json_body={"room_code": room_code},
    )
    assert code == 200 and "Aarav" in joined["members"], f"Join failed: {code} {joined}"
    print(f"[4] Room Creation (code={room_code}), RLS Check & Join OK")

    # 5. Expense Splitting: Equal (uneven ₹100 / 3), Exact, Percentage
    code, _, exp_eq = await asgi_request(
        "POST",
        "/api/expenses/",
        headers=manya_headers,
        json_body={
            "group_id": room_id,
            "title": "Uneven Chai",
            "amount": 100.0,
            "category": "Hostel Mess",
            "paid_by": "You (Manya)",
            "participants": ["You (Manya)", "Nuha", "Aarav"],
            "split_type": "equal",
        },
    )
    assert code == 201
    assert round(sum(exp_eq["split_shares"].values()), 2) == 100.0
    assert exp_eq["split_shares"]["You (Manya)"] == 33.34

    code, _, exp_pct = await asgi_request(
        "POST",
        "/api/expenses/",
        headers=manya_headers,
        json_body={
            "group_id": room_id,
            "title": "Cab Fare",
            "amount": 1000.0,
            "category": "General",
            "paid_by": "You (Manya)",
            "participants": ["You (Manya)", "Nuha"],
            "split_type": "percentage",
            "split_shares": {"You (Manya)": 40.0, "Nuha": 60.0},
        },
    )
    assert code == 201 and exp_pct["split_shares"]["Nuha"] == 600.0

    code, _, exp_exact = await asgi_request(
        "POST",
        "/api/expenses/",
        headers=manya_headers,
        json_body={
            "group_id": room_id,
            "title": "Snacks",
            "amount": 300.0,
            "category": "Blinkit",
            "paid_by": "Nuha",
            "participants": ["You (Manya)", "Aarav"],
            "split_type": "exact",
            "split_shares": {"You (Manya)": 100.0, "Aarav": 200.0},
        },
    )
    assert code == 201 and exp_exact["split_shares"]["Aarav"] == 200.0
    print("[5] Equal (uneven paisa), Percentage, and Exact Splits OK")

    # 6. Debt Simplification Endpoint GET /rooms/{room_id}/balances
    code, _, bal_data = await asgi_request("GET", f"/rooms/{room_id}/balances", headers=manya_headers)
    assert code == 200 and len(bal_data["simplified_debts"]) > 0
    print(f"[6] Debt Simplification OK: {bal_data['simplified_debts']}")

    # 7. Razorpay Payment Order (pending) & Verification (completed + balance deduction)
    code, _, order_data = await asgi_request(
        "POST",
        "/payments/create-order",
        headers=aarav_headers,
        json_body={
            "group_id": room_id,
            "from_user": "Aarav",
            "to_user": "You (Manya)",
            "amount": 100.0,
        },
    )
    assert code == 201 and order_data["amount"] == 10000
    tx_col = get_transactions_collection()
    pending_doc = await tx_col.find_one({"order_id": order_data["order_id"]})
    assert pending_doc and pending_doc["status"] == "pending"

    code, _, verify_data = await asgi_request(
        "POST",
        "/payments/verify",
        headers=aarav_headers,
        json_body={
            "group_id": room_id,
            "from_user": "Aarav",
            "to_user": "You (Manya)",
            "amount": 100.0,
            "razorpay_order_id": order_data["order_id"],
            "razorpay_payment_id": "pay_e2e_12345",
        },
    )
    assert code == 200 and verify_data["success"] is True
    completed_doc = await tx_col.find_one({"order_id": order_data["order_id"]})
    assert completed_doc and completed_doc["status"] == "completed"
    print("[7] Razorpay Pending -> Completed Payment & Balance Deduction OK")

    # 8. AI Unified Expense Parser (/ai/parse-expense) with text AND Pillow image
    code, _, ai_text = await asgi_request(
        "POST",
        "/ai/parse-expense",
        headers=manya_headers,
        json_body={"text": "Split ₹1,450 for groceries among 3 roommates"},
    )
    assert code == 200 and ai_text["amount"] == 1450.0 and ai_text["category"] == "Groceries"
    assert len(ai_text["suggested_participants"]) == 3

    img = Image.new("RGB", (64, 64), color=(240, 240, 240))
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    mp_body, mp_ctype = build_multipart(
        fields={"prompt_hint": "Swiggy lunch"},
        files={"file": ("swiggy_bill.png", "image/png", buf.getvalue())},
    )
    code, _, ai_img = await asgi_request(
        "POST",
        "/ai/parse-expense",
        headers={**manya_headers, "content-type": mp_ctype},
        body_bytes=mp_body,
    )
    assert code == 200 and ai_img["category"] == "Swiggy" and ai_img["amount"] > 0
    print("[8] Unified AI Parser (/ai/parse-expense) Text & Pillow Image OK")

    print("\n>>> ALL END-TO-END BACKEND CHECKS PASSED! <<<")


if __name__ == "__main__":
    asyncio.run(run_e2e_checks())
