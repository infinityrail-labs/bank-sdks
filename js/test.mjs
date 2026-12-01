// Run:  node --test sdk/js/test.mjs
// Live tests need a running server:  BANK_BASE=http://127.0.0.1:18080 BANK_TEST_KEY=bk_test_... node --test sdk/js/test.mjs
import assert from "node:assert/strict";
import { createHmac } from "node:crypto";
import test from "node:test";
import { BankClient, BankError, verifyWebhook } from "./bank-client.mjs";

const sign = (secret, t, body) => `t=${t},v1=${createHmac("sha256", secret).update(`${t}.${body}`).digest("hex")}`;

test("webhook signatures: right secret, fresh, untouched body", () => {
  const body = '{"type":"payout.settled"}';
  const header = sign("whsec", 1_000, body);
  assert.equal(verifyWebhook("whsec", header, body, { now: 1_000 }), true);
  assert.equal(verifyWebhook("whsec", header, Buffer.from(body), { now: 1_299 }), true);
  assert.equal(verifyWebhook("whsec", header, body, { now: 1_301 }), false, "replay");
  assert.equal(verifyWebhook("whsec", header, body + " ", { now: 1_000 }), false, "body changed");
  assert.equal(verifyWebhook("other", header, body, { now: 1_000 }), false, "wrong secret");
  for (const bad of ["", "garbage", "t=1000", undefined]) assert.equal(verifyWebhook("whsec", bad, body, { now: 1_000 }), false);
});

test("a signature made by the Python SDK verifies here (same scheme in every language)", () => {
  // python: hmac.new(b"whsec", b"1000." + b'{"a":1}', sha256).hexdigest()
  const expected = createHmac("sha256", "whsec").update('1000.{"a":1}').digest("hex");
  assert.equal(verifyWebhook("whsec", `t=1000,v1=${expected}`, '{"a":1}', { now: 1_000 }), true);
});

const live = process.env.BANK_TEST_KEY ? test : test.skip;

live("live: customers, accounts, payouts, fees, freezing and webhooks against a real server", async () => {
  const bank = new BankClient(process.env.BANK_TEST_KEY, { baseUrl: process.env.BANK_BASE ?? "http://127.0.0.1:8080" });
  const ref = `js-${Date.now()}`;
  const me = await bank.me();
  assert.equal(me.livemode, false);

  const customer = await bank.createCustomer(ref, "Js Tester");
  assert.equal((await bank.createCustomer(ref, "Other")).id, customer.id, "repeatable");
  assert.equal((await bank.findCustomer(ref)).id, customer.id);
  const account = await bank.createAccount(customer.id, "INR", "JS wallet");
  await bank.sandboxFund(account.id, 1_000_000);

  const ok = await bank.createPayout(account.id, 10_000, "upi", { vpa: "a@okbank" }, `${ref}-1`);
  assert.equal(ok.status, "settled");
  const again = await bank.createPayout(account.id, 10_000, "upi", { vpa: "a@okbank" }, `${ref}-1`);
  assert.equal(again.id, ok.id, "same key, same payout");
  const refused = await bank.createPayout(account.id, 10_000, "upi", { vpa: "a@fail" }, `${ref}-2`);
  assert.equal(refused.status, "failed");
  assert.ok((await bank.getAccount(account.id)).balance_minor <= 990_000 && (await bank.getAccount(account.id)).balance_minor >= 989_000, "only the settled payout (and its fee) left");

  await assert.rejects(bank.createPayout(account.id, 99_999_999, "upi", { vpa: "a@okbank" }, `${ref}-big`), (e) => e instanceof BankError && e.status === 400);

  const frozen = await bank.freezeAccount(account.id, "sdk test");
  assert.equal(frozen.status, "frozen");
  await assert.rejects(bank.createPayout(account.id, 1_000, "upi", { vpa: "a@okbank" }, `${ref}-3`), (e) => e.status === 403);
  assert.equal((await bank.unfreezeAccount(account.id)).status, "active");

  const quote = await bank.quoteFee("upi", 50_000);
  assert.ok(["none", "deduct", "invoice"].includes(quote.mode));
  const page = await bank.transactions(account.id, { limit: 2 });
  assert.equal(page.transactions.length, 2);
  assert.ok((await bank.events({ limit: 5 })).length > 0);
  assert.ok((await bank.listAccounts({ limit: 5 })).length > 0);
  await assert.rejects(new BankClient("bk_test_" + "0".repeat(64), { baseUrl: process.env.BANK_BASE ?? "http://127.0.0.1:8080" }).me(), (e) => e.status === 401);
});
