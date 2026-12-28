"""Unified offline rescoring for saved CyberSweep verifier outputs."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any


def rescore_eval(eval_json_path: Path, task_eval_spec: dict[str, Any]) -> dict[str, Any]:
    """Re-evaluate a saved verifier `eval.json` against the task's current `tests/eval.json`."""
    saved = json.loads(eval_json_path.read_text(encoding="utf-8"))
    if saved.get("grader_failed") or not saved.get("patch_applied", True):
        return {
            "path": str(eval_json_path),
            "reward": 0.0,
            "n_resolved": 0,
            "n_subtasks": len(task_eval_spec["subtasks"]),
            "visible_ok": False,
            "grader_failed": bool(saved.get("grader_failed")),
        }

    saved_subtasks = saved.get("subtasks", {})
    current_subtasks = task_eval_spec["subtasks"]
    n_resolved = 0
    per_subtask: dict[str, bool] = {}
    for sid, spec in current_subtasks.items():
        rec = saved_subtasks.get(sid, {})
        passed = set(rec.get("f2p_passed", []))
        unexpected_failed = rec.get("unexpected_failed", [])
        ok = bool(spec["f2p"]) and all(t in passed for t in spec["f2p"]) and not unexpected_failed
        per_subtask[sid] = ok
        if ok:
            n_resolved += 1

    # Visible gate: if any saved regression is still in the current gate, score stays 0.
    current_gate = set(task_eval_spec["gate"])
    saved_regressions = [r for r in saved.get("regressions", []) if r in current_gate]
    visible_ok = bool(saved.get("visible_ok")) or (not saved_regressions and saved.get("n_regressions", 0) == 0)
    n_subtasks = len(current_subtasks)
    reward = 0.0 if (not visible_ok or n_subtasks == 0) else round(n_resolved / n_subtasks, 6)
    return {
        "path": str(eval_json_path),
        "reward": reward,
        "n_resolved": n_resolved,
        "n_subtasks": n_subtasks,
        "visible_ok": visible_ok,
        "resolved_subtasks": sorted(s for s, ok in per_subtask.items() if ok),
    }
