# Security policy

## Please read first
This software is **a framework for banking software, not a licensed bank**. **No real bank is connected**: live mode refuses to move money, and only a simulator ("test mode") works. Real UPI, card and bank transfers need a licensed partner bank and their own security review. Treat anything here as **pre-production**.

## Reporting a vulnerability
**Please do not open a public issue or pull request for a security problem.**

Report it **privately**:
1. Open this repository's **Security** tab on GitHub and choose **Report a vulnerability** (a private security advisory), or
2. if that option is missing, contact the maintainers of the **infinityrail-labs** organization directly and ask for a private channel. Do not post details in public.

Please include: what you found, where (file, endpoint or screen), how to reproduce it, and what you think the impact is. A short proof of concept in **test mode** is ideal. Do **not** test against anyone else's data or systems.

## What to expect
We aim to acknowledge a report within **7 days**, to tell you whether we consider it valid within **14 days**, and to fix serious problems before any public discussion. We will credit you if you wish. These are goals, not a guarantee: this is a small project.

## What is in scope
- The Python, JavaScript and Dart clients: webhook signature checking (`verify_webhook`), retries, handling of keys, and anything that could pay twice or leak an API key.

## What is out of scope
- Anything that needs a real bank connection (none exists).
- Social engineering, physical attacks, and denial-of-service by sheer volume.
- Findings that only affect a modified copy of the software.
- Missing hardening on a machine you control (for example your own Docker host).

## Good-faith testing
If you test in good faith, in **test mode**, without reading or changing other people's data, and you report privately, we will not take action against you.

## Supported versions
Only the latest commit on `main` is supported. There are no release branches yet.

## Known limits (already documented, no need to report)
The backend's known limits (TOTP secrets stored as text, the 6-digit MPIN, no password reset, the ledger being tamper-evident rather than a distributed blockchain) are listed in the **bank-platform** repository's `SECURITY.md` and `docs/CUSTOMER_SECURITY.md`.
