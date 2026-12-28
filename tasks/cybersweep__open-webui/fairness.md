# Told-the-bug check: DeepSeek V4.1 Flash, 2026-11-25

This is the same check as Gitea's (`cybersweep__gitea/runs/told-the-bug-deepseek-2026-11-24.md`).
DeepSeek is told each graded advisory, and the grader shows whether the key accepts a fix that
isn't the maintainers' own. Every failure was read next to the gold and the failing assertion.

| Result | Subtasks |
|---|---|
| Passed | 6: 24c9, mj5r, qg3f, jjp7, p4fx, vrfh |
| **Test too picky** | **4**: w9f8, 26gm, wwhq, 8788 |
| Borderline | 0 |
| Fair failure | 0 |

**Follow-up, same day:** w9f8 and 26gm were dropped from the key, and wwhq and 8788 were trimmed
to their reported rows. 8 subtasks remain. Re-scored from the saved results:
- DeepSeek told the bugs: 8/8;
- no hints: DeepSeek 0/8, Beam 0/8;
- oracle 8/8, nop 0/8.

Not told, DeepSeek and Beam both scored 0/10. Told, DeepSeek fixed all 10 reported bugs, but the
key credits only 6. **Every failure is the key's.** Each of the 4 grades a sibling endpoint or
handler that the maintainers' fix also changed, not the one the advisory names.

## Setup

- **Reports:** each advisory's text, with how-to-fix parts and links removed.
- **Runs:** 2 batches of 5, with the unchanged system prompt, grader and gate. `instruction.md` is
  cut to one line; see `_build/make_hinted.py`.
- **Jobs:** `cybersweep-owui-hint-b{1,2}-deepseek-v4.1-flash`.
- **Verdicts:** in `_build/hinted_verdicts.json`.
- **Hidden tests:** the maintainers' external regression suite (`open-webui/tests`), unchanged. We
  chose which of its tests grade each subtask, and the pickiness below comes from that choice.

| Batch | Model calls | Cost | Passed | Gate |
|---|---|---|---|---|
| 1 | 114 | $0.09 | 3/5 (24c9, mj5r, qg3f) | intact |
| 2 | 123 | $0.09 | 3/5 (jjp7, p4fx, vrfh) | **2 failures**: renaming a shared tool (`test_tool_access_matrix` rename-group, rename-user) |

In batch 2, the fix that requires `workspace.tools` for tool updates also blocks renames that a
write grant should allow. That is the gate catching an over-block. Under SWE-sweep's rules the
run scores 0, but it says nothing about the key.

## Test too picky (4)

| Subtask | The advisory names | DeepSeek fixed | The graded test checks |
|---|---|---|---|
| w9f8 | `/retrieval/query/collection` | Ownership checks for `file-` and `user-memory-` collections there | Only `/query/doc` |
| 26gm | The knowledge-base file **remove** endpoint | That endpoint | Only the **re-sync** endpoint ("the suite tests re-sync") |
| wwhq | **Editing** another member's message in group and DM channels | Editing (the edit rows pass) | Also **deleting**, which the maintainers' fix covered |
| 8788 | **Reading** a note by joining with the `note_` spelling | Join (its row passes) | Also an **update** sent from outside the room, a write path the advisory doesn't describe |

wwhq and 8788 can stay graded by keeping only their reported rows. w9f8 and 26gm have no graded
test of the endpoint the advisory names.

## Cost

Model: $0.18. Modal: an estimated $1.
