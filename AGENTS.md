# AGENTS.md: bank-sdks

Instructions for any coding agent or contributor (Claude, GPT/Codex, Gemini, Copilot, Cursor, or a person). This file is the single source of truth; `CLAUDE.md`, `GEMINI.md` and `.github/copilot-instructions.md` only point here.

## What this is
Small clients for the bank-platform tenant API in Python (`python/bank_client.py`, standard library only), JavaScript (`js/bank-client.mjs`) and Dart (`dart/lib/bank_client.dart`). The three must behave the same: same method names where the language allows, same idempotency, same webhook-signature check.

## Commands
```bash
node --test js/test.mjs
python -c "import ast; ast.parse(open('python/bank_client.py').read())"
cd dart && dart pub get && dart analyze && dart test
```
Live tests need a running bank-platform and a test key (see README); never point tests at anything but a test-mode server.

## Conventions
- Amounts are integer minor units. Never floats.
- Always send an `Idempotency-Key` on anything that moves money, and reuse it on retry.
- Verify webhook signatures in constant time. Never log API keys.
- A change to one SDK needs the same change (or a written reason) in the other two.

## Ground rules for every contributor, human or AI agent

- **Be honest about limits.** No real bank is connected. Live mode moves no money. Never write or say a feature works, is "production ready", or is "secure" unless it was run and tested. Say what was not verified.
- **Explain for a layman.** Docs and comments use plain words and the three recurring characters: **Ramu** (a customer), **Somu** (a shopkeeper whose company uses the API, a "tenant") and **Hari** (the bank clerk / staff). Define every new word once.
- **No personal details.** This project is published under the organisation name only. Never put a real person's name, email, username, phone number or machine path in code, docs, commits or screenshots. Commits use the repo's configured author; do not change it, and do not add `Co-Authored-By` trailers.
- **No secrets.** Never commit keys, tokens, `.env` files or real customer data. Use `.env.example`.
- **Small, tested changes.** Add or update a test with every behaviour change. Do not skip or weaken tests to make them pass; fix the cause.
- **Ask before anything irreversible or outward-facing:** deleting or recreating repositories, force-pushing, changing branch protection, publishing, sending messages, spending money.
- **Security problems** go to the process in `SECURITY.md`, never into public issues or pull requests.

