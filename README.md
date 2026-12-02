# bank-sdks

Client libraries for the bank platform API, for companies that integrate it.

| Language | Folder | Needs |
|---|---|---|
| Python | `python/bank_client.py` | nothing (standard library) |
| JavaScript / Node 18+ | `js/bank-client.mjs` | nothing (built-in `fetch`) |
| Dart / Flutter | `dart/lib/bank_client.dart` | `http`, `crypto` |

Each one: create customers and accounts, payouts and collections with idempotency keys, fees and freezing,
events, and **webhook signature verification** (the same scheme in every language).

## The contract
The API is defined by `openapi.yaml` in the **bank-platform** repo. These clients follow it. When the API changes,
the platform tags a release and these libraries are updated and re-versioned to match. Never put an API key in a
mobile or web app: call the platform from your own server.

## Tests
```bash
node --test js/test.mjs                       # offline tests
BANK_BASE=http://127.0.0.1:8080 BANK_TEST_KEY=bk_test_... node --test js/test.mjs   # plus live tests
cd dart && dart test
```
The live tests need a running bank-platform server and a **test** API key.

## License
MIT. See [LICENSE](LICENSE).

## Contributing and security
See [CONTRIBUTING.md](CONTRIBUTING.md) to help, and [SECURITY.md](SECURITY.md) to report a vulnerability privately. License: [MIT](LICENSE).
