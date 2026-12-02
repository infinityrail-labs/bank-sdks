// A client for the bank platform API. Node 18+ (uses the built-in fetch). One file, no dependencies.
//
//   import { BankClient, verifyWebhook } from "./bank-client.mjs";
//
//   const bank = new BankClient("bk_test_...", { baseUrl: "https://api.example.com" });
//   const customer = await bank.createCustomer("user-42", "Asha Rao");
//   const account = await bank.createAccount(customer.id, "INR");
//   await bank.sandboxFund(account.id, 100_000);                       // test mode only
//   const payout = await bank.createPayout(account.id, 25_000, "upi", { vpa: "asha@okbank" }, "order-1001");
//
// Retrying is safe: a payout or collection with the same idempotency key is never made twice.
// Money is always an integer in the smallest unit (paise): 25000 = INR 250.00.

import { createHmac, randomUUID, timingSafeEqual } from "node:crypto";

export class BankError extends Error {
  constructor(status, message) {
    super(`${status}: ${message}`);
    this.name = "BankError";
    this.status = status;
    this.reason = message;
  }
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

export class BankClient {
  #apiKey;
  #baseUrl;
  #timeoutMs;
  #retries;

  constructor(apiKey, { baseUrl = "http://127.0.0.1:8080", timeoutMs = 30_000, retries = 3 } = {}) {
    this.#apiKey = apiKey;
    this.#baseUrl = baseUrl.replace(/\/+$/, "");
    this.#timeoutMs = timeoutMs;
    this.#retries = retries;
  }

  async #request(method, path, { body, headers = {}, retry = false } = {}) {
    const attempts = retry ? this.#retries : 1;
    for (let attempt = 0; attempt < attempts; attempt++) {
      const last = attempt + 1 >= attempts;
      let response;
      try {
        response = await fetch(this.#baseUrl + path, {
          method,
          headers: { Authorization: `Bearer ${this.#apiKey}`, "Content-Type": "application/json", ...headers },
          body: body === undefined ? undefined : JSON.stringify(body),
          signal: AbortSignal.timeout(this.#timeoutMs),
        });
      } catch (error) {
        if (!last) {
          await sleep(500 * 2 ** attempt);
          continue;
        }
        throw error;
      }
      const text = await response.text();
      let data = null;
      try {
        data = text ? JSON.parse(text) : null;
      } catch {
        data = text;
      }
      if (response.ok) return data;
      if (response.status >= 500 && !last) {
        await sleep(500 * 2 ** attempt);
        continue;
      }
      throw new BankError(response.status, (data && data.error) || text || response.statusText);
    }
  }

