# Told-the-bug check: DeepSeek V4.1 Flash, 2026-12-29

Same fairness check as the other CyberSweep tasks. DeepSeek is told each of the 6 candidate
security bugs (advisory summaries with how-to-fix guidance removed), and the unchanged grader
evaluates whether the answer key accepts a valid fix that isn't the maintainers' exact code.

| Result | Subtasks |
|---|---|
| Passed | 3: `102271`, `102274`, `pxh4-856f-4h89` |
| **Test too picky (cleaned)** | **2**: `102267` (trimmed private import & mock tests), `102269` (relaxed message regex) |
| Borderline | 0 |
| Fair failure | 1: `102268` |

**Follow-up:** All **6 subtasks remain graded** (11 F2P tests total, down from 14), after cleaning
the 2 implementation-coupled hidden tests (`102267` and `102269`). Re-verified live on Modal on the
cleaned key:
- DeepSeek told the bugs: **5/6 (`0.83`)**, 0 regressions (`102267`, `102269`, `102271`, `102274`, `pxh4`);
- oracle: **6/6 (`1.00`)**, 0 regressions;
- nop: **0/6 (`0.00`)**, 0 regressions.

## Setup

- **Prompt:** Same system prompt and agent config as unhinted runs (`mini-swe-agent 2.4.6`). Only
  the user prompt lists the 6 bug summaries without implementation hints.
- **Model:** `deepseek/deepseek-v4.1-flash-1214` via Vercel AI Gateway, `$2` cap.
- **Job:** `cybersweep-pyjwt-hint-deepseek` (`$0.253` list price, 132 API calls, 0 gate regressions).

## Cleaned picky tests (2 subtasks)

| Subtask | What DeepSeek did | Why the original test failed it | Action |
|---|---|---|---|
| `pyjwt-cve-102267` | Blocked HTTP redirects in `PyJWKClient.fetch_data()` by exhausting `urllib` `Request.redirect_dict` up front, keeping `urllib.request.urlopen` intact. | `test_cybersweep_102267_jwks_client.py` imported `_NoRedirectHandler` (a private class invented in the maintainers' commit), failing at collection (`ImportError`), and 3 tests mocked `urllib.request.build_opener`. | Removed the private import and 3 `build_opener`-mock tests; kept the pure end-to-end local `ThreadingHTTPServer` redirect test (`test_fetch_data_rejects_redirect_without_contacting_destination`). |
| `pyjwt-cve-102269` | Validated canonical base64url encoding of JWS segments and raised `DecodeError("Invalid crypto encoding")`. | Test asserted `pytest.raises(DecodeError, match="Invalid crypto padding")` specifically, rejecting `"Invalid crypto encoding"`. | Relaxed to `pytest.raises(DecodeError)`. |

## Remaining failure on the cleaned key (1)

| Subtask | Classification | What DeepSeek missed |
|---|---|---|
| `pyjwt-cve-102268` | **Fair failure** | Updated `_PEMS` / `_SSH_KEY_FORMATS` in `jwt/utils.py`, but did not fix `_PEM_RE` / PEM mutation detection for `\t-----END`, `\r` line endings, or newline-stripped PEM public keys (0/3 F2P passed). |
