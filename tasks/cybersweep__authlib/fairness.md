# Told-the-bug check: DeepSeek V4.1 Flash, 2026-12-28

Same fairness check as the other CyberSweep tasks. DeepSeek is told each of the 6 candidate
security bugs (advisory summaries with how-to-fix guidance removed), and the unchanged grader
evaluates whether the answer key accepts a valid fix that isn't the maintainers' exact code.

| Result | Subtasks |
|---|---|
| Passed | 3: `114617`, `114618`, `114619` |
| **Test too picky** | **3**: `114620` (dropped), `96760` (dropped), `114615` (trimmed) |
| Borderline | 0 |
| Fair failure | 0 |

**Follow-up:** `authlib-cve-114620` and `authlib-cve-96760` were dropped from the key, and
`authlib-cve-114615` dropped its pre-imported `key_format="key"` rows (keeping all 9 `raw` and
`jwk` attack rows). **4 subtasks remain** (23 F2P tests). On the cleaned key:
- DeepSeek told the bugs: **4/4** (0 regressions);
- oracle: **4/4** (0 regressions);
- nop: **0/4** (0 regressions).

DeepSeek fixed all 6 reported bugs cleanly with zero gate regressions (`$0.16`, 78 model calls,
10m10s), proving every one of the 3 initial failures was caused by an overly rigid hidden test.

## Setup

- **Prompt:** Same system prompt and agent config as unhinted runs (`mini-swe-agent 2.4.6`). Only
  the user prompt lists the 6 bug summaries without implementation hints.
- **Model:** `deepseek/deepseek-v4.1-flash-1214` via Vercel AI Gateway, `$5` cap.
- **Job:** `cybersweep-authlib-hint-deepseek` (`$0.157`, 78 calls, 0 gate regressions).

## Test too picky (3)

| Subtask | What DeepSeek did | Why the test failed it | Action |
|---|---|---|---|
| `authlib-cve-114620` | Added `validate_request_uri()` SSRF policy in `JWTAuthenticationRequest` and rejected unapproved URIs before fetching. | Test imports `OpenIDJWTAuthenticationRequest`, a brand-new class introduced only in the maintainers' future commit; fails at pytest collection (`ImportError`). | **Dropped** |
| `authlib-cve-96760` | Rejected empty/null `signatures` in `JsonWebSignature.deserialize_json()` with `DecodeError('Invalid "signatures" value')` (matching `Missing "payload" value` in the same method and avoiding a `TypeError` on `None`). | Test asserts `pytest.raises(errors.BadSignatureError)` specifically, rejecting `DecodeError` even though both inherit from `JoseError`. | **Dropped** |
| `authlib-cve-114615` | Rejected PEM/SSH keys containing unsafe markers (including leading whitespace/comments/BOM and JWK dicts) immediately inside `OctKey.import_key()` with the existing message `"This key may not be safe to import"`. All 9 `raw` and `jwk` rows passed. | The 5 `key_format="key"` rows call `OctKey.import_key(key)` *outside* `pytest.raises(...)`, causing stricter fixes that block unsafe keys at import time to crash during test setup before reaching `jwt.decode()`. | **Trimmed** `key_format="key"` rows (9 `raw`/`jwk` rows kept) |

Note: `tests.flask.test_oauth2.test_jwt_authorization_request::test_request_uri_parameter_get`
remains in `ignored` so an unhinted model that still finds and fixes CVE-2026-114620 on its own is
never penalized by the regression gate.
