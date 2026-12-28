"""Static integrity, anti-cheat, and reproducibility checker (`cybersweep check`)."""

from __future__ import annotations

import filecmp
import json
import os
import re
import tomllib
from pathlib import Path

from cybersweep.grader import diff_touched_files, is_protected_path, validate_patch_bytes
from cybersweep.prompts import TASK_PROMPTS, render_instruction, render_mini_swe_yaml

FORBIDDEN_IN_TESTS = ("shared", "runs", "oracle", "swesweep_eval.json", "base_tests.json.gz")
FORBIDDEN_PROMPT_STRINGS = ("OUF OF BAND", "befor eyou", "hhat", "excpted", ".swesweep_oracle")
FROM_RE = re.compile(r"^FROM\s+(?:--platform=\S+\s+)?(\S+)", re.M)
HUNK_RE = re.compile(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@")


def validate_diff_hunks(text: str) -> str | None:
    """Verify every unified-diff hunk's declared line counts match its body."""
    lines = text.splitlines()
    i = 0
    while i < len(lines):
        m = HUNK_RE.match(lines[i])
        if not m:
            i += 1
            continue
        old_n = int(m.group(2)) if m.group(2) is not None else 1
        new_n = int(m.group(4)) if m.group(4) is not None else 1
        hunk_line = i + 1
        i += 1
        oc = nc = 0
        while i < len(lines) and not lines[i].startswith(("diff --git ", "@@ ", "--- ", "+++ ")):
            line = lines[i]
            if line.startswith("+"):
                nc += 1
            elif line.startswith("-"):
                oc += 1
            elif line.startswith(" "):
                oc += 1
                nc += 1
            elif line.startswith("\\"):
                pass
            else:
                break
            i += 1
        if (oc, nc) != (old_n, new_n):
            return f"hunk at line {hunk_line} declares -{old_n},+{new_n} but has -{oc},+{nc} lines"
    return None


def check_task(task_dir: Path, canonical_grader: bytes) -> list[str]:
    errors: list[str] = []
    name = task_dir.name
    prefix = f"[{name}]"

    def err(msg: str) -> None:
        errors.append(f"{prefix} {msg}")

    # 1. Required files and forbidden bloat
    required = [
        "README.md",
        "task.toml",
        "instruction.md",
        "agent/mini_swe_agent.yaml",
        "environment/Dockerfile",
        "solution/solve.sh",
        "tests/Dockerfile",
        "tests/test.sh",
        "tests/grader.py",
        "tests/eval.json",
        "validation/tamper.patch",
        "validation/deny_all.patch",
        "validation/oracles",
    ]
    for rel in required:
        if not (task_dir / rel).exists():
            err(f"missing required path: {rel}")

    if (task_dir / "_build").exists():
        err("unexpected scratch directory `_build/` still present")

    tests_dir = task_dir / "tests"
    for bad in FORBIDDEN_IN_TESTS:
        if (tests_dir / bad).exists():
            err(f"forbidden leftover in tests/: {bad}")

    # 2. Grader byte-identical to src/cybersweep/grader.py and test.sh executable
    grader_path = tests_dir / "grader.py"
    if grader_path.is_file() and grader_path.read_bytes() != canonical_grader:
        err("tests/grader.py is out of sync with src/cybersweep/grader.py (run `cybersweep sync`)")
    test_sh = tests_dir / "test.sh"
    if test_sh.is_file() and not os.access(test_sh, os.X_OK):
        err("tests/test.sh is not executable")

    # 3. Clean prompts in sync with prompts.py
    if name in TASK_PROMPTS:
        spec = TASK_PROMPTS[name]
        inst = (task_dir / "instruction.md").read_text(encoding="utf-8")
        if inst != render_instruction(spec):
            err("instruction.md is out of sync with prompts.py (run `cybersweep sync`)")
        yml = (task_dir / "agent/mini_swe_agent.yaml").read_text(encoding="utf-8")
        if yml != render_mini_swe_yaml(spec):
            err("agent/mini_swe_agent.yaml is out of sync with prompts.py (run `cybersweep sync`)")
        for bad_s in FORBIDDEN_PROMPT_STRINGS:
            if bad_s in inst or bad_s in yml:
                err(f"forbidden legacy string in prompt: {bad_s!r}")

    # 4. eval.json schema, gate/f2p disjointness, hidden test coverage
    eval_path = tests_dir / "eval.json"
    if not eval_path.is_file():
        return errors
    ev = json.loads(eval_path.read_text(encoding="utf-8"))
    for key in ("schema", "task", "version", "mode", "repo", "gate", "subtasks"):
        if key not in ev:
            err(f"eval.json missing required key: {key}")
            return errors

    gate = ev["gate"]
    subtasks = ev["subtasks"]
    extra_resets = ev.get("reset_paths", [])
    if len(gate) != len(set(gate)):
        err("eval.json gate contains duplicate test ids")
    all_f2p: list[str] = []
    for sid, s in subtasks.items():
        f2p = s.get("f2p", [])
        if not f2p:
            err(f"subtask {sid} has empty f2p list")
        all_f2p.extend(f2p)
        if ev["mode"] == "pytest":
            sp = tests_dir / s.get("patch", "")
            if not sp.is_file() or not sp.read_text(errors="replace").strip():
                err(f"subtask {sid} missing hidden test patch: {s.get('patch')}")
            else:
                for tf in diff_touched_files(sp.read_text(errors="replace")):
                    if not is_protected_path(tf, extra_resets):
                        err(f"hidden test file {tf!r} ({sid}) is NOT covered by grader anti-cheat reset")
        oracle_p = task_dir / "validation" / "oracles" / f"{sid}.patch"
        if not oracle_p.is_file():
            err(f"missing single-gold oracle patch: validation/oracles/{sid}.patch")
        else:
            raw = oracle_p.read_bytes()
            if bad := validate_patch_bytes(raw):
                err(f"oracle {sid}.patch fails patch validation: {bad}")
            for gf in diff_touched_files(raw.decode("utf-8", errors="replace")):
                if is_protected_path(gf, extra_resets):
                    err(f"oracle {sid}.patch edits protected path {gf!r} (would be reverted by grader!)")

    overlap = set(gate) & set(all_f2p)
    if overlap:
        err(f"gate and f2p overlap on {len(overlap)} test(s): {sorted(overlap)[:3]}")

    if ev["mode"] == "go":
        hp = tests_dir / ev.get("hidden_patch", "")
        if not hp.is_file():
            err("missing tests/hidden.patch for go mode")
        else:
            for tf in diff_touched_files(hp.read_text(errors="replace")):
                if not is_protected_path(tf, extra_resets):
                    err(f"hidden.patch file {tf!r} is NOT covered by grader anti-cheat reset")

    if ev["mode"] == "pytest_external":
        if not (tests_dir / "keep_only.py").is_file():
            err("missing tests/keep_only.py for pytest_external mode")

    # 5. solution/solve.sh must be a real patch (no magic oracle marker) and touch no protected paths
    solve_sh = task_dir / "solution/solve.sh"
    if solve_sh.is_file():
        solve_text = solve_sh.read_text(encoding="utf-8", errors="replace")
        if ".swesweep_oracle" in solve_text:
            err("solution/solve.sh still uses legacy .swesweep_oracle marker instead of real full_fix patch")
        for sf in diff_touched_files(solve_text):
            if is_protected_path(sf, extra_resets):
                err(f"solution/solve.sh edits protected path {sf!r} (would be reverted by grader!)")

    # 6. task.toml invariants
    toml_path = task_dir / "task.toml"
    if toml_path.is_file():
        cfg = tomllib.loads(toml_path.read_text(encoding="utf-8"))
        if cfg.get("name") != name:
            err(f"task.toml name {cfg.get('name')!r} != folder name {name!r}")
        meta = cfg.get("metadata", {})
        if meta.get("n_subtasks") != len(subtasks):
            err(f"task.toml metadata.n_subtasks={meta.get('n_subtasks')} != eval.json ({len(subtasks)})")
        if cfg.get("agent", {}).get("network_mode") != "no-network":
            err("task.toml agent.network_mode must be 'no-network'")
        ver = cfg.get("verifier", {})
        if ver.get("environment_mode") != "separate":
            err("task.toml verifier.environment_mode must be 'separate'")
        if ver.get("network_mode") != "no-network":
            err("task.toml verifier.network_mode must be 'no-network'")
        collects = ver.get("collect", [])
        if not collects or "--binary" not in collects[0].get("command", ""):
            err("task.toml [[verifier.collect]] must extract model.patch with --binary")

    # 7. Dockerfile pinning & environment <-> tests/image sync
    for df_rel in ("environment/Dockerfile", "tests/Dockerfile"):
        df_path = task_dir / df_rel
        if not df_path.is_file():
            continue
        df_text = df_path.read_text(encoding="utf-8")
        if "swesweep" in df_text.lower():
            err(f"{df_rel} still contains legacy 'swesweep' reference")
        # Require digest pin on the final runtime FROM stage (builder alpine stages may use tag or digest)
        froms = FROM_RE.findall(df_text)
        if not froms:
            err(f"{df_rel} has no FROM instruction")
        elif "@sha256:" not in froms[-1] and "golang:1.27.1-trixie" not in froms[-1]:
            err(f"{df_rel} runtime base image is not digest-pinned: {froms[-1]}")

    image_dir = tests_dir / "image"
    if image_dir.is_dir():
        for img_file in sorted(image_dir.iterdir()):
            if not img_file.is_file():
                continue
            env_file = task_dir / "environment" / img_file.name
            if not env_file.is_file():
                err(f"tests/image/{img_file.name} has no matching environment/{img_file.name}")
            elif not filecmp.cmp(env_file, img_file, shallow=False):
                err(f"tests/image/{img_file.name} differs from environment/{img_file.name}")

    # 8. Validation patches are syntactically safe and well-formed unified diffs
    for vname in ("tamper.patch", "deny_all.patch"):
        vp = task_dir / "validation" / vname
        if vp.is_file():
            raw = vp.read_bytes()
            if not raw.strip():
                err(f"validation/{vname} is empty")
            elif bad := validate_patch_bytes(raw):
                err(f"validation/{vname} fails patch check: {bad}")
            elif bad_hunk := validate_diff_hunks(raw.decode("utf-8", errors="replace")):
                err(f"validation/{vname} corrupt diff: {bad_hunk}")

    return errors


def check_repo(repo_root: Path) -> list[str]:
    errors: list[str] = []
    grader_src = repo_root / "src" / "cybersweep" / "grader.py"
    if not grader_src.is_file():
        return [f"missing canonical grader at {grader_src}"]
    canonical_grader = grader_src.read_bytes()

    tasks_root = repo_root / "tasks"
    if not tasks_root.is_dir():
        return [f"missing tasks directory at {tasks_root}"]

    task_dirs = sorted(p for p in tasks_root.iterdir() if p.is_dir() and p.name.startswith("cybersweep__"))
    if not task_dirs:
        return ["no cybersweep__* task directories found under tasks/"]

    for td in task_dirs:
        errors.extend(check_task(td, canonical_grader))
    return errors
