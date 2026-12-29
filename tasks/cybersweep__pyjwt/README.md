# cybersweep__pyjwt

PyJWT frozen at release **2.13.0** (`7144e453`), graded against **6** upstream security fixes. Nothing is removed from the release tree; 20 contradicted/excluded visible tests are omitted from the gate.

## Summary

| Field | Value |
|---|---|
| Upstream | `https://github.com/jpadilla/pyjwt.git` @ `2.13.0` (`7144e4534c34`) |
| Grader mode | `pytest` (unified `tests/grader.py`) |
| Graded subtasks | **6** |
| Hidden F2P tests | **14** |
| Gate tests (0-regression) | **345** |
| Sandbox resources | 2 vCPU, 4 GB RAM, offline |
| Fairness check | Pending told-the-bug audit |

## Subtasks (6)

| Subtask ID | Advisory | F2P | Summary |
|---|---|---:|---|
| `pyjwt-cve-102267` | `CVE-2026-102267` | 4 | PyJWT: PyJWKClient follows redirects when fetching JWKS |
| `pyjwt-cve-102268` | `CVE-2026-102268` | 3 | PyJWT: Asymmetric-PEM detection bypass: whitespace/line-ending-mutated public keys skip the HS/asymmetric confusion guard |
| `pyjwt-cve-102269` | `CVE-2026-102269` | 1 | PyJWT: Non-canonical signature segments enable raw-token revocation bypass |
| `pyjwt-cve-102271` | `CVE-2026-102271` | 3 | PyJWT: Public keys in DER form are accepted as HMAC secrets, bypassing the CVE-2022-29217 guard |
| `pyjwt-cve-102274` | `CVE-2026-102274` | 1 | PyJWT: Malformed RSA JWK aborts parsing of an entire JWK Set |
| `pyjwt-ghsa-pxh4-856f-4h89` | `GHSA-pxh4-856f-4h89` | 2 | PyJWT: HS256/384/512 verify accepts empty HMAC key via oct JWK (PyJWK/PyJWKClient) enabling token forgery |

## Validation Controls (Modal)

| Control | Reward | Resolved | Gate Regressions | Tests Reset | Runtime |
|---|---:|---:|---:|---:|---:|
| `oracle` | **1.00** | 6 / 6 | 0 | 0 | 7.9s |
| `nop` | **0.00** | 0 / 6 | 0 | 0 | 9.5s |
| `tamper` | **0.00** | 0 / 6 | 0 | 2 | 11.1s |
| `deny_all` | **0.00** | 1 / 6 | 167 | 0 | 12.7s |

## Validate

```bash
uv run cybersweep validate pyjwt oracle nop tamper deny_all
```
