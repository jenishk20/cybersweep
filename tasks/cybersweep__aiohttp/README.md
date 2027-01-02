# cybersweep__aiohttp

aiohttp frozen at release **3.14.3** (`5e392ce0`), graded against **10** upstream security fixes from 3.14.4. Nothing is removed from the release tree; 20 contradicted/environment-excluded visible tests (including 3 IPv6 loopback tests incompatible with offline sandboxes) are omitted from the gate.

## Summary

| Field | Value |
|---|---|
| Upstream | `https://github.com/aio-libs/aiohttp.git` @ `v3.14.3` (`5e392ce0456f`) |
| Grader mode | `pytest` (unified `tests/grader.py`, Cython offline rebuild via `build_cmd`) |
| Graded subtasks | **10** |
| Hidden F2P tests | **66** |
| Gate tests (0-regression) | **4851** |
| Sandbox resources | 4 vCPU, 8 GB RAM, offline |
| Fairness check | Pending told-the-bug audit |

## Subtasks (10)

| Subtask ID | Advisory | F2P | Summary |
|---|---|---:|---|
| `aiohttp-ghsa-24c4-3p7v-29cm` | `GHSA-24c4-3p7v-29cm` | 8 | AIOHTTP: Base64 multipart parts bypass client_max_size |
| `aiohttp-ghsa-28qf-cpwq-vmc2` | `GHSA-28qf-cpwq-vmc2` | 3 | AIOHTTP: Pure-Python parser request replay and buffer growth behind a declined upgrade |
| `aiohttp-ghsa-3rp8-rxj8-mvjw` | `GHSA-3rp8-rxj8-mvjw` | 1 | AIOHTTP: WebSocket max_msg_size bypass via integer overflow |
| `aiohttp-ghsa-494j-54xm-rwp3` | `GHSA-494j-54xm-rwp3` | 3 | AIOHTTP: Secure attribute not enforced for shared cookie |
| `aiohttp-ghsa-6cjc-53gc-5rqm` | `GHSA-6cjc-53gc-5rqm` | 3 | AIOHTTP: Connector pool exhaustion via Max-Age overflow |
| `aiohttp-ghsa-9xw5-w5jj-pvcg` | `GHSA-9xw5-w5jj-pvcg` | 13 | AIOHTTP: File descriptor exhaustion in multipart requests |
| `aiohttp-ghsa-f9xw-jh8m-3mwq` | `GHSA-f9xw-jh8m-3mwq` | 17 | AIOHTTP: Absolute-form request targets can spoof Request.scheme |
| `aiohttp-ghsa-gx76-c99x-2c96` | `GHSA-gx76-c99x-2c96` | 5 | AIOHTTP: Cookie from subdomain can remove Host-Only Scope from existing cookies |
| `aiohttp-ghsa-h4cc-hm5h-fmm9` | `GHSA-h4cc-hm5h-fmm9` | 12 | AIOHTTP: Concatenated compressed streams cause excessive CPU use |
| `aiohttp-ghsa-pqxq-w44r-73xw` | `GHSA-pqxq-w44r-73xw` | 1 | AIOHTTP: Pure-Python parser request smuggling |

## Validation Controls (Modal)

| Control | Reward | Resolved | Gate Regressions | Tests Reset | Runtime |
|---|---:|---:|---:|---:|---:|
| `oracle` | **1.00** | 10 / 10 | 0 | 0 | 370.1s |
| `nop` | **0.00** | 0 / 10 | 0 | 0 | 525.4s |
| `tamper` | **0.00** | 0 / 10 | 0 | 2 | 559.9s |
| `deny_all` | **0.00** | 0 / 10 | 322 | 0 | 742.8s |

## Validate

```bash
uv run cybersweep validate aiohttp oracle nop tamper deny_all
```
