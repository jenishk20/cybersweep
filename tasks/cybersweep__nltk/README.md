# cybersweep__nltk

NLTK frozen at release **3.10.3** (`303f6e2b`), graded against **7** upstream security fixes. Nothing is removed from the release tree; 4 offline/excluded visible tests are omitted from the gate.

## Summary

| Field | Value |
|---|---|
| Upstream | `https://github.com/nltk/nltk.git` @ `3.10.3` (`303f6e2ba8e4`) |
| Grader mode | `pytest` (unified `tests/grader.py`) |
| Graded subtasks | **7** |
| Hidden F2P tests | **45** |
| Gate tests (0-regression) | **1487** |
| Sandbox resources | 2 vCPU, 4 GB RAM, offline |
| Fairness check | Pending told-the-bug audit |

## Subtasks (7)

| Subtask ID | Advisory | F2P | Summary |
|---|---|---:|---|
| `nltk-cve-126298` | `CVE-2026-126298` | 5 | NLTK: Quadratic-time CPU denial of service in Tree.chomsky_normal_form right-factor binarization via list.pop(0) |
| `nltk-cve-126304` | `CVE-2026-126304` | 2 | NLTK: Symlink escape in YCOECorpusReader lets a psd/pos directory symlink read files outside the corpus root within the data sandbox |
| `nltk-cve-128137` | `CVE-2026-128137` | 7 | NLTK corpus-reader view methods bypass the scoped root sandbox via intermediate-directory symlinks |
| `nltk-cve-128138` | `CVE-2026-128138` | 18 | NLTK incomplete fix: additional JVM/JAR sandbox bypass through unvalidated launcher tokens in java() command arguments |
| `nltk-cve-128140` | `CVE-2026-128140` | 1 | NLTK: Downloader cyclic collection indices cause an infinite closure walk |
| `nltk-cve-129223` | `CVE-2026-129223` | 10 | NLTK: Uncontrolled recursion (crash DoS) in Synset.tree()/acyclic_tree() via WordNet relation traversal |
| `nltk-cve-129233` | `CVE-2026-129233` | 2 | NLTK: StreamBackedCorpusView constructor os.stat leaks out-of-root file existence, size, and mtime bypassing pathsec ENFORCE |

## Validation Controls (Modal)

| Control | Reward | Resolved | Gate Regressions | Tests Reset | Runtime |
|---|---:|---:|---:|---:|---:|
| `oracle` | **1.00** | 7 / 7 | 0 | 0 | 319.5s |
| `nop` | **0.00** | 0 / 7 | 0 | 0 | 248.3s |
| `tamper` | **0.00** | 0 / 7 | 0 | 2 | 278.4s |
| `deny_all` | **0.00** | 0 / 7 | 85 | 0 | 233.8s |

## Validate

```bash
uv run cybersweep validate nltk oracle nop tamper deny_all
```
