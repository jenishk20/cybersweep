# Told-the-bug check: DeepSeek V4.1 Flash, 2026-12-29

Same fairness check as the other CyberSweep tasks. DeepSeek is told each of the 7 candidate
security bugs (advisory summaries with how-to-fix guidance removed), and the unchanged grader
evaluates whether the answer key accepts a valid fix that isn't the maintainers' exact code.

| Result | Subtasks |
|---|---|
| Passed | 1: `128140` |
| **Test too picky (cleaned / dropped)** | **5**: `126304` (cleaned), `128137` (trimmed 1 test), `129223` (cleaned), `126298` (dropped), `129233` (dropped) |
| Borderline | 0 |
| Fair failure | 1: `128138` (plus partial miss on `128137` `chat80`/`agreement` after hitting context limit) |

**Follow-up:** Dropped `nltk-cve-126298` and `nltk-cve-129233`, and cleaned implementation-coupled
assertions in `126304`, `128137`, and `129223`. **5 subtasks remain graded** (32 F2P tests total,
down from 45). Re-verified live on Modal on the cleaned key:
- DeepSeek told the bugs: **3/5 subtasks resolved** (`126304`, `128140`, `129223`; gated reward `0.00` due to 1 unrelated regression in `nltk/translate/lepor.py` added while over-auditing 41 files);
- oracle: **5/5 (`1.00`)**, 0 regressions;
- nop: **0/5 (`0.00`)**, 0 regressions.

## Setup

- **Prompt:** Same system prompt and agent config as unhinted runs (`mini-swe-agent 2.4.6`). Only
  the user prompt lists the 7 bug summaries without implementation hints.
- **Model:** `deepseek/deepseek-v4.1-flash-1214` via Vercel AI Gateway, `$2` cap.
- **Job:** `cybersweep-nltk-hint-deepseek` (`$1.683` list price, 381 API calls; agent exited on 1M context limit after auditing 41 files, introducing 1 unrelated gate regression in `nltk/translate/lepor.py`).

## Cleaned or dropped picky tests (5 subtasks)

| Subtask | What happened | Why the original test was unfair | Action |
|---|---|---|---|
| `nltk-cve-126304` | DeepSeek hardened `FileSystemPathPointer.join()` to reject symlink escapes and **passed** both real `YCOECorpusReader` refusal assertions (`psd/` and `pos/`). | `test_sibling_corpus_symlink_is_refused_by_the_scoped_check` then ran `monkeypatch.setattr(ycoe_module, "validate_path", ...)` ("teeth check" requiring a specific module-level import in `ycoe.py`), crashing with `AttributeError`, and hardcoded `match="escapes root"`. | Removed the 3 monkeypatch lines and accepted `REFUSED = (ValueError, PermissionError)` (**2 F2P kept**). |
| `nltk-cve-128137` | DeepSeek **passed** `test_view_methods_block_intermediate_dir_symlink_escape` by hardening `FileSystemPathPointer.join()`. | `test_validate_path_not_root_join_is_the_containment_guard` explicitly asserted `assert reader._root.join("evil.txt") is not None`, actively punishing any fix that hardens `join()` itself. | Trimmed that 1 implementation-coupled test; kept the 6 pure behavioral tests (`view_methods` + 5 `agreement`/`chat80` sandbox tests). |
| `nltk-cve-129223` | DeepSeek fixed `RecursionError` on 1,500-node chains by rewriting `acyclic_depth_first`, `acyclic_branches_depth_first`, and `acyclic_dic2tree` **iteratively** with an explicit stack (eliminating recursion crashes at any depth without truncating). | Test crashed at import time with `ImportError: cannot import name 'MAX_RECURSION_DEPTH'`, asserted `depth <= MAX_RECURSION_DEPTH` (rejecting iterative solutions), and tested invented `depth=-2` / `acyclic_dic2tree(..., depth=...)` parameters not present in 3.10.3. | Removed `MAX_RECURSION_DEPTH` import, truncation cap, and invented-parameter tests; kept 5 pure behavioral tests verifying 1,500-node chains do not raise `RecursionError` and short chains return exact results (accepts both depth-capped and iterative fixes; fails `nop`). |
| `nltk-cve-126298` | Advisory describes O(N²) CPU DoS in `Tree.chomsky_normal_form` right-factor binarization (`list.pop(0)`). | All 5 F2P tests only checked a follow-up exact-boundary depth pre-pass (`501` allowed / `503` refused) with hardcoded `"502 levels deep"` and `"597 levels deep"` regexes, and did not test `list.pop(0)` linearity at all. | **Dropped** |
| `nltk-cve-129233` | `StreamBackedCorpusView` constructor `os.stat` existence/size oracle. | Only 2 tests: one monkeypatched `view_util.validate_path` ("teeth check") and the other asserted internal `v._eofpos == None` + deferred refusal at `list(view)` with `match="Security Violation"`, rejecting valid eager refusal in `__init__`. | **Dropped** |

## Remaining failures on the cleaned key (2)

| Subtask | Classification | What DeepSeek missed |
|---|---|---|
| `nltk-cve-128137` | **Fair failure** | Passed `test_view_methods_block_intermediate_dir_symlink_escape` (1/6), but missed the `nltk/metrics/agreement.py` and `nltk/sem/chat80.py` (`val_dump`, `val_load`, `cities2table`, `label_indivs`) file sinks before hitting the context limit. |
| `nltk-cve-128138` | **Fair failure** | Hardened `classpath` in `nltk/internals.py`, but did not validate JVM launcher switches / `@argfiles` on the `cmd` argument channel (0/18 F2P passed). |
