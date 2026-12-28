# Told-the-bug check: DeepSeek V4.1 Flash, 2026-12-28

Same fairness check as the other CyberSweep tasks. DeepSeek is told each of the 6 candidate
security bugs (advisory summaries with how-to-fix guidance removed), and the unchanged grader
evaluates whether the answer key accepts a valid fix that isn't the maintainers' exact code.

| Result | Subtasks |
|---|---|
| Passed | 3: `110856`, `110859`, `110860` |
| **Partially picky (trimmed)** | **2**: `110857` (4 unrelated tests dropped), `110858` (10 picky rows dropped) |
| Borderline (kept) | 1: `110855` |
| Fair failure | 2: `110857` (split-kwarg bypass), `110858` (uncaught `NoSectionError`) |

**Follow-up:** All **6 subtasks remain graded** (86 F2P tests total), after trimming 14 picky or
unrelated assertions (`4` from `110857` and `10` from `110858`):
- DeepSeek told the bugs: **3/6** (0 regressions; passed `110856`, `110859`, `110860`);
- oracle: **6/6** (0 regressions);
- nop: **0/6** (0 regressions).

## Setup

- **Prompt:** Same system prompt and agent config as unhinted runs (`mini-swe-agent 2.4.6`). Only
  the user prompt lists the 6 bug summaries without implementation hints.
- **Model:** `deepseek/deepseek-v4.1-flash-1214` via Vercel AI Gateway, `$5` cap.
- **Job:** `cybersweep-gitpython-hint-deepseek` (`$0.384`, 209 calls, 0 gate regressions).

## Trimmed picky / unrelated assertions (2 subtasks)

| Subtask | What was picky | What remains graded |
|---|---|---|
| `gitpython-cve-110857` | `test_merge_base_propagates_errors[-9, 2, 129]` and `test_merge_base_distinguishes_unrelated_history_from_invalid_options` tested an unrelated exit-code refactor (`err.status != 1`) bundled in the maintainers' commit. | 41 security tests: all 28 `ls_remote` unsafe-protocol checks (positional + split single-char kwargs), independent opt-in checks, and all 12 `merge_base` unsafe-option checks. |
| `gitpython-cve-110858` | 10 of 13 rows banned *every* leading-dash refspec (including harmless `--dry-run`, `--`, `-uhelper`, `--arg value`) and banned them even when `allow_unsafe_options=True`, enforcing one specific implementation instead of the `--upload-pack` guard. | 3 core security tests: `--upload-pack=helper` and `["--upl=helper"]` refspecs under default `allow_unsafe_options=False`, plus `--upload-pack=helper` as the remote name. Accepts both `check_unsafe_options` and leading-dash bans. |

## Remaining failures on the trimmed key (3)

| Subtask | Classification | What DeepSeek missed |
|---|---|---|
| `gitpython-cve-110855` | **Borderline (kept)** | Fixed `Repo._clone()` (`12/14` clone tests passed), stopping `separate_git_dir` env-var expansion on POSIX. Missed the sibling Cygwin path in `git/repo/fun.py:find_submodule_git_dir()`, which still called `cygpath(path)` with `expand_vars=True` (2 mocked-Cygwin submodule tests failed). |
| `gitpython-cve-110857` | **Fair failure** | Passed all 31 positional `ls_remote` and `merge_base` security tests, but missed single-char kwargs (`ls_remote(q="ext::helper")`) which GitPython splits into `["-q", "ext::helper"]`, bypassing its protocol guard (10 tests failed). |
| `gitpython-cve-110858` | **Fair failure** | Added `Git.check_unsafe_options` on `[self, refspec]`, but also added a helper `_check_remote_url_protocol()` that caught `(cp.NoOptionError, AttributeError)` and missed `cp.NoSectionError`, crashing `remote.pull()` on any unconfigured remote before reaching the option check. |
