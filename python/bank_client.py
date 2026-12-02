"""A small client for the bank platform API. Standard library only: copy this one file.

    from bank_client import BankClient, verify_webhook

    bank = BankClient("bk_test_...", base_url="https://api.example.com")
    customer = bank.create_customer("user-42", "Asha Rao")
    account = bank.create_account(customer["id"], "INR")
    bank.sandbox_fund(account["id"], 100_000)            # test mode only
    payout = bank.create_payout(account["id"], 25_000, "upi", {"vpa": "asha@okbank"}, idempotency_key="order-1001")

Retrying is safe: a payout or collection with the same idempotency_key is never made twice.
"""

import hashlib
import hmac
import json
import time
import urllib.error
import urllib.request
import uuid


class BankError(Exception):
    """The API refused a request. `status` is the HTTP status, `message` the reason."""

    def __init__(self, status, message):
        super().__init__(f"{status}: {message}")
        self.status = status
        self.message = message


class BankClient:
    def __init__(self, api_key, base_url="http://127.0.0.1:8080", timeout=30, retries=3):
        self.api_key = api_key
        self.base_url = base_url.rstrip("/")
        self.timeout = timeout
        self.retries = retries

    # ---- plumbing ----

    def _request(self, method, path, body=None, headers=None, retry=False):
        data = None if body is None else json.dumps(body).encode()
        all_headers = {"Authorization": f"Bearer {self.api_key}", "Content-Type": "application/json"}
        all_headers.update(headers or {})
        attempts = self.retries if retry else 1
        for attempt in range(attempts):
            request = urllib.request.Request(self.base_url + path, data=data, method=method, headers=all_headers)
            try:
                with urllib.request.urlopen(request, timeout=self.timeout) as response:
                    raw = response.read()
                    return json.loads(raw) if raw else None
            except urllib.error.HTTPError as error:
                raw = error.read()
                if error.code >= 500 and attempt + 1 < attempts:
                    time.sleep(0.5 * 2**attempt)
                    continue
                try:
                    message = json.loads(raw).get("error", raw.decode())
                except (ValueError, AttributeError):
                    message = raw.decode(errors="replace")
                raise BankError(error.code, message) from None
            except (urllib.error.URLError, TimeoutError):
                if attempt + 1 < attempts:
                    time.sleep(0.5 * 2**attempt)
                    continue
                raise

    def _get(self, path):
        return self._request("GET", path)

    # ---- who am I ----

    def me(self):
        return self._get("/v1/me")

    def webhook_secret(self):
        return self._get("/v1/webhook-secret")["secret"]

    # ---- customers and accounts ----

    def create_customer(self, external_ref, name):
        return self._request("POST", "/v1/customers", {"external_ref": external_ref, "name": name})

    def find_customer(self, external_ref):
        return self._get(f"/v1/customers?external_ref={urllib.request.quote(external_ref, safe='')}")

    def list_customers(self, limit=50, before=None):
        return self._get(f"/v1/customers?limit={limit}" + (f"&before={before}" if before is not None else ""))

    def set_kyc(self, customer_id, status):
        """status: unverified, pending, verified or rejected (rejected freezes the customer's accounts)."""
        return self._request("POST", f"/v1/customers/{customer_id}/kyc", {"status": status})

    def set_customer_limit(self, customer_id, daily_limit_minor):
        """A daily cap across ALL of the customer's accounts of one currency (minor units). None removes it."""
        return self._request("PUT", f"/v1/customers/{customer_id}/limits", {"daily_limit_minor": daily_limit_minor})

    def create_account(self, customer_id, currency, label=None):
        return self._request("POST", f"/v1/customers/{customer_id}/accounts", {"currency": currency, "label": label})

    def get_account(self, account_id):
        return self._get(f"/v1/accounts/{account_id}")

    def list_accounts(self, limit=50, before=None):
        return self._get(f"/v1/accounts?limit={limit}" + (f"&before={before}" if before is not None else ""))

    # ---- account controls ----

    def freeze_account(self, account_id, reason=""):
        return self._request("POST", f"/v1/accounts/{account_id}/freeze", {"reason": reason})

    def unfreeze_account(self, account_id):
        return self._request("POST", f"/v1/accounts/{account_id}/unfreeze", {})

    def set_limits(self, account_id, per_txn_limit_minor=None, daily_limit_minor=None):
        """Limit what can leave an account. None clears a limit."""
        body = {"per_txn_limit_minor": per_txn_limit_minor, "daily_limit_minor": daily_limit_minor}
        return self._request("PUT", f"/v1/accounts/{account_id}/limits", body)

    def close_account(self, account_id):
        return self._request("POST", f"/v1/accounts/{account_id}/close", {})

    def transactions(self, account_id, limit=50, before=None):
        query = f"?limit={limit}" + (f"&before={before}" if before is not None else "")
        return self._get(f"/v1/accounts/{account_id}/transactions{query}")

    def transfer(self, from_account, to_account, amount_minor, idempotency_key=None):
        body = {"from": from_account, "to": to_account, "amount_minor": amount_minor, "idempotency_key": idempotency_key}
        return self._request("POST", "/v1/transfers", body, retry=idempotency_key is not None)

    # ---- money through the rails ----

    def create_payout(self, account_id, amount_minor, rail, destination, idempotency_key=None):
        """Pass your own idempotency_key (e.g. your order id) so that a retry after a crash is safe."""
        key = idempotency_key or str(uuid.uuid4())
        body = {"account_id": account_id, "amount_minor": amount_minor, "rail": rail, "destination": destination}
        return self._request("POST", "/v1/payouts", body, {"Idempotency-Key": key}, retry=True)

    def get_payout(self, payout_id):
        return self._get(f"/v1/payouts/{payout_id}")

    def create_collection(self, account_id, amount_minor, payer_vpa, idempotency_key=None):
        key = idempotency_key or str(uuid.uuid4())
        body = {"account_id": account_id, "amount_minor": amount_minor, "payer_vpa": payer_vpa}
        return self._request("POST", "/v1/collections", body, {"Idempotency-Key": key}, retry=True)

    def get_collection(self, collection_id):
        return self._get(f"/v1/collections/{collection_id}")

    def list_payouts(self, limit=50):
        return self._get(f"/v1/payouts?limit={limit}")

    def list_collections(self, limit=50):
        return self._get(f"/v1/collections?limit={limit}")

    # ---- fees ----

    def fee_schedule(self):
        return self._get("/v1/fees")

    def quote_fee(self, rail, amount_minor):
        return self._get(f"/v1/fees/quote?rail={rail}&amount_minor={amount_minor}")

    def billing(self, from_unix=None, to_unix=None):
        query = "&".join(p for p in [f"from={from_unix}" if from_unix is not None else "", f"to={to_unix}" if to_unix is not None else ""] if p)
        return self._get("/v1/billing" + ("?" + query if query else ""))

    def events(self, limit=50, before=None):
        query = f"?limit={limit}" + (f"&before={before}" if before is not None else "")
        return self._get(f"/v1/events{query}")

    # ---- sandbox (test keys only) ----

    def sandbox_fund(self, account_id, amount_minor):
        return self._request("POST", f"/v1/sandbox/accounts/{account_id}/fund", {"amount_minor": amount_minor})

    def sandbox_finish_payout(self, payout_id, success=True):
        return self._request("POST", f"/v1/sandbox/payouts/{payout_id}/{'settle' if success else 'fail'}")

    def sandbox_finish_collection(self, collection_id, success=True):
        return self._request("POST", f"/v1/sandbox/collections/{collection_id}/{'succeed' if success else 'fail'}")


def verify_webhook(secret, signature_header, raw_body, tolerance=300, now=None):
    """Check a webhook is really from the bank. Call it with the RAW request body (bytes), before parsing.

        if not verify_webhook(secret, request.headers["X-Bank-Signature"], request.body):
            return 400
    """
    now = time.time() if now is None else now
    parts = dict(part.strip().split("=", 1) for part in signature_header.split(",") if "=" in part)
    try:
        timestamp = int(parts["t"])
        signature = parts["v1"]
    except (KeyError, ValueError):
        return False
    if abs(now - timestamp) > tolerance:
        return False
    signed = f"{timestamp}.".encode() + raw_body
    expected = hmac.new(secret.encode(), signed, hashlib.sha256).hexdigest()
    return hmac.compare_digest(expected, signature)