  // ---- who am I ----
  me() { return this.#request("GET", "/v1/me"); }
  async webhookSecret() { return (await this.#request("GET", "/v1/webhook-secret")).secret; }

  // ---- customers and accounts ----
  createCustomer(externalRef, name) {
    return this.#request("POST", "/v1/customers", { body: { external_ref: externalRef, name } });
  }
  findCustomer(externalRef) {
    return this.#request("GET", `/v1/customers?external_ref=${encodeURIComponent(externalRef)}`);
  }
  listCustomers({ limit = 50, before } = {}) {
    return this.#request("GET", `/v1/customers?limit=${limit}${before === undefined ? "" : `&before=${before}`}`);
  }
  setKyc(customerId, status) {
    return this.#request("POST", `/v1/customers/${customerId}/kyc`, { body: { status } });
  }
  /** A daily cap across ALL of the customer's accounts of one currency (minor units). null removes it. */
  setCustomerLimit(customerId, dailyLimitMinor) {
    return this.#request("PUT", `/v1/customers/${customerId}/limits`, { body: { daily_limit_minor: dailyLimitMinor } });
  }
  createAccount(customerId, currency, label = null) {
    return this.#request("POST", `/v1/customers/${customerId}/accounts`, { body: { currency, label } });
  }
  getAccount(accountId) { return this.#request("GET", `/v1/accounts/${accountId}`); }
  listAccounts({ limit = 50, before } = {}) {
    return this.#request("GET", `/v1/accounts?limit=${limit}${before === undefined ? "" : `&before=${before}`}`);
  }
  transactions(accountId, { limit = 50, before } = {}) {
    return this.#request("GET", `/v1/accounts/${accountId}/transactions?limit=${limit}${before === undefined ? "" : `&before=${before}`}`);
  }
  transfer(fromAccount, toAccount, amountMinor, idempotencyKey = null) {
    return this.#request("POST", "/v1/transfers", {
      body: { from: fromAccount, to: toAccount, amount_minor: amountMinor, idempotency_key: idempotencyKey },
      retry: idempotencyKey !== null,
    });
  }

  // ---- account controls ----
  freezeAccount(accountId, reason = "") { return this.#request("POST", `/v1/accounts/${accountId}/freeze`, { body: { reason } }); }
  unfreezeAccount(accountId) { return this.#request("POST", `/v1/accounts/${accountId}/unfreeze`, { body: {} }); }
  setLimits(accountId, { perTxnLimitMinor = null, dailyLimitMinor = null } = {}) {
    return this.#request("PUT", `/v1/accounts/${accountId}/limits`, { body: { per_txn_limit_minor: perTxnLimitMinor, daily_limit_minor: dailyLimitMinor } });
  }
  closeAccount(accountId) { return this.#request("POST", `/v1/accounts/${accountId}/close`, { body: {} }); }

  // ---- money through the rails ----
  /** Pass your own idempotencyKey (for example your order id) so a retry after a crash is safe. */
  createPayout(accountId, amountMinor, rail, destination, idempotencyKey = randomUUID()) {
    return this.#request("POST", "/v1/payouts", {
      body: { account_id: accountId, amount_minor: amountMinor, rail, destination },
      headers: { "Idempotency-Key": idempotencyKey },
      retry: true,
    });
  }
  getPayout(payoutId) { return this.#request("GET", `/v1/payouts/${payoutId}`); }
  listPayouts(limit = 50) { return this.#request("GET", `/v1/payouts?limit=${limit}`); }
  createCollection(accountId, amountMinor, payerVpa, idempotencyKey = randomUUID()) {
    return this.#request("POST", "/v1/collections", {
      body: { account_id: accountId, amount_minor: amountMinor, payer_vpa: payerVpa },
      headers: { "Idempotency-Key": idempotencyKey },
      retry: true,
    });
  }
  getCollection(collectionId) { return this.#request("GET", `/v1/collections/${collectionId}`); }
  listCollections(limit = 50) { return this.#request("GET", `/v1/collections?limit=${limit}`); }

  // ---- fees ----
  feeSchedule() { return this.#request("GET", "/v1/fees"); }
  quoteFee(rail, amountMinor) { return this.#request("GET", `/v1/fees/quote?rail=${rail}&amount_minor=${amountMinor}`); }
  billing({ from, to } = {}) {
    const query = [from === undefined ? "" : `from=${from}`, to === undefined ? "" : `to=${to}`].filter(Boolean).join("&");
    return this.#request("GET", `/v1/billing${query ? `?${query}` : ""}`);
  }

  // ---- events ----
  events({ limit = 50, before } = {}) {
    return this.#request("GET", `/v1/events?limit=${limit}${before === undefined ? "" : `&before=${before}`}`);
  }

  // ---- sandbox (test keys only) ----
  sandboxFund(accountId, amountMinor) { return this.#request("POST", `/v1/sandbox/accounts/${accountId}/fund`, { body: { amount_minor: amountMinor } }); }
  sandboxFinishPayout(payoutId, success = true) { return this.#request("POST", `/v1/sandbox/payouts/${payoutId}/${success ? "settle" : "fail"}`, { body: {} }); }
  sandboxFinishCollection(collectionId, success = true) { return this.#request("POST", `/v1/sandbox/collections/${collectionId}/${success ? "succeed" : "fail"}`, { body: {} }); }
}

/**
 * Check that a webhook really is from the bank. Pass the RAW request body (a Buffer or string),
 * before parsing it as JSON:
 *
 *   if (!verifyWebhook(secret, req.headers["x-bank-signature"], rawBody)) return res.sendStatus(400);
 */
export function verifyWebhook(secret, signatureHeader, rawBody, { tolerance = 300, now = Date.now() / 1000 } = {}) {
  const parts = Object.fromEntries(
    String(signatureHeader ?? "")
      .split(",")
      .map((part) => part.trim().split(/=(.*)/s).slice(0, 2))
      .filter((pair) => pair.length === 2),
  );
  const timestamp = Number.parseInt(parts.t, 10);
  const signature = parts.v1;
  if (!Number.isFinite(timestamp) || !signature) return false;
  if (Math.abs(now - timestamp) > tolerance) return false;
  const expected = createHmac("sha256", secret).update(`${timestamp}.`).update(rawBody).digest("hex");
  const a = Buffer.from(expected);
  const b = Buffer.from(signature);
  return a.length === b.length && timingSafeEqual(a, b);
}
