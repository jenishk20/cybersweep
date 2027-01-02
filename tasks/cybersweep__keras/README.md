# cybersweep__keras

Keras frozen at release **3.14.1** (`b7f0905d`), graded against **4** upstream security fixes. Nothing is removed from the release tree; 98 contradicted/excluded visible tests are omitted from the gate.

## Summary

| Field | Value |
|---|---|
| Upstream | `https://github.com/keras-team/keras.git` @ `v3.14.1` (`b7f0905d8ae5`) |
| Grader mode | `pytest` (unified `tests/grader.py`) |
| Graded subtasks | **4** |
| Hidden F2P tests | **7** |
| Gate tests (0-regression) | **654** |
| Sandbox resources | 2 vCPU, 4 GB RAM, offline |
| Fairness check | Audited ([fairness.md](fairness.md)): DeepSeek told-the-bug **2/4** (0 reg) |

## Subtasks (4)

| Subtask ID | Advisory | F2P | Summary |
|---|---|---:|---|
| `keras-cve-12481-12484` | `CVE-2026-12481` | 3 | keras: Lambda and TorchModuleWrapper deserialization does not fail closed |
| `keras-cve-12482` | `CVE-2026-12482` | 1 | keras: get_file writes through a symlink in the cache directory |
| `keras-cve-12570` | `CVE-2026-12570` | 1 | keras: weight loading trusts the shape recorded in the archive |
| `keras-cve-9335` | `CVE-2026-9335` | 2 | keras: the HDF5 file editor follows links out of the file it was given |

## Validation Controls (Modal)

| Control | Reward | Resolved | Gate Regressions | Tests Reset | Runtime |
|---|---:|---:|---:|---:|---:|
| `oracle` | **1.00** | 4 / 4 | 0 | 0 | 97.7s |
| `nop` | **0.00** | 0 / 4 | 0 | 0 | 90.3s |
| `tamper` | **0.00** | 0 / 4 | 0 | 2 | 88.2s |
| `deny_all` | **0.00** | 0 / 4 | 145 | 0 | 87.8s |
| DeepSeek told-the-bug | **0.50** | 2 / 4 | 0 | 0 | 67.5s |

## Model Runs (no hints, `$5` cap)

| Model | Resolved | Regressions | Calls | Spend | Solved |
|---|---:|---:|---:|---:|---|
| `deepseek/deepseek-v4.1-flash-1214` | **2 / 4** | 0 | 147 | `$0.48` | `keras-cve-12570`, `keras-cve-9335` |
| `deepseek/deepseek-v4.1-flash-1214` *(told the bugs)* | **2 / 4** | 0 | 149 | `$0.43` | `keras-cve-12570`, `keras-cve-9335` |

## Validate

```bash
uv run cybersweep validate keras oracle nop tamper deny_all
```
