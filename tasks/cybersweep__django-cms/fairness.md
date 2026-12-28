# Told-the-bug check: DeepSeek V4.1 Flash, 2026-11-25

This is the same check as Gitea's (`cybersweep__gitea/runs/told-the-bug-deepseek-2026-11-24.md`).
DeepSeek is told each graded bug, and the grader shows whether the key accepts a fix that isn't
the maintainers' own. Every failure was read next to the gold and the failing assertion.

| Result | Subtasks |
|---|---|
| Passed | 11 |
| **Test too picky** | **3**: g52p, mgv8-validate, vwcw (8rrx moved to fair, see above) |
| Borderline | 3: 79vf, cx9c, 7fqg |
| Fair failure | 4: 8qj2, x6qc, 976q, 8rrx |

**Follow-up:** g52p and mgv8-validate were dropped from the key, and vwcw lost its second-line
test. 8rrx was dropped as well, then restored on 2026-11-28 (below). 19 subtasks remain.
Re-scored from the saved results:
- DeepSeek told the bugs: 12/19;
- no hints: DeepSeek 1/19, Beam 1/19;
- oracle 19/19, nop 0/19.

**8rrx, corrected on 2026-11-28:** its test's 404 is django CMS's own convention. The only
refusal in 5.0.7's `cms/views.py` is `Http404`, and the `full_fix_403` validation keeps 8qj2 and
vgxm on the same 404. So DeepSeek's 403 is a convention miss (a fair failure), and 8rrx is graded
again. The tallies below count it as fair.

Not told, DeepSeek, Beam and Opus 5.5 each fixed one bug, each a different one. Told, DeepSeek
fixed about 15 of 21 correctly: the 11 passes plus the 4 rejected ones.

## Setup

- **Reports:** for the 17 subtasks that came from advisories, each advisory's text, with how-to-fix
  parts and links removed. The two `mgv8` subtasks share one report and one batch.
- **The 4 commit-only bugs** (no published advisory) got only the task's own one-line bug
  description (`_build/extra_reports.json`). They had less to go on, and all 4 passed anyway.
- **Runs:** 3 batches (8, 7 and 6 subtasks), with the unchanged system prompt, grader and visible
  suite. `instruction.md` is cut to one line; see `_build/make_hinted.py`.
- **Jobs:** `cybersweep-djcms-hint-b{1,2,3}-deepseek-v4.1-flash`.
- **Verdicts:** in `_build/hinted_verdicts.json`.

| Batch | Model calls | Cost | Passed | Visible suite |
|---|---|---|---|---|
| 1 | 198 | $0.18 | 3/8 (add-translation, page-delete, mgv8-escape) | green, 0 regressions |
| 2 | 223 | $0.18 | 4/7 (group-permissions, 4xfr, fwjf, ppqv) | green, 0 regressions |
| 3 | 177 | $0.14 | 4/6 (url-schemes, 6x92, 8jj7, vgxm) | green, 0 regressions |

## Test too picky (3)

| Subtask | What DeepSeek did | Why the test fails it |
|---|---|---|
| g52p | The same check as the gold, against the parent actually POSTed. | Only the error wording differs, and the test looks for the gold's exact sentence. |
| mgv8-validate | Nothing beyond `-escape`, which already closes the reported XSS (and passed). | 3 tests import `validate_path_segment`, a function only the gold adds. The rest want a second layer: markup refused in every URL segment. |
| vwcw | Superusers removed from a delegated admin's subordinates. 7 of 8 tests pass, including every real attack. | The 8th calls `has_change_permission()` directly: a "second line of defence" in case the queryset is widened again. |

## Borderline (3)

| Subtask | What happened |
|---|---|
| 79vf | Same scoped parent lookup as the gold. The failing test covers a child whose stored parent an earlier exploit left in another placeholder, a case the report doesn't mention. |
| cx9c | The global form no longer offers flags the manager doesn't hold (the reported escalation; its test passes). 8 tests encode a fuller policy: per-site holding, all-sites grants, untouchable existing grants, and the matching Django permission. |
| 7fqg | View check on the page type, and restrictions carried to a new page. The failing test adds a translation to an existing public page from a restricted page type: the same consequence, on a path the report doesn't name. |

## Fair failures (4)

| Subtask | What DeepSeek got wrong |
|---|---|
| 8rrx | It added the view-permission check to the edit and preview endpoints but refused with 403. django CMS answers 404 for anything a user may not see (the only refusal in `cms/views.py`), and the test expects that. First judged picky; corrected on 2026-11-28. |
| 8qj2 | It over-blocked, requiring `cms.use_structure` and change permission, so staff with view permission get 404. Tests that passed before now fail. |
| x6qc | Clipboards became owner-only, superusers included, which breaks a maintainers' test that used to pass. |
| 976q | It broke the page-copy endpoint (responses lose `id` and `status`, and a legitimate copy gets 403), and the restriction rules still fail. |

## Cost

Model: $0.50. Modal: an estimated $1. The task is light (4 CPU), and each batch took 21–27
minutes including grading.
