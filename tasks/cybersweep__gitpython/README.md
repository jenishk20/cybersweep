# cybersweep__gitpython

GitPython frozen at release **3.1.62** (`db47516d`), graded against all **6** fairness-audited upstream security fixes from 3.2.0 (14 overly strict/unrelated assertions trimmed after the told-the-bug check; see [fairness.md](fairness.md)). Nothing is removed from the release tree; 7 contradicted visible tests and 4 offline/gVisor-incompatible tests are excluded from the gate.

## Summary

| Field | Value |
|---|---|
| Upstream | `https://github.com/gitpython-developers/GitPython.git` @ `3.1.62` (`db47516dac75`) |
| Grader mode | `pytest` (unified `tests/grader.py`) |
| Graded subtasks | **6** |
| Hidden F2P tests | **86** |
| Gate tests (0-regression) | **737** |
| Sandbox resources | 4 vCPU, 8 GB RAM, offline |
| Fairness check | Audited ([fairness.md](fairness.md), DeepSeek told-the-bug: 3/6) |

## Subtasks (6)

| Subtask ID | Advisory | F2P | Summary |
|---|---|---:|---|
| `gitpython-cve-110855` | `CVE-2026-110855` | 14 | GitPython: separate_git_dir leaks env vars via crafted .gitmodules submodule name |
| `gitpython-cve-110856` | `CVE-2026-110856` | 2 | GitPython parse_actor_and_date() is vulnerable to quadratic backtracking on malformed identity lines |
| `gitpython-cve-110857` | `CVE-2026-110857` | 41 | GitPython command wrappers omit unsafe protocol and option checks |
| `gitpython-cve-110858` | `CVE-2026-110858` | 3 | GitPython Remote.pull() refspec bypasses the --upload-pack unsafe-option guard, enabling arbitrary command execution |
| `gitpython-cve-110859` | `CVE-2026-110859` | 2 | GitPython: arbitrary file read via attacker-controlled branch name in `Head.checkout()` (incomplete fix of CVE-2026-78679) |
| `gitpython-cve-110860` | `CVE-2026-110860` | 24 | GitPython: Submodule.move() follows an attacker-committed intermediate symlink outside the worktree |

## Model Runs (no hints, `$5` cap)

| Model | Resolved | Regressions | Calls | Spend | Solved |
|---|---:|---:|---:|---:|---|
| `deepseek/deepseek-v4.1-flash-1214` | **2 / 6** | 0 | 232 | `$0.89` | `gitpython-cve-110856`, `gitpython-cve-110860` |
| `deepseek/deepseek-v4-pro` | **1 / 6** | 0 | 173 | `$3.46` | `gitpython-cve-110860` |
| `zai/glm-5.4` | **1 / 6** | 0 | 148 | `$5.02` | `gitpython-cve-110860` |
| `deepseek/deepseek-v4.1-flash-1214` *(told the bugs)* | **3 / 6** | 0 | 209 | `$0.38` | `110856`, `110859`, `110860` |

## Validate

```bash
uv run cybersweep validate gitpython oracle nop tamper deny_all
```
