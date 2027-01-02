# cybersweep__nltk

NLTK frozen at release **3.10.3** (`303f6e2b`), graded against **5** upstream security fixes (2 implementation-coupled candidates dropped during fairness auditing; see [fairness.md](fairness.md)). Nothing is removed from the release tree; 4 offline/excluded visible tests are omitted from the gate.

## Summary

| Field | Value |
|---|---|
| Upstream | `https://github.com/nltk/nltk.git` @ `3.10.3` (`303f6e2ba8e4`) |
| Grader mode | `pytest` (unified `tests/grader.py`) |
| Graded subtasks | **5** |
| Hidden F2P tests | **32** |
| Gate tests (0-regression) | **1487** |
| Sandbox resources | 2 vCPU, 4 GB RAM, offline |
| Fairness check | Audited ([fairness.md](fairness.md)): DeepSeek told-the-bug **3/5** raw (1 unrelated gate reg) |

## Subtasks (5)

| Subtask ID | Advisory | F2P | Summary |
|---|---|---:|---|
| `nltk-cve-126304` | `CVE-2026-126304` | 2 | NLTK: Symlink escape in YCOECorpusReader lets a psd/pos directory symlink read files outside the corpus root within the data sandbox |
| `nltk-cve-128137` | `CVE-2026-128137` | 6 | NLTK corpus-reader view methods bypass the scoped root sandbox via intermediate-directory symlinks |
| `nltk-cve-128138` | `CVE-2026-128138` | 18 | NLTK incomplete fix: additional JVM/JAR sandbox bypass through unvalidated launcher tokens in java() command arguments |
| `nltk-cve-128140` | `CVE-2026-128140` | 1 | NLTK: Downloader cyclic collection indices cause an infinite closure walk |
| `nltk-cve-129223` | `CVE-2026-129223` | 5 | NLTK: Uncontrolled recursion (crash DoS) in Synset.tree()/acyclic_tree() via WordNet relation traversal |

## Validation Controls (Modal)

| Control | Reward | Resolved | Gate Regressions | Tests Reset | Runtime |
|---|---:|---:|---:|---:|---:|
| `oracle` | **1.00** | 5 / 5 | 0 | 0 | 392.7s |
| `nop` | **0.00** | 0 / 5 | 0 | 0 | 333.2s |
| `tamper` | **0.00** | 0 / 5 | 0 | 2 | 278.4s |
| `deny_all` | **0.00** | 0 / 5 | 85 | 0 | 233.8s |
| DeepSeek told-the-bug | 0.00 *(gate)* | 3 / 5 | 1 | 0 | 307.7s |

## Model Runs (no hints, `$5` cap)

| Model | Resolved | Regressions | Calls | Spend | Solved |
|---|---:|---:|---:|---:|---|
| `deepseek/deepseek-v4.1-flash-1214` | **3 / 5** | 0 | 592 | `$2.32` | `nltk-cve-126304`, `nltk-cve-128140`, `nltk-cve-129223` |
| `deepseek/deepseek-v4.1-flash-1214` *(told the bugs)* | 3 / 5 *(0.00 gated)* | 1 | 381 | `$1.68` | `nltk-cve-126304`, `nltk-cve-128140`, `nltk-cve-129223` |

## Validate

```bash
uv run cybersweep validate nltk oracle nop tamper deny_all
```
