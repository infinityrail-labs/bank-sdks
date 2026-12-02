# Contributing to bank-sdks

Thank you for helping. This project handles the *shape* of banking software, so we are careful, and we explain things in plain words.
You do not need to know banking to contribute. If something is unclear, that is a bug in our explanation: tell us.

> **Remember the cast.** In our docs, **Ramu** is a customer, **Somu** is a shopkeeper whose computer uses the bank's API, and **Hari** is the bank's clerk.
> When you write documentation or comments, a short Ramu, Somu or Hari example is welcome. See `guides/ramu-somu-hari.md` in the **bank-docs** repo.

## The four repositories
| Repo | What it holds |
|---|---|
| **bank-platform** | the Rust service, migrations, web consoles (`ui/`), operations |
| **bank-app** | the Flutter customer app |
| **bank-sdks** | Python, JavaScript and Dart client libraries |
| **bank-docs** | handbook, tutorials, diagrams, PDFs, screenshots, videos, and the scripts that make them |

## Before you start
1. **Open an issue first** for anything bigger than a small fix, so we agree on the idea before you spend time.
2. **Work on a branch**, never directly on `main`: `git switch -c short-description`.
3. **Small changes are better.** One idea per pull request.

## Our rules for money code (everywhere)
These come from the project's six rules (see `developer/01-big-picture.md` in bank-docs). A pull request that breaks one will be sent back.
1. **Money is a whole number** of the smallest unit (paise, cents). Never a decimal or a floating-point number.
2. **All or nothing.** A money change happens inside one database transaction.
3. **Retrying is safe.** The same idempotency key twice means one result.
4. **Check first, record first.** Staff actions are written to the audit log before they happen.
5. **Test and live are separate worlds.**
6. **Never trust the client.** The app, the SDKs and the consoles only ask; the server checks again.
7. **No secrets in the repository.** Keys, tokens, passwords and `.env` files never go into a commit.

## Writing style (this project is for laymen too)
- Start every file with one plain sentence saying what it is for.
- Prefer plain names and short functions. A long function gets a numbered list in plain words above it.
- Explain the *why* in a comment, not just the *what*.
- Say honestly what is **not** done or **not** verified. Do not claim a feature works if it was not tested.

## Setting up (bank-sdks)
```bash
node --test js/test.mjs            # offline tests (webhook signatures)
cd dart && dart pub get && dart test
python3 -c "import ast; ast.parse(open('python/bank_client.py').read())"
```
Live tests need a running bank-platform server and a **test** key: `BANK_BASE=http://127.0.0.1:8080 BANK_TEST_KEY=bk_test_... node --test js/test.mjs`.

## Rules for the SDKs
- **All three languages stay in step.** A new endpoint is added to Python, JavaScript and Dart together, with the same name in each language's style.
- **No dependencies** beyond the language's standard library (Dart uses `http` and `crypto`).
- Retries only for calls that carry an idempotency key, with growing waits.
- `verify_webhook` must compare in constant time, check the timestamp, and take the **raw** body.
- **Never put an API key in a mobile or web app.** The SDKs are for company servers.

## Commit messages
One short line saying what changed and why (for example `Refuse an MPIN of 123456`), then a blank line and details if needed.
If an AI assistant helped, keep the co-author line it adds.

## Pull requests
1. Describe **what** changed and **why**, in plain words.
2. Say **how you tested it**, and what you did *not* test.
3. Keep the checks green (see above). A red check is a request to fix, not to merge.
4. Update the docs that your change makes wrong (a README, a layer page, the how-to recipes).
5. Be patient and kind in reviews. We assume good intent.

## Experiments
We plan to try experiments (for example post-quantum ideas for the ledger). **Experiments never touch the production path.** Ground rules: `bank-platform/docs/EXPERIMENTS.md`.

## Reporting a security problem
**Do not open a public issue.** Follow [SECURITY.md](SECURITY.md).

## License
By contributing you agree that your contribution is licensed under the [MIT License](LICENSE) of this repository.
