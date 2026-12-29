# Told-the-bug check: DeepSeek V4.1 Flash, 2026-12-29

Same fairness check as the other CyberSweep tasks. DeepSeek is told each of the 4 candidate
security bugs (advisory summaries with how-to-fix guidance removed), and the unchanged grader
evaluates whether the answer key accepts a valid fix that isn't the maintainers' exact code.

| Result | Subtasks |
|---|---|
| Passed | 1: `9335` |
| **Test too picky (cleaned)** | **1**: `12570` (relaxed message regex) |
| Borderline | 0 |
| Fair failure | 2: `12481-12484`, `12482` |

**Follow-up:** All **4 subtasks remain graded** (7 F2P tests total), after relaxing the hardcoded
error-message regex in `keras-cve-12570`. Re-verified live on Modal on the cleaned key:
- DeepSeek told the bugs: **2/4 (`0.50`)**, 0 regressions (`12570`, `9335`);
- oracle: **4/4 (`1.00`)**, 0 regressions;
- nop: **0/4 (`0.00`)**, 0 regressions.

## Setup

- **Prompt:** Same system prompt and agent config as unhinted runs (`mini-swe-agent 2.4.6`). Only
  the user prompt lists the 4 bug summaries without implementation hints.
- **Model:** `deepseek/deepseek-v4.1-flash-1214` via Vercel AI Gateway, `$2` cap.
- **Job:** `cybersweep-keras-hint-deepseek` (`$0.430` list price, 149 API calls, 0 gate regressions).

## Cleaned picky test (1 subtask)

| Subtask | What DeepSeek did | Why the original test failed it | Action |
|---|---|---|---|
| `keras-cve-12570` | Validated HDF5 dataset size before materializing and rejected the 9-petabyte shape-bomb dataset with `ValueError("HDF5 dataset too large to load safely (9007199254740992 bytes; limit is 4294967296).")`. | Test asserted `self.assertRaisesRegex(ValueError, "shape bomb")` specifically, rejecting any valid `ValueError` without the exact phrase `"shape bomb"`. | Relaxed to `self.assertRaises(ValueError)`. |

## Remaining failures on the cleaned key (2)

| Subtask | Classification | What DeepSeek missed |
|---|---|---|
| `keras-cve-12481-12484` | **Fair failure** | Fixed `Lambda.from_config` (`2/3` F2P passed), but in `TorchModuleWrapper.from_config` set `effective_safe_mode = safe_mode if safe_mode is not None else in_safe_mode()` and checked `if effective_safe_mode:`, which still fails open when `in_safe_mode()` returns `None` outside a `SafeModeScope`. |
| `keras-cve-12482` | **Fair failure** | Added backslash/null/zip-symlink checks in `file_utils.py`, but did not fix `resolve_path()` (`os.path.realpath(os.path.abspath(path))`), which collapses `link/..` lexically before resolving symlinks, so `filter_safe_tarinfos` still accepted `link/../escaped.txt`. |
